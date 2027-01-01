import AppKit
import Foundation
import Observation
import PNCore
import PNProtocol

/// Turns live sessions into island activities (AGENTS.md §7.1) and applies Smart Alerting (§7.3).
@MainActor
public final class AgentsService: NotchService {
    public let id = "agents"
    public let category: ActivityCategory = .agents
    public let hub: AgentHub
    public var store: SessionStore { hub.store }

    /// Show the current step in the running peek (F10 setting).
    public var showActivityInPeek = true
    /// F12 rules, injectable for tests.
    public var alerting = SmartAlerting()

    private weak var sink: (any ActivitySink)?
    private var published: [String: Activity] = [:]
    private var lastTurnEnd: [String: Date] = [:]
    private var escalation: Task<Void, Never>?
    /// Haptic on escalation (F12); the app binds it to the alerts setting.
    public var hapticsEnabled = true
    /// Controls › Alerts › Remind about unanswered requests: seconds before the second pulse; nil = never.
    public var remindAfter: TimeInterval? = SmartAlerting.escalateAfter
    private var started = false
    /// CI runs after a session's `git push` (AGENTS.md §11.2, F16).
    public let ci = CIWatcher()
    private var codexUsage: CodexUsageWatcher?

    /// Today's tokens and estimated cost per agent, from the agents' own logs (AGENTS.md §12).
    /// nil while the count is off or the first read isn't done.
    public private(set) var dailyUsage: DailyUsage? {
        get { usageState.daily }
        set { usageState.daily = newValue }
    }
    private let usageState = UsageState()
    private var usageLogs: UsageLogWatcher?
    /// Agents › Usage › Count today's tokens.
    public var countsDailyUsage = true { didSet { if started, countsDailyUsage != oldValue { applyDailyUsage() } } }
    /// Claude Code's limits come through its status line, which the user connects (with a diff preview).
    public var limitsConnected: Bool {
        get { usageState.limitsConnected }
        set { usageState.limitsConnected = newValue }
    }
    public var connectLimits: (() -> Void)?

    /// Observed by the strip, the Usage view and the Home tile.
    @MainActor @Observable final class UsageState {
        var daily: DailyUsage?
        var limitsConnected = false
    }

    public init(hub: AgentHub) {
        self.hub = hub
        hub.onEvents = { [weak self] events in self?.watchForPush(events) }
    }

    /// A successful `git push` step starts the CI watcher for that repo and branch.
    func watchForPush(_ events: [NormalizedEvent]) {
        for e in events where e.kind == .stepEnded {
            guard let step = e.step, let cmd = step.detail, let push = GitPushDetector.parse(command: cmd),
                  let s = store.sessions[e.sessionKey] else { continue }
            let base = s.cwd ?? e.env.cwd ?? FileManager.default.homeDirectoryForCurrentUser.path
            var dir = base
            if let d = push.directory {
                dir = d.hasPrefix("/") ? d : (d.hasPrefix("~") ? (d as NSString).expandingTildeInPath : (base as NSString).appendingPathComponent(d))
            }
            guard let branch = push.branch ?? s.branch ?? e.env.branch else { continue }
            _ = ci.didPush(repoDir: (dir as NSString).standardizingPath, branch: branch, at: e.at)
        }
    }

    /// CI chip for a session, if a push from it is being watched.
    public func ciStatus(for s: AgentSession) -> CIStatus? {
        guard let cwd = s.cwd, let branch = s.branch else { return nil }
        return ci.status(repoDir: (cwd as NSString).standardizingPath, branch: branch)
    }

