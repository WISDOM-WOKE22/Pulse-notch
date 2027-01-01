import Foundation
import Observation
import PNCore
import PNProtocol

public enum SessionState: String, Sendable, CaseIterable {
    case starting, running, needsPermission, needsAnswer, done, failed, idle, stale, ended

    public var needsYou: Bool { self == .needsPermission || self == .needsAnswer }
}

/// AGENTS.md §5.1
public struct AgentSession: Identifiable, Sendable {
    public var id: String { key }
    public let key: String
    public var agent: AgentKind
    public var parentKey: String?
    public var subagentType: String?
    public var title: String
    public var suffix: Int = 1
    public var cwd: String?
    public var branch: String?
    public var model: String?
    public var state: SessionState = .starting
    public var stateBeforeStale: SessionState?
    public var steps: [Step] = []
    public var tasks: [AgentTask] = []
    public var pending: [PermissionAsk] = []
    public var lastMessage: String?
    public var question: String?
    public var compacting = false
    public var usage: UsageSample?
    public var env: HookEnv
    public var startedAt: Date
    public var turnStartedAt: Date?
    public var turnEndedAt: Date?
    public var updatedAt: Date
    public var endedAt: Date?
    /// Set when the user has looked at a done/failed session (moves it to idle).
    public var acknowledged = false

    public var displayTitle: String { suffix > 1 ? "\(title) · \(suffix)" : title }
    public var currentStep: Step? { steps.last(where: { $0.state == .running || $0.state == .waiting }) }
    public var turnSteps: [Step] {
        guard let t = turnStartedAt else { return steps }
        return steps.filter { $0.startedAt >= t.addingTimeInterval(-0.5) }
    }
    public var tasksDone: Int { tasks.filter(\.done).count }
    public var oldestPendingAt: Date? { pending.first?.at }
}

/// The live sessions, fed with normalized events (AGENTS.md §5). Main-actor and observable so the
/// island redraws directly from it.
@MainActor
@Observable
public final class SessionStore {
    public private(set) var sessions: [String: AgentSession] = [:]

    /// A permission left the queue without a decision from the notch (terminal answer, interrupt,
    /// turn end, session end). The broker replies "no decision" on its held connection.
    @ObservationIgnored public var onPermissionGone: ((PermissionAsk, ResolutionSource) -> Void)?
    /// Every applied event, after the state change (for alerting).
    @ObservationIgnored public var onEvent: ((NormalizedEvent, AgentSession) -> Void)?

    @ObservationIgnored private let clock: any Clock
    @ObservationIgnored private var recent: [String: Date] = [:]
    @ObservationIgnored private var watchers: [Int32: any DispatchSourceProcess] = [:]
    @ObservationIgnored private var timer: Task<Void, Never>?

    public static let idleAfter: TimeInterval = 10 * 60
    public static let staleAfter: TimeInterval = 30 * 60
    public var completedRetention: TimeInterval = 30 * 60
    public static let maxSteps = 50

    public init(clock: any Clock = SystemClock()) {
        self.clock = clock
    }

    // MARK: Queries

    public var topLevel: [AgentSession] { sessions.values.filter { $0.parentKey == nil } }
    public func children(of key: String) -> [AgentSession] {
        sessions.values.filter { $0.parentKey == key }.sorted { $0.startedAt < $1.startedAt }
    }