    public func start(sink: any ActivitySink) async throws {
        self.sink = sink
        if !started {
            try hub.start()
            started = true
        }
        observe()
        sync()
        startCodexUsage()
        if countsDailyUsage { applyDailyUsage() }
        escalation = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                self?.sync()
            }
        }
    }

    /// Sink without the socket (tests, previews).
    public func bind(sink: any ActivitySink) { self.sink = sink }

    /// Codex rate limits from its rollout files (undocumented: shown as an estimate, AGENTS.md §12).
    private func startCodexUsage() {
        guard codexUsage == nil else { return }
        let w = CodexUsageWatcher { [weak self] sessionID, sample in
            MainActor.assumeIsolated {
                guard let self else { return }
                var e = NormalizedEvent(sessionKey: "codex:\(sessionID ?? "latest")", agent: .codex, kind: .usageUpdated, at: Date(), env: HookEnv())
                e.usage = sample
                self.store.apply(e)
            }
        }
        w.start()
        codexUsage = w
    }

    private func applyDailyUsage() {
        guard countsDailyUsage else {
            usageLogs?.stop()
            usageLogs = nil
            dailyUsage = nil
            return
        }
        guard usageLogs == nil else { return }
        let w = UsageLogWatcher { [weak self] usage in
            guard let self, self.countsDailyUsage else { return }
            self.dailyUsage = usage
        }
        w.start()
        usageLogs = w
    }

    /// Reads the logs now instead of at the next minute.
    public func refreshUsage() { usageLogs?.refresh() }

    /// Demo and tests: show these numbers instead of the logs'.
    public func showUsage(_ usage: DailyUsage) {
        usageLogs?.stop()
        usageLogs = nil
        dailyUsage = usage
    }

    public var usageOverview: UsageOverview {
        UsageOverview(daily: dailyUsage, limits: store.latestUsage,
                      sessions: Set(store.topLevel.filter { $0.state != .ended && $0.state != .stale }.map(\.agent)))
    }

    static let maxUsageRows = 5
    /// Height of the open island while the Usage view shows (Figma 30, 31).
    public var usageHeight: CGFloat {
        let n = usageOverview.rows.count
        return n < 2 ? 246 : 176 + 36 * CGFloat(min(n, Self.maxUsageRows))
    }

    func canConnectLimits(_ agent: AgentKind) -> Bool { agent == .claudeCode && !limitsConnected && connectLimits != nil }

    public func stop() async {
        usageLogs?.stop()
        usageLogs = nil
        codexUsage?.stop()
        codexUsage = nil
        ci.stopAll()
        escalation?.cancel()
        hub.stop()
        started = false
        for id in published.keys { sink?.remove(id: id) }
        published.removeAll()
    }

    private func observe() {
        withObservationTracking { _ = store.sessions } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.requestSync()
                if self.started { self.observe() }
            }
        }
    }

    // MARK: Sync

    /// Activity line ≤ 4 updates/s (AGENTS.md §6.2): step-only changes coalesce into one sync per
    /// 250 ms; anything that changes what needs the user (state, pending request, acknowledgement)
    /// syncs at once, so the ≤ 100 ms store → island budget (§7.4) holds for alerts.
    static let lineInterval: TimeInterval = 0.25
    private var lastSync = Date.distantPast
    private var trailingSync: Task<Void, Never>?
    private var lastSignature = ""

    private var urgencySignature: String {
        store.topLevel.map { "\($0.key)|\($0.state)|\($0.pending.first?.id ?? "")|\($0.acknowledged)" }.joined(separator: ";")
    }

    func requestSync() {
        let signature = urgencySignature
        let since = Date().timeIntervalSince(lastSync)
        if signature != lastSignature || since >= Self.lineInterval {
            trailingSync?.cancel()
            trailingSync = nil
            runSync(signature: signature)
            return
        }
        guard trailingSync == nil else { return }
        trailingSync = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.lineInterval - since))
            guard let self, !Task.isCancelled else { return }
            self.trailingSync = nil
            self.runSync(signature: self.urgencySignature)
        }
    }

    private func runSync(signature: String) {
        lastSignature = signature
        lastSync = Date()
        sync()
    }

    /// Recomputes every agent activity and publishes the difference.
    public func sync(now: Date = Date()) {
        var next: [String: Activity] = [:]
        let queue = store.permissionQueue
        for s in store.topLevel {
            switch s.state {
            case .needsPermission:
                guard let ask = s.pending.first else { break }
                let a = attention(s, ask: ask, queueCount: queue.count, now: now)
                next[a.id] = a
            case .needsAnswer:
                let a = question(s, now: now)
                next[a.id] = a
            case .done, .failed:
                guard let end = s.turnEndedAt, !s.acknowledged else { break }
                if lastTurnEnd[s.key] == nil, published.isEmpty, now.timeIntervalSince(end) > 10 { break } // stale at launch
                let a = finished(s, end: end)
                next[a.id] = a
            default: break
            }
        }
        if let run = runningActivity() { next[run.id] = run }
        // A second running session doesn't take the bubble: the lead's own wing shows every
        // running session, one spinner per provider (so music can keep the bubble).
        // Keep finished peeks until they expire, even when the session moved on (so the peek completes).
        for (id, old) in published where next[id] == nil && old.kind == .completed && !old.isExpired(at: now) && id.hasPrefix("agents.done.") {
            next[id] = old
        }
        for (id, _) in published where next[id] == nil { sink?.remove(id: id) }
        for (id, a) in next where published[id] != a { sink?.upsert(a) }
        // F12 escalation: an unanswered permission re-peeks once after `remindAfter` (2 min by default), with a haptic tap
        // (felt on a Force Touch trackpad; a no-op elsewhere).
        if next.contains(where: { published[$0.key] == nil && $0.value.content.meta["escalated"] == "1" }), hapticsEnabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        published = next
    }

    private func attention(_ s: AgentSession, ask: PermissionAsk, queueCount: Int, now: Date) -> Activity {
        let escalated = remindAfter.map { now.timeIntervalSince(ask.at) >= $0 } ?? false
        var actions: [ActivityAction]
        if ask.canDecide {
            actions = [ActivityAction(id: "agents.deny.\(ask.id)", title: "Deny", role: .secondary),
                       ActivityAction(id: "agents.allow.\(ask.id)", title: "Allow", role: .primary)]
        } else {
            actions = [ActivityAction(id: "agents.jump.\(s.key)", title: "Jump", symbol: "arrow.up.forward.app", role: .secondary)]
        }
        var meta: [String: String] = ["agent": s.agent.wire, "session": s.key, "permission": ask.id,
                                      "queue": "\(queueCount)", "agentName": s.agent.displayName]
        meta["detail"] = ask.detail ?? ask.title
        if let r = ask.risk.reason { meta["risk"] = r }
        if ask.risk.isDestructive { meta["destructive"] = "1" }
        if let via = ask.via { meta["via"] = via }
        if escalated { meta["escalated"] = "1" }
        // Escalation (F12): a new id after 2 min makes a dismissed peek come back once.
        let id = "agents.attn.\(s.key)\(escalated ? ".2" : "")"
        return Activity(id: id, kind: .agentNeedsInput, category: .agents,
                        content: .init(title: "\(s.agent.displayName) needs your permission", subtitle: ask.title,
                                       symbol: "hand.raised.fill", status: .needsInput, meta: meta),
                        actions: actions, renderer: "agent", startedAt: ask.at, updatedAt: now)
    }

    private func question(_ s: AgentSession, now: Date) -> Activity {
        let first = (s.question ?? "Waiting for you").split(separator: "\n").first.map(String.init) ?? ""
        return Activity(id: "agents.attn.\(s.key)", kind: .agentNeedsInput, category: .agents,
                        content: .init(title: "\(s.agent.displayName) asked a question", subtitle: first, symbol: "bubble.left.fill",
                                       status: .needsInput, meta: ["agent": s.agent.wire, "session": s.key, "agentName": s.agent.displayName]),
                        actions: [ActivityAction(id: "agents.open.\(s.key)", title: "Reply", role: .secondary),
                                  ActivityAction(id: "agents.jump.\(s.key)", title: "Jump", symbol: "arrow.up.forward.app", role: .secondary)],
                        renderer: "agent", startedAt: s.updatedAt, updatedAt: s.updatedAt)
    }

    private func finished(_ s: AgentSession, end: Date) -> Activity {
        let failed = s.state == .failed
        let elapsed = s.turnStartedAt.map { Format.duration(end.timeIntervalSince($0)) }
        let quiet = alerting.suppressPeek(for: s) // frontmost or Focus: a dot, no peek
        lastTurnEnd[s.key] = end
        return Activity(id: "agents.done.\(s.key).\(Int(end.timeIntervalSince1970))", kind: .completed, category: .agents,
                        lifetime: failed ? .transientThenDot(seconds: 8) : .transient(seconds: 5),
                        style: .banner, // Figma 25, 26: done / failed peeks are full banners
                        content: .init(title: failed ? "\(s.displayTitle) failed" : s.displayTitle,
                                       subtitle: failed ? (s.lastMessage.map { String($0.prefix(120)) } ?? "Turn failed")
                                                        : "Done\(elapsed.map { " · \($0)" } ?? "")",
                                       symbol: failed ? "exclamationmark" : "checkmark", status: failed ? .error : .done,
                                       meta: finishedMeta(s, end: end)),
                        actions: [ActivityAction(id: "agents.jump.\(s.key)", title: "Jump", symbol: "arrow.up.forward.app", role: .secondary)],
                        renderer: "agent", startedAt: end, updatedAt: end, showsInPeek: !quiet)
    }

    /// Sessions that finished within 3 s of this one share one peek ("3 agents finished", F12 batching).
    private func finishedMeta(_ s: AgentSession, end: Date) -> [String: String] {
        let batch = store.topLevel.filter { o in
            guard o.state == s.state, let e = o.turnEndedAt else { return false }
            return abs(e.timeIntervalSince(end)) <= 3
        }.sorted { ($0.turnEndedAt ?? .distantPast) < ($1.turnEndedAt ?? .distantPast) }
        return ["agent": s.agent.wire, "agentName": s.agent.displayName, "session": s.key, "groupNoun": "agents",
                "batch": batch.map(\.displayTitle).joined(separator: " · "),
                "batchAgents": batch.map(\.agent.wire).joined(separator: ",")]
    }

    /// One wings activity for all running sessions: the most recently active one leads.
    private func runningActivity() -> Activity? {
        let running = store.topLevel.filter { $0.state == .running || $0.state == .starting && $0.turnStartedAt != nil }
            .sorted { $0.updatedAt > $1.updatedAt }
        guard let lead = running.first, let started = lead.turnStartedAt else { return nil }
        var meta: [String: String] = ["agent": lead.agent.wire, "agentName": lead.agent.displayName, "session": lead.key, "count": "\(running.count)",
                                      "providers": Self.providerGroups(running.map(\.agent))]
        if lead.tasks.count > 0 { meta["plan"] = "\(lead.tasksDone)/\(lead.tasks.count)" }
        let step = lead.compacting ? "Compacting context…" : (lead.currentStep?.title ?? "Working")
        return Activity(id: "agents.running", kind: .agentRunning, category: .agents,
                        content: .init(title: lead.displayTitle, subtitle: showActivityInPeek ? step : nil, symbol: "sparkles",
                                       status: .running, progress: lead.tasks.isEmpty ? nil : Double(lead.tasksDone) / Double(lead.tasks.count),
                                       meta: meta),
                        renderer: "agent", startedAt: started, updatedAt: started)
    }

    /// Running sessions grouped by provider, lead's provider first, then by count:
    /// `claude-code:3,codex:2` (the island draws one spinner per provider, count inside).
    nonisolated static func providerGroups(_ agents: [AgentKind]) -> String {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for a in agents {
            let w = a.wire.replacingOccurrences(of: ",", with: " ") // custom names: keep the list parseable
            if counts[w] == nil { order.append(w) }
            counts[w, default: 0] += 1
        }
        let lead = order.first
        let rest = order.dropFirst().enumerated().sorted { l, r in
            counts[l.element]! != counts[r.element]! ? counts[l.element]! > counts[r.element]! : l.offset < r.offset
        }.map(\.element)
        return ([lead].compactMap { $0 } + rest).map { "\($0):\(counts[$0]!)" }.joined(separator: ",")
    }

    // MARK: Actions (from peeks and cards)

    public func handle(_ action: ActivityAction) {
        let parts = action.id.split(separator: ".", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return }
        switch parts[1] {
        case "allow": hub.broker.decide(parts[2], allow: true)
        case "deny": hub.broker.decide(parts[2], allow: false)
        case "jump": jump(sessionKey: parts[2])
        default: break
        }
    }

    public func jump(sessionKey: String) {
        guard let s = store.sessions[sessionKey] else { return }
        JumpToWindow.jump(env: s.env, cwd: s.cwd)
        store.acknowledge(sessionKey)
    }

    // MARK: Replies (F26, AGENTS.md §9)

    /// Rung 4 (type into the terminal). Off by default; the app binds it to a setting.
    public var typeReplies = false

    public enum ReplyResult: Equatable, Sendable {
        /// Typed, and the agent started working within 10 s.
        case sent
        /// Typed, but no new turn or step followed.
        case unconfirmed
        /// Copied to the clipboard and the terminal opened, with the reason shown to the user.
        case copied(String)
    }

    /// Sends a reply by the strongest rung available, falling back to copy + Jump.
    /// The text is never stored (§9).
    public func reply(sessionKey: String, text: String) async -> ReplyResult {
        guard let s = store.sessions[sessionKey], !text.isEmpty else { return .copied("") }
        func copyAndJump(_ why: String) -> ReplyResult {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            jump(sessionKey: sessionKey)
            return .copied(why)
        }
        guard typeReplies else { return copyAndJump("Copied — paste it in the terminal") }
        let before = Self.activityMarker(s)
        switch await TerminalTyper.type(text, env: s.env) {
        case .typed:
            store.acknowledge(sessionKey)
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline {
                try? await Task.sleep(for: .milliseconds(250))
                if let now = store.sessions[sessionKey], Self.activityMarker(now) != before { return .sent }
            }
            return .unconfirmed
        case .terminalFrontmost: return copyAndJump("Copied — you're in that terminal, paste it there")
        case .unavailable: return copyAndJump("Copied — paste it in the terminal")
        case .failed: return copyAndJump("Couldn't type it — copied instead")
        }
    }

    /// Changes when a new turn starts or a new step begins (the confirmation signal, §9).
    static func activityMarker(_ s: AgentSession) -> String {
        "\(s.turnStartedAt?.timeIntervalSince1970 ?? 0)|\(s.steps.last?.id ?? "")|\(s.state)"
    }
}