    /// AGENTS.md §10 groups: Needs you (permission first, then questions, oldest first) · Running · Completed.
    public var needsYou: [AgentSession] {
        topLevel.filter { $0.state.needsYou }.sorted {
            if ($0.state == .needsPermission) != ($1.state == .needsPermission) { return $0.state == .needsPermission }
            return ($0.oldestPendingAt ?? $0.updatedAt) < ($1.oldestPendingAt ?? $1.updatedAt)
        }
    }
    public var running: [AgentSession] {
        topLevel.filter { [.running, .starting, .failed].contains($0.state) }.sorted { $0.updatedAt > $1.updatedAt }
    }
    public var completed: [AgentSession] {
        topLevel.filter { [.done, .idle, .ended, .stale].contains($0.state) }.sorted { ($0.turnEndedAt ?? $0.updatedAt) > ($1.turnEndedAt ?? $1.updatedAt) }
    }
    /// Every pending permission across sessions, oldest first (AGENTS.md §8.5).
    public var permissionQueue: [PermissionAsk] {
        sessions.values.flatMap(\.pending).sorted { $0.at < $1.at }
    }
    public func permission(id: String) -> PermissionAsk? { permissionQueue.first { $0.id == id } }

    // MARK: Ingest

    public func apply(_ events: [NormalizedEvent]) { events.forEach(apply) }

    /// Latest usage per agent: limits are per account, not per session (Usage rings, AGENTS.md §12).
    public private(set) var latestUsage: [AgentKind: UsageSample] = [:]
    private var pendingUsage: [String: UsageSample] = [:]

    public func apply(_ event: NormalizedEvent) {
        // Statusline/rollout samples arrive often: never create a session or reset idle timers.
        if event.kind == .usageUpdated, let u = event.usage {
            latestUsage[event.agent] = u
            if sessions[event.sessionKey] != nil { sessions[event.sessionKey]?.usage = u } else { pendingUsage[event.sessionKey] = u }
            return
        }
        guard !isDuplicate(event) else { return }
        let now = clock.now
        var e = event
        // Sub-agent events become a child session; permissions stay on the parent (AGENTS.md §6.4).
        if let sub = e.subagentID, e.kind != .permissionRequested {
            ensureSession(for: e, now: now)
            let childKey = "\(e.sessionKey)/\(sub)"
            if sessions[childKey] == nil {
                var child = AgentSession(key: childKey, agent: e.agent, parentKey: e.sessionKey, subagentType: e.subagentType,
                                         title: e.subagentType ?? "Sub-agent", env: e.env, startedAt: e.at, updatedAt: e.at)
                child.state = .running
                child.turnStartedAt = e.at
                sessions[childKey] = child
            }
            if e.kind == .subagentEnded {
                sessions[childKey]?.state = .done
                sessions[childKey]?.turnEndedAt = e.at
                sessions[childKey]?.lastMessage = e.message
                touch(e.sessionKey, at: e.at)
                onEvent?(e, sessions[childKey]!)
                return
            }
            if e.kind == .subagentStarted { touch(e.sessionKey, at: e.at); return }
            e.sessionKey = childKey
        }
        ensureSession(for: e, now: now)
        guard var s = sessions[e.sessionKey] else { return }
        if s.state == .stale { s.state = s.stateBeforeStale ?? .running; s.stateBeforeStale = nil }
        if s.state == .ended, e.kind != .sessionStarted { return }
        if let b = e.env.branch { s.branch = b }
        if let m = e.model { s.model = m }
        if let t = e.title, !t.isEmpty, s.parentKey == nil { s.title = t }
        s.updatedAt = max(s.updatedAt, e.at)
        Self.reduce(&s, e, gone: { ask, src in self.onPermissionGone?(ask, src) })
        sessions[e.sessionKey] = s
        if e.kind == .sessionEnded {
            for child in children(of: s.key) { sessions[child.key]?.state = .ended }
        }
        onEvent?(e, s)
        schedule()
    }

    /// The state machine (AGENTS.md §5.3) as a pure function over one session.
    static func reduce(_ s: inout AgentSession, _ e: NormalizedEvent, gone: (PermissionAsk, ResolutionSource) -> Void) {
        func dropPending(_ source: ResolutionSource) {
            for p in s.pending { gone(p, source) }
            s.pending.removeAll()
            for i in s.steps.indices where s.steps[i].state == .waiting { s.steps[i].state = .running }
        }
        func settleState() {
            if !s.pending.isEmpty { s.state = .needsPermission }
            else if s.question != nil { s.state = .needsAnswer }
            else { s.state = .running }
        }
        func resumeIfIdle() {
            if [.starting, .idle, .done, .failed].contains(s.state) {
                s.state = .running
                if s.turnStartedAt == nil || s.turnEndedAt.map({ $0 >= (s.turnStartedAt ?? .distantPast) }) == true {
                    s.turnStartedAt = e.at
                }
            }
        }
        switch e.kind {
        case .sessionStarted:
            if s.state == .ended { s.state = .starting; s.endedAt = nil }
        case .turnStarted:
            dropPending(.terminal)
            s.question = nil
            s.compacting = false
            s.acknowledged = false
            s.state = .running
            s.turnStartedAt = e.at
            s.turnEndedAt = nil
        case .stepStarted, .stepEnded, .stepFailed:
            guard let step = e.step else { break }
            s.compacting = false
            if s.state == .needsAnswer { s.question = nil }
            // A step for the tool behind a pending permission means it was answered elsewhere.
            if s.state == .needsPermission {
                let answered = s.pending.filter { $0.toolName == "tool" || StepBuilder.describe(tool: $0.toolName, input: [:], cwd: nil).0 == step.tool }
                for p in answered { gone(p, .terminal) }
                s.pending.removeAll { p in answered.contains { $0.id == p.id } }
                if s.pending.isEmpty {
                    for i in s.steps.indices where s.steps[i].state == .waiting { s.steps[i].state = .running }
                    s.state = .running
                }
            }
            resumeIfIdle()
            upsertStep(&s, step, kind: e.kind, at: e.at)
            if s.state != .needsPermission { settleState() }
        case .permissionRequested:
            guard var ask = e.permission else { break }
            ask.sessionKey = s.key
            let placeholder = ask.toolName == "tool"
            if placeholder {
                // Observe-only notification: merge with a real request already queued (AGENTS.md §4.2).
                if !s.pending.isEmpty { break }
            } else {
                s.pending.removeAll { $0.toolName == "tool" }
            }
            s.pending.append(ask)
            if let i = s.steps.lastIndex(where: { $0.state == .running }) { s.steps[i].state = .waiting }
            s.state = .needsPermission
            if s.turnStartedAt == nil { s.turnStartedAt = e.at }
        case .permissionResolved:
            if let id = e.permission?.id { s.pending.removeAll { $0.id == id } }
            if s.pending.isEmpty { for i in s.steps.indices where s.steps[i].state == .waiting { s.steps[i].state = .running } }
            if s.state == .needsPermission { settleState() }
        case .questionAsked:
            s.question = e.message ?? "Asked a question"
            s.lastMessage = e.message ?? s.lastMessage
            if s.state != .needsPermission { s.state = .needsAnswer }
        case .waitingForUser:
            // Without a question it keeps `done` and doesn't re-alert (AGENTS.md §5.3).
            if s.state == .running && s.pending.isEmpty {
                s.question = e.message ?? "Waiting for you"
                s.state = .needsAnswer
            }
        case .turnEnded:
            dropPending(.terminal)
            s.question = nil
            s.compacting = false
            if let m = e.message { s.lastMessage = m }
            for i in s.steps.indices where s.steps[i].state == .running { s.steps[i].state = .done; s.steps[i].endedAt = e.at }
            s.state = .done
            s.turnEndedAt = e.at
        case .turnFailed, .interrupted:
            dropPending(.terminal)
            s.question = nil
            if let m = e.message { s.lastMessage = m }
            for i in s.steps.indices where s.steps[i].state == .running { s.steps[i].state = e.kind == .interrupted ? .done : .failed; s.steps[i].endedAt = e.at }
            s.state = .failed
            s.turnEndedAt = e.at
        case .taskCreated, .taskCompleted:
            guard let t = e.task else { break }
            if let i = s.tasks.firstIndex(where: { $0.id == t.id }) {
                if e.kind == .taskCompleted { s.tasks[i].done = true } else { s.tasks[i].done = t.done }
                if !t.subject.isEmpty { s.tasks[i].subject = t.subject }
            } else if !t.subject.isEmpty {
                s.tasks.append(t)
            }
            resumeIfIdle()
        case .compacting:
            s.compacting = true
        case .usageUpdated:
            s.usage = e.usage
        case .sessionEnded:
            dropPending(.ended)
            s.state = .ended
            s.endedAt = e.at
        case .subagentStarted, .subagentEnded:
            break
        }
    }