/// F12 Smart Alerting rules.
@MainActor
public struct SmartAlerting {
    public static let escalateAfter: TimeInterval = 120
    /// Overridable for tests.
    public var frontmostPID: () -> Int32? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
    public var isFocusOn: () -> Bool = { false }
    /// Settings › Alerts & Sounds.
    public var quietWhenFrontmost = true
    public var respectFocus = true

    public init() {}

    /// Done/failed don't peek when the session's own window is frontmost, or a Focus is on.
    public func suppressPeek(for s: AgentSession) -> Bool {
        if respectFocus, isFocusOn() { return true }
        guard quietWhenFrontmost, let front = frontmostPID(), let appPID = Self.appPID(for: s.env.pid) else { return false }
        return front == appPID
    }

    /// The GUI app hosting a process (terminal or editor).
    static func appPID(for pid: Int32?) -> Int32? {
        var current = pid
        for _ in 0..<12 {
            guard let p = current, p > 1 else { return nil }
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return p }
            current = JumpToWindow.parent(of: p)
        }
        return nil
    }
}

public enum Format {
    /// 42 s · 8m · 1h 05m
    public static func duration(_ t: TimeInterval) -> String {
        let s = Int(max(0, t))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60)
    }

    /// 0:42 · 12:05 · 1:02:03
    public static func clock(_ t: TimeInterval) -> String {
        let s = Int(max(0, t))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