    static func upsertStep(_ s: inout AgentSession, _ step: Step, kind: EventKind, at: Date) {
        if let i = s.steps.lastIndex(where: { $0.id == step.id || $0.aliases.contains(step.id) }) {
            switch kind {
            case .stepEnded, .stepFailed:
                s.steps[i].openParts = max(0, s.steps[i].openParts - 1)
                if kind == .stepFailed { s.steps[i].state = .failed; s.steps[i].endedAt = at }
                else if s.steps[i].openParts == 0, s.steps[i].state != .failed { s.steps[i].state = .done; s.steps[i].endedAt = at }
            default: break // a repeated start for a finished step is ignored (out of order)
            }
            return
        }
        var new = step
        switch kind {
        case .stepEnded: new.state = .done; new.endedAt = at // ended before started: create as done
        case .stepFailed: new.state = .failed; new.endedAt = at
        default: new.state = .running
        }
        new.openParts = new.state == .running ? 1 : 0
        // ≥3 reads within 2 s collapse into "Read N files" (AGENTS.md §6.1).
        if new.tool == .read {
            var run = 0 // files already in the trailing run of reads
            var j = s.steps.count - 1
            while j >= 0, s.steps[j].tool == .read, at.timeIntervalSince(s.steps[j].startedAt) < 2 {
                run += s.steps[j].groupCount
                j -= 1
            }
            let first = j + 1
            if run + 1 >= 3, first < s.steps.count {
                var group = s.steps[first]
                group.title = "Read \(run + 1) files"
                group.detail = (s.steps[first...].compactMap(\.detail) + [new.detail].compactMap { $0 }).joined(separator: "\n")
                group.state = new.state == .running || s.steps[first...].contains { $0.state == .running } ? .running : .done
                group.aliases = s.steps[first...].flatMap { [$0.id] + $0.aliases }
                group.id = new.id
                group.openParts = s.steps[first...].map(\.openParts).reduce(0, +) + new.openParts
                group.state = group.openParts > 0 ? .running : .done
                s.steps.removeSubrange(first...)
                s.steps.append(group)
                return
            }
        }
        s.steps.append(new)
        if s.steps.count > maxSteps { s.steps.removeFirst(s.steps.count - maxSteps) }
    }

    // MARK: Commands

    /// The notch answered (or the broker timed out); remove the request.
    public func resolve(permissionID: String, source: ResolutionSource) {
        guard let ask = permission(id: permissionID) else { return }
        var e = NormalizedEvent(sessionKey: ask.sessionKey, agent: sessions[ask.sessionKey]?.agent ?? .custom(""),
                                kind: .permissionResolved(source), at: clock.now, env: HookEnv())
        e.permission = ask
        apply(e)
    }

    public func acknowledge(_ key: String) {
        guard var s = sessions[key], s.state == .done || s.state == .failed else { return }
        s.acknowledged = true
        sessions[key] = s
    }

    public func archiveCompleted() {
        for s in completed { remove(s.key) }
    }

    /// Settings › Privacy › Clear agent history: drops finished sessions and forgets the steps and
    /// messages of live ones. Pending permission requests and running state are kept.
    public func clearHistory() {
        archiveCompleted()
        for (key, var s) in sessions {
            s.steps = s.steps.filter { $0.state == .running || $0.state == .waiting }
            s.lastMessage = nil
            sessions[key] = s
        }
    }

    public func remove(_ key: String) {
        for p in sessions[key]?.pending ?? [] { onPermissionGone?(p, .ended) }
        sessions.removeValue(forKey: key)
        for c in children(of: key) { sessions.removeValue(forKey: c.key) }
    }

    /// Runs the idle / stale / retention rules; called by the timer and by tests.
    public func tick() {
        let now = clock.now
        for (key, s) in sessions {
            switch s.state {
            case .done, .failed:
                if s.acknowledged || now.timeIntervalSince(s.turnEndedAt ?? s.updatedAt) >= Self.idleAfter {
                    sessions[key]?.state = .idle
                }
            case .ended:
                if now.timeIntervalSince(s.endedAt ?? s.updatedAt) >= completedRetention || s.turnStartedAt == nil { remove(key) }
            case .stale:
                break
            default:
                if s.env.pid == nil, now.timeIntervalSince(s.updatedAt) >= Self.staleAfter {
                    sessions[key]?.stateBeforeStale = s.state
                    sessions[key]?.state = .stale
                }
            }
        }
    }

    // MARK: Internals

    private func ensureSession(for e: NormalizedEvent, now: Date) {
        guard sessions[e.sessionKey] == nil else { return }
        let folder = e.env.cwd.map { ($0 as NSString).lastPathComponent }
        var s = AgentSession(key: e.sessionKey, agent: e.agent, title: folder ?? e.agent.displayName,
                             cwd: e.env.cwd, branch: e.env.branch, model: e.model, env: e.env,
                             startedAt: e.at, updatedAt: e.at)
        let sameTitle = topLevel.filter { $0.title == s.title && $0.state != .ended }
        s.suffix = (sameTitle.map(\.suffix).max() ?? 0) + 1
        if sameTitle.isEmpty { s.suffix = 1 }
        s.usage = pendingUsage.removeValue(forKey: e.sessionKey)
        sessions[e.sessionKey] = s
        if let pid = e.env.pid { watch(pid: pid, key: e.sessionKey) }
    }

    private func touch(_ key: String, at: Date) {
        guard let current = sessions[key]?.updatedAt else { return }
        sessions[key]?.updatedAt = max(current, at)
    }

    /// AGENTS.md §14 dedupe: (session, event, tool_use_id or ts ± 50 ms).
    private func isDuplicate(_ e: NormalizedEvent) -> Bool {
        let base = "\(e.sessionKey)|\(e.subagentID ?? "")|\(e.kind)"
        if let id = e.dedupeID {
            let key = "\(base)|\(id)"
            if recent[key] != nil { return true }
            recent[key] = e.at
        } else if e.kind != .permissionRequested && e.kind != .taskCreated && e.kind != .taskCompleted {
            if let last = recent[base], abs(last.timeIntervalSince(e.at)) < 0.05 { return true }
            recent[base] = e.at
        }
        if recent.count > 2000 {
            let cutoff = e.at.addingTimeInterval(-600)
            recent = recent.filter { $0.value > cutoff }
        }
        return false
    }

    /// kqueue NOTE_EXIT: a killed agent ends its session within a second (AGENTS.md §14).
    private func watch(pid: Int32, key: String) {
        guard pid > 1, watchers[pid] == nil, kill(pid, 0) == 0 else { return }
        let src = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.watchers[pid]?.cancel()
                self.watchers[pid] = nil
                for (k, s) in self.sessions where s.env.pid == pid && s.state != .ended {
                    var e = NormalizedEvent(sessionKey: k, agent: s.agent, kind: .sessionEnded, at: self.clock.now, env: s.env)
                    e.message = "Process exited"
                    self.apply(e)
                }
            }
        }
        src.resume()
        watchers[pid] = src
    }

    private func schedule() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self else { return }
                self.tick()
                if self.sessions.isEmpty { break }
            }
            self?.timer = nil
        }
    }
}
