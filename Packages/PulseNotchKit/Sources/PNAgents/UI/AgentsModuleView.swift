import AppKit
import PNCore
import PNDesign
import SwiftUI

/// UI state of the Agents module, kept by the app across opens.
@MainActor
@Observable
public final class AgentsUIState {
    public enum Mode: Sendable { case progress, usage }
    public var mode: Mode = .progress
    public var focusedKey: String?
    public var queueIndex = 0
    public var showAll = false
    /// When the current permission card appeared (400 ms arming applies to keys too).
    public var cardShownAt = Date.distantFuture
    /// Destructive request waiting for the second Allow (keyboard path).
    public var confirmingID: String?
    public init() {}
}

/// The Agents tab (F3, F13, F28; Figma Screens 01–03, 14–21).
public struct AgentsModuleView: View {
    let service: AgentsService
    @Bindable var ui: AgentsUIState

    public init(service: AgentsService, ui: AgentsUIState) {
        self.service = service
        self.ui = ui
    }

    var store: SessionStore { service.store }

    public var body: some View {
        let live = store.needsYou + store.running + store.completed
        VStack(alignment: .leading, spacing: 12) {
            ModuleHeader(ui: ui, allSessions: ui.showAll && ui.mode == .progress)
            if live.isEmpty {
                ModuleEmptyState(symbol: "sparkles", title: "No agent sessions",
                                 message: "Install hooks for Claude Code, Codex or Copilot from the menu bar › Agents, then start a session.")
            } else if ui.mode == .usage {
                UsageView(service: service)
            } else if ui.showAll {
                AllSessionsView(service: service, ui: ui)
            } else {
                ProgressPanel(service: service, ui: ui)
            }
        }
        .animation(.snappy(duration: 0.15), value: store.permissionQueue.map(\.id))
    }
}

// MARK: - Header (Progress · Usage)

struct ModuleHeader: View {
    @Bindable var ui: AgentsUIState
    let allSessions: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: ui.mode == .usage ? "gauge.with.dots.needle.67percent" : "list.clipboard")
                .font(.system(size: 12, weight: .medium))
            Text(ui.mode == .usage ? "Usage" : (allSessions ? "All sessions" : "Progress"))
                .font(PN.Font.body())
            Spacer()
            toggle("list.clipboard", "Progress", ui.mode == .progress) {
                if ui.mode == .progress { ui.showAll = false }
                ui.mode = .progress
            }
            toggle("gauge.with.dots.needle.67percent", "Usage", ui.mode == .usage) { ui.mode = .usage }
        }
        .foregroundStyle(PN.Palette.textSecondary)
    }

    func toggle(_ symbol: String, _ label: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(on ? PN.Palette.done : PN.Palette.textSecondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(on ? PN.Palette.done.opacity(0.18) : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

// MARK: - Progress (Figma 01, 02, 14–20)

struct ProgressPanel: View {
    let service: AgentsService
    @Bindable var ui: AgentsUIState

    var body: some View {
        let store = service.store
        let sessions = store.needsYou + store.running + store.completed
        let queue = store.permissionQueue
        let focused = focusedSession(sessions: sessions, queue: queue)
        VStack(alignment: .leading, spacing: 12) {
            if sessions.count > 1 { SessionSwitcher(sessions: sessions, focused: focused?.key, ui: ui) }
            if let s = focused {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 12) {
                        SessionTitle(session: s, ci: service.ciStatus(for: s))
                        Checklist(session: s, children: store.children(of: s.key))
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    VStack(alignment: .leading, spacing: 6) {
                        if store.needsYou.count > 1 {
                            HStack {
                                Text("\(waitingIndex(s) + 1) of \(store.needsYou.count) waiting")
                                Spacer()
                                Text("⌃⌥Space next")
                            }
                            .font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                        }
                        RightCard(session: s, service: service, ui: ui, children: store.children(of: s.key))
                    }
                    .frame(width: 300)
                }
            }
        }
        .onAppear { if let s = focused { store.acknowledge(s.key) } }
    }

    /// The focused session; with nothing chosen, the oldest request waiting for you.
    func focusedSession(sessions: [AgentSession], queue: [PermissionAsk]) -> AgentSession? {
        if let k = ui.focusedKey, let s = service.store.sessions[k], s.state != .ended || sessions.contains(where: { $0.key == k }) { return s }
        if let ask = queue[safe: min(ui.queueIndex, max(0, queue.count - 1))], let s = service.store.sessions[ask.sessionKey] { return s }
        return sessions.first
    }

    func waitingIndex(_ s: AgentSession) -> Int { service.store.needsYou.firstIndex { $0.key == s.key } ?? 0 }
}

/// Session pills: logo, project, status dot (Figma 19).
struct SessionSwitcher: View {
    let sessions: [AgentSession]
    let focused: String?
    @Bindable var ui: AgentsUIState

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(sessions.prefix(6).enumerated()), id: \.element.key) { i, s in
                Button { ui.focusedKey = s.key } label: {
                    HStack(spacing: 7) {
                        AgentTile(s.agent, size: 20)
                        Text(s.displayTitle).font(PN.Font.caption()).lineLimit(1)
                            .foregroundStyle(s.key == focused ? PN.Palette.textPrimary : PN.Palette.textSecondary)
                        Circle().fill(s.state.dotTint).frame(width: 6, height: 6)
                    }
                    .padding(.leading, 5).padding(.trailing, 10).frame(height: 30)
                    .background(Capsule().fill(Color.white.opacity(s.key == focused ? 0.12 : 0.06)))
                }
                .buttonStyle(.plain)
                .help("\(s.agent.displayName) · ⌃\(i + 1)")
            }
            if sessions.count > 6 {
                Text("+\(sessions.count - 6)").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
            }
            Spacer()
            Button("All") { ui.showAll = true }.buttonStyle(.plain)
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(Color.white.opacity(0.06)))
        }
    }
}

/// "<logo> Claude Code • battery" (Figma 01).
struct SessionTitle: View {
    let session: AgentSession
    var ci: CIStatus? = nil

    var body: some View {
        HStack(spacing: 10) {
            AgentTile(session.agent, size: 28)
            Text(session.parentKey == nil ? session.agent.displayName : session.title)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
            Circle().fill(PN.Palette.allow).frame(width: 5, height: 5)
            Text(session.displayTitle).font(PN.Font.body()).foregroundStyle(PN.Palette.allow).lineLimit(1)
            if let ci { CIChip(status: ci) }
        }
    }
}

/// "CI running → ✓" chip after a session's push (AGENTS.md §11.2). Opens the run on click.
struct CIChip: View {
    let status: CIStatus

    var body: some View {
        let (text, symbol, tint): (String, String, Color) = switch status.overall {
        case .queued: ("CI queued", "clock", PN.Palette.textSecondary)
        case .running: ("CI running", "arrow.triangle.2.circlepath", PN.Palette.running)
        case .success: ("CI passed", "checkmark", PN.Palette.done)
        case .failure: ("CI failed", "xmark", PN.Palette.error)
        case .cancelled: ("CI cancelled", "minus", PN.Palette.textSecondary)
        case .none: ("No CI run", "minus", PN.Palette.textTertiary)
        case .unavailable: ("CI unavailable", "exclamationmark", PN.Palette.textTertiary)
        }
        Button {
            if let url = status.url { NSWorkspace.shared.open(url) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold))
                Text(text).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7).frame(height: 18)
            .background(Capsule().fill(tint.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .help(statusHelp)
    }

    private var statusHelp: String {
        if case .unavailable(let reason) = status.overall { return reason }
        return status.runs.map { "\($0.workflowName ?? $0.name ?? "Run"): \($0.conclusion?.isEmpty == false ? $0.conclusion! : $0.status)" }.joined(separator: "\n")
    }
}

/// AGENTS.md §6.3: tasks when the agent has them, else the last 5 steps of the turn.
struct Checklist: View {
    let session: AgentSession
    let children: [AgentSession]

    var body: some View {
        let s = session
        VStack(alignment: .leading, spacing: 10) {
            if !s.tasks.isEmpty {
                // A window of 5 around the work: up to 3 finished tasks, then what's next (Figma 20).
                let next = s.tasks.firstIndex { !$0.done } ?? s.tasks.count
                let start = max(0, min(next - 3, s.tasks.count - 5))
                ForEach(s.tasks[start..<min(s.tasks.count, start + 5)]) { t in
                    StepRow(kind: t.done ? .done : .pending, title: t.subject)
                }
            } else {
                let steps = Array(s.turnSteps.suffix(children.isEmpty ? 5 : 4))
                if steps.isEmpty && children.isEmpty {
                    Text(s.state == .starting ? "Waiting for the first prompt" : "No steps yet")
                        .font(PN.Font.body()).foregroundStyle(PN.Palette.textTertiary)
                }
                ForEach(steps) { step in StepRow(step: step) }
            }
            if !children.isEmpty {
                let active = children.filter { $0.state == .running }
                let total = children.reduce(0) { $0 + $1.steps.count }
                StepRow(kind: active.isEmpty ? .done : .running,
                        title: "Delegate: \(children.map(\.title).joined(separator: ", ")) · \(total) steps")
            }
            switch s.state {
            case .needsAnswer: StepRow(kind: .waiting, title: "Asked you a question")
            case .done:
                if let a = s.turnStartedAt, let b = s.turnEndedAt { StepRow(kind: .finished, title: "Done · \(Format.duration(b.timeIntervalSince(a)))") }
            default: EmptyView()
            }
            if s.compacting { StepRow(kind: .running, title: "Compacting context…") }
        }
    }
}

struct StepRow: View {
    enum Kind { case done, running, waiting, failed, finished, pending }
    var kind: Kind
    var title: String
    var startedAt: Date?

    init(kind: Kind, title: String, startedAt: Date? = nil) {
        self.kind = kind; self.title = title; self.startedAt = startedAt
    }

    init(step: Step) {
        switch step.state {
        case .done: kind = .done
        case .running: kind = .running
        case .waiting: kind = .waiting
        case .failed: kind = .failed
        }
        title = step.title
        startedAt = step.state == .running ? step.startedAt : nil
    }

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 16)
            if let startedAt {
                TimelineView(.periodic(from: startedAt, by: 1)) { ctx in
                    let t = ctx.date.timeIntervalSince(startedAt)
                    label(t >= 8 ? "\(title) · \(Format.clock(t))" : title) // §6.2
                }
            } else {
                label(title)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
    }

    func label(_ text: String) -> some View {
        Text(text).font(PN.Font.body()).lineLimit(1).contentTransition(.opacity)
            .foregroundStyle(kind == .waiting || kind == .finished || kind == .pending ? PN.Palette.textTertiary : PN.Palette.textPrimary)
    }

    @ViewBuilder var icon: some View {
        switch kind {
        case .done: Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(PN.Palette.allow)
        case .running: ProgressView().controlSize(.mini).tint(PN.Palette.running)
        case .waiting: Image(systemName: "hand.raised").font(.system(size: 13)).foregroundStyle(PN.Palette.needsInput)
        case .failed: Image(systemName: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(PN.Palette.error)
        case .finished: Image(systemName: "checkmark.circle").font(.system(size: 13)).foregroundStyle(PN.Palette.done)
        case .pending: Image(systemName: "circle").font(.system(size: 11)).foregroundStyle(PN.Palette.textTertiary)
        }
    }
}

// MARK: - Right card

/// The right column changes with the session's state (Figma 01, 02, 14–18, 20).
struct RightCard: View {
    let session: AgentSession
    let service: AgentsService
    @Bindable var ui: AgentsUIState
    let children: [AgentSession]

    var body: some View {
        let s = session
        let queue = service.store.permissionQueue
        if let ask = s.pending.first ?? queue.first(where: { $0.sessionKey == s.key }) {
            PermissionCard(ask: ask, session: s, service: service, ui: ui)
        } else {
            switch s.state {
            case .needsAnswer: QuestionCard(session: s, service: service)
            case .failed: FailedCard(session: s, service: service)
            case .running, .starting:
                if !s.tasks.isEmpty || !children.isEmpty { PlanCard(session: s, children: children) }
                else { RunningCard(session: s, service: service) }
            default: FinishedCard(session: s, service: service)
            }
        }
    }
}

struct CardBox<Content: View>: View {
    var border: Color = Color.white.opacity(0.10)
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(border, lineWidth: 1))
    }
}

struct CardTitle: View {
    let symbol: String?
    let dot: Color?
    let title: String
    var tint: Color = PN.Palette.needsInput
    var trailing: String?
    var spinner = false

    var body: some View {
        HStack(spacing: 8) {
            if spinner { ProgressView().controlSize(.mini).tint(PN.Palette.running) }
            if let symbol { Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(tint) }
            if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
            Text(title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
            Spacer(minLength: 4)
            if let trailing { Text(trailing).font(PN.Font.numeral(12)).foregroundStyle(PN.Palette.textTertiary) }
        }
    }
}

/// Wide capsule button that fills its share of the row (Figma card buttons).
struct CardButton: View {
    let title: String
    var primary = false
    var keycap: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title).font(PN.Font.bodyEmphasis())
                if let keycap { Text(keycap).font(.system(size: 9, weight: .semibold)).opacity(0.6) }
            }
            .foregroundStyle(primary ? PN.Palette.allowText : PN.Palette.textPrimary)
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(Capsule().fill(primary ? PN.Palette.allow : Color.white.opacity(0.14)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// "Run command?" (Figma 01, 17, 18). Decide: Deny · Terminal · Allow; Observe: Jump to terminal.
struct PermissionCard: View {
    let ask: PermissionAsk
    let session: AgentSession
    let service: AgentsService
    @Bindable var ui: AgentsUIState
    @State private var reason = ""
    @State private var armed = false
    @State private var confirming = false
    @Environment(\.pnKeyboardMode) private var keyboardMode
    @Environment(\.pnRequestKeyboard) private var requestKeyboard

    var body: some View {
        let risky = ask.risk.isRisky
        VStack(alignment: .leading, spacing: 8) {
            CardBox(border: risky ? PN.Palette.error.opacity(0.9) : PN.Palette.needsInput.opacity(0.9)) {
                CardTitle(symbol: "hand.raised", dot: nil, title: question,
                          trailing: queueLabel)
                Text(ask.detail ?? ask.title)
                    .font(PN.Font.mono()).foregroundStyle(PN.Palette.allow)
                    .lineLimit(3).textSelection(.enabled)
                if let r = ask.risk.reason {
                    Text(r).font(PN.Font.caption()).foregroundStyle(PN.Palette.error)
                }
                if let via = ask.via {
                    Text("via \(via)").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                }
                if ask.canDecide {
                    HStack(spacing: 8) {
                        CardButton(title: "Deny", keycap: keyboardMode ? "⌘⌫" : nil) { deny() }.disabled(!armed)
                        CardButton(title: "Terminal") {
                            service.hub.broker.passToTerminal(ask.id)
                            service.jump(sessionKey: session.key)
                        }
                        CardButton(title: confirming || ui.confirmingID == ask.id ? "Confirm" : "Allow", primary: true,
                                   keycap: keyboardMode ? "⌘↩" : nil) {
                            guard armed else { return }
                            if ask.risk.isDestructive && !confirming { confirming = true; return }
                            service.hub.broker.decide(ask.id, allow: true)
                        }
                        .opacity(armed ? 1 : 0.6)
                    }
                    .padding(.top, 2)
                } else {
                    Text("Observe mode · answer in the terminal").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                    CardButton(title: "Jump to terminal") { service.jump(sessionKey: session.key) }
                }
            }
            if ask.canDecide {
                if ask.risk.isDestructive {
                    Text("Destructive: press Allow a second time to confirm.").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                }
                TextField("Deny with a reason (sent to the agent)…", text: $reason)
                    .textFieldStyle(.plain).font(PN.Font.caption())
                    .padding(.horizontal, 12).frame(height: 26)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                    .simultaneousGesture(TapGesture().onEnded { requestKeyboard() })
                    .onSubmit { if !reason.isEmpty { deny() } }
            }
        }
        .task(id: ask.id) {
            armed = false
            confirming = false
            reason = ""
            ui.cardShownAt = Date()
            try? await Task.sleep(for: .milliseconds(400))
            armed = true
        }
        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
    }

    var question: String {
        switch ask.toolName.lowercased() {
        case "bash", "shell", "run_shell_command", "exec_command", "local_shell": "Run command?"
        case "edit", "write", "multiedit", "apply_patch", "str_replace_editor": "Edit \(ask.title.replacingOccurrences(of: "Edit ", with: ""))?"
        case "webfetch", "web_fetch": "Fetch from the web?"
        case "tool": "Permission needed"
        default: "\(ask.title)?"
        }
    }

    var queueLabel: String? {
        let q = service.store.permissionQueue
        guard q.count > 1, let i = q.firstIndex(where: { $0.id == ask.id }) else { return nil }
        return "\(i + 1) of \(q.count)"
    }

    private func deny() {
        guard armed else { return }
        service.hub.broker.decide(ask.id, allow: false, message: reason.isEmpty ? nil : reason)
    }
}

/// Running step with its command, model, branch and step count (Figma 14).
struct RunningCard: View {
    let session: AgentSession
    let service: AgentsService

    var body: some View {
        let s = session
        let step = s.currentStep
        CardBox {
            HStack(spacing: 8) {
                ProgressView().controlSize(.mini).tint(PN.Palette.running)
                ActivityLine(text: s.compacting ? "Compacting context" : (step.map { activeTitle($0) } ?? "Working"),
                             font: PN.Font.bodyEmphasis(), color: PN.Palette.textPrimary)
                Spacer()
                if let t = step?.startedAt ?? s.turnStartedAt { Elapsed(since: t, tint: PN.Palette.textTertiary) }
            }
            if let detail = step?.detail {
                Text(detail).font(PN.Font.mono()).foregroundStyle(PN.Palette.textSecondary).lineLimit(2)
            }
            Text([s.model, s.branch, "\(s.turnSteps.count) steps"].compactMap { $0 }.joined(separator: " • "))
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            CardButton(title: "Jump to terminal") { service.jump(sessionKey: s.key) }
        }
    }

    /// "Run tests" → "Running tests"; others keep their title.
    func activeTitle(_ step: Step) -> String {
        let t = step.title
        if t.hasPrefix("Run ") { return "Running " + t.dropFirst(4) }
        if t.hasPrefix("Edit ") { return "Editing " + t.dropFirst(5) }
        if t.hasPrefix("Read ") { return "Reading " + t.dropFirst(5) }
        if t.hasPrefix("Search ") { return "Searching " + t.dropFirst(7) }
        return t
    }
}

/// Plan progress and sub-agents (Figma 20).
struct PlanCard: View {
    let session: AgentSession
    let children: [AgentSession]

    var body: some View {
        let s = session
        CardBox {
            if !s.tasks.isEmpty {
                CardTitle(symbol: "list.clipboard", dot: nil, title: "Plan", tint: PN.Palette.textSecondary,
                          trailing: "\(s.tasksDone) of \(s.tasks.count)")
                ProgressBar(value: Double(s.tasksDone) / Double(max(1, s.tasks.count)), tint: PN.Palette.running)
            }
            if !children.isEmpty {
                Text("SUB-AGENTS").font(PN.Font.overline()).tracking(0.8).foregroundStyle(PN.Palette.textTertiary)
                ForEach(children.prefix(4)) { c in
                    HStack(spacing: 8) {
                        Circle().fill(c.state == .running ? PN.Palette.running : PN.Palette.textTertiary).frame(width: 6, height: 6)
                        Text(c.title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                        ActivityLine(text: c.state == .running ? (c.currentStep?.title ?? "Working") : (c.state == .done ? "Done" : "Idle"),
                                     color: PN.Palette.textTertiary)
                    }
                }
                let waiting = children.filter { $0.state == .running }.count
                if waiting > 0 {
                    Text("Waiting on \(waiting) sub-agent\(waiting == 1 ? "" : "s")").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                }
            } else if let step = s.currentStep {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini).tint(PN.Palette.running)
                    ActivityLine(text: step.title)
                }
            }
        }
    }
}

/// A question with its numbered options (Figma 15). Options and replies go through
/// `AgentsService.reply`: typed into the terminal when allowed (rung 4), else copied + Jump.
struct QuestionCard: View {
    let session: AgentSession
    let service: AgentsService
    @State private var reply = ""
    @State private var status = ReplyStatus.idle
    @Environment(\.pnRequestKeyboard) private var requestKeyboard

    var body: some View {
        let s = session
        let parsed = QuestionText.parse(s.question ?? "Waiting for you")
        CardBox(border: PN.Palette.needsInput.opacity(0.9)) {
            CardTitle(symbol: nil, dot: PN.Palette.needsInput, title: "\(s.agent.displayName) asked")
            Text(parsed.prompt).font(PN.Font.body()).foregroundStyle(PN.Palette.textPrimary)
                .lineLimit(4).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            ForEach(Array(parsed.options.prefix(3).enumerated()), id: \.offset) { i, option in
                Button { send(option) } label: {
                    HStack(spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary)
                        Text(option).font(PN.Font.body()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.10)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            ReplyField(text: $reply, placeholder: "Reply…") { send(reply) }
            ReplyStatusLine(status: status)
        }
    }

    func send(_ text: String) {
        guard !text.isEmpty, status != .sending else { return }
        status = .sending
        reply = ""
        Task { status = .done(await service.reply(sessionKey: session.key, text: text)) }
    }
}

/// "Sending…", "Sent", "Couldn't confirm — open terminal" or the copy reason (§9: Sent only after confirmation).
enum ReplyStatus: Equatable {
    case idle, sending
    case done(AgentsService.ReplyResult)
}

struct ReplyStatusLine: View {
    let status: ReplyStatus
    var body: some View {
        switch status {
        case .idle: EmptyView()
        case .sending: Text("Sending…").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
        case .done(.sent): Text("Sent").font(PN.Font.caption()).foregroundStyle(PN.Palette.done)
        case .done(.unconfirmed): Text("Couldn't confirm — open terminal").font(PN.Font.caption()).foregroundStyle(PN.Palette.needsInput)
        case .done(.copied(let why)): Text(why).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
        }
    }
}

enum QuestionText {
    /// Splits "Question?\n1. A\n2. B" into the prompt and its options.
    static func parse(_ text: String) -> (prompt: String, options: [String]) {
        var prompt: [String] = []
        var options: [String] = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let r = line.range(of: #"^(\d+)[.)]\s+"#, options: .regularExpression) {
                options.append(String(line[r.upperBound...]))
            } else if options.isEmpty {
                prompt.append(line)
            }
        }
        return (prompt.joined(separator: " "), options)
    }
}

struct ReplyField: View {
    @Binding var text: String
    let placeholder: String
    let onSend: () -> Void
    @Environment(\.pnRequestKeyboard) private var requestKeyboard

    var body: some View {
        HStack(spacing: 6) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain).font(PN.Font.body())
                .simultaneousGesture(TapGesture().onEnded { requestKeyboard() })
                .onSubmit(onSend)
            Button(action: onSend) {
                Image(systemName: "arrow.up").font(.system(size: 11, weight: .bold))
                    .foregroundStyle(text.isEmpty ? PN.Palette.textTertiary : PN.Palette.allow)
            }
            .buttonStyle(.plain)
            .help("Sends your reply (types it into the terminal if allowed, otherwise copies it and opens the terminal)")
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.08)))
    }
}

/// Turn failed with the error, Jump and Copy error (Figma 16).
struct FailedCard: View {
    let session: AgentSession
    let service: AgentsService

    var body: some View {
        let s = session
        let failedStep = s.turnSteps.last(where: { $0.state == .failed })
        CardBox(border: PN.Palette.error.opacity(0.9)) {
            CardTitle(symbol: "exclamationmark.triangle", dot: nil, title: "Turn failed", tint: PN.Palette.error,
                      trailing: duration)
            Text(s.lastMessage ?? failedStep?.title ?? "The turn ended with an error")
                .font(PN.Font.mono()).foregroundStyle(PN.Palette.textSecondary).lineLimit(3).textSelection(.enabled)
            if let detail = failedStep?.detail ?? s.cwd.map(HomePath.shorten) {
                Text(detail).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            }
            HStack(spacing: 8) {
                CardButton(title: "Jump") { service.jump(sessionKey: s.key) }
                CardButton(title: "Copy error") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(s.lastMessage ?? failedStep?.detail ?? "", forType: .string)
                }
            }
        }
    }

    var duration: String? {
        guard let a = session.turnStartedAt, let b = session.turnEndedAt else { return nil }
        return Format.duration(b.timeIntervalSince(a))
    }
}

/// Last message with a reply field and Jump (Figma 02).
struct FinishedCard: View {
    let session: AgentSession
    let service: AgentsService
    @State private var reply = ""
    @State private var status = ReplyStatus.idle

    var body: some View {
        let s = session
        CardBox {
            Text(s.lastMessage ?? (s.state == .starting ? "Waiting for the first prompt" : "No message"))
                .font(PN.Font.body()).foregroundStyle(PN.Palette.textPrimary).lineLimit(3).textSelection(.enabled)
            HStack(spacing: 8) {
                ReplyField(text: $reply, placeholder: "Reply…") {
                    let text = reply
                    guard !text.isEmpty, status != .sending else { return }
                    status = .sending
                    reply = ""
                    Task { status = .done(await service.reply(sessionKey: s.key, text: text)) }
                }
                IconButton("arrow.up.forward.app", label: "Jump to \(s.agent.displayName)", size: 34) { service.jump(sessionKey: s.key) }
            }
            ReplyStatusLine(status: status)
        }
    }
}

// MARK: - Usage (Figma 03, AGENTS.md §12)

struct UsageView: View {
    let service: AgentsService

    var body: some View {
        let latest = latestPerAgent
        HStack(spacing: 44) {
            Spacer(minLength: 0)
            ForEach(latest, id: \.key) { s in UsageRing(session: s, usage: service.store.latestUsage[s.agent] ?? s.usage) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    /// One ring per agent: the most recently active session of each.
    var latestPerAgent: [AgentSession] {
        var seen: [String: AgentSession] = [:]
        for s in service.store.topLevel where s.state != .ended || seen[s.agent.wire] == nil {
            if let old = seen[s.agent.wire], old.updatedAt > s.updatedAt { continue }
            seen[s.agent.wire] = s
        }
        return seen.values.sorted { $0.agent.displayName < $1.agent.displayName }.prefix(5).map { $0 }
    }
}

struct UsageRing: View {
    let session: AgentSession
    /// Account-wide latest sample for this agent (limits aren't per session).
    let usage: UsageSample?

    var body: some View {
        let s = session
        let left = usage?.fiveHourUsed.map { max(0, 1 - $0 / 100) }
        let tint: Color = left.map { $0 < 0.2 ? PN.Palette.needsInput : PN.Palette.running } ?? (s.state.ringTint ?? PN.Palette.textTertiary)
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(Color.white.opacity(0.10), lineWidth: 3.5)
                Circle().trim(from: 0, to: left ?? 1)
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                AgentTile(s.agent, size: 40)
            }
            .frame(width: 58, height: 58)
            Text(s.agent.displayName).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
            Text(caption(left)).font(PN.Font.caption()).foregroundStyle(left == nil ? tint : (left! < 0.2 ? PN.Palette.needsInput : PN.Palette.textTertiary))
        }
        .help(help)
    }

    func caption(_ left: Double?) -> String {
        if let left { return "\(Int((left * 100).rounded()))% left" }
        if let c = usage?.contextUsed { return "context \(Int(c))%" }
        return session.state.label
    }

    var help: String {
        guard let u = usage else { return "No usage data from \(session.agent.displayName) yet (Claude Code: install the statusline relay)" }
        var parts: [String] = []
        if let w = u.weekUsed { parts.append("Week: \(Int(100 - w))% left") }
        if let r = u.fiveHourResetsAt { parts.append("Resets \(r.formatted(date: .omitted, time: .shortened))") }
        if let c = u.costUSD { parts.append(String(format: "Session ≈ $%.2f (estimate)", c)) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - All sessions (Figma 21)

struct AllSessionsView: View {
    let service: AgentsService
    @Bindable var ui: AgentsUIState

    var body: some View {
        let store = service.store
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                group("NEEDS YOU", store.needsYou)
                group("RUNNING", store.running)
                group("COMPLETED", store.completed, archive: true)
            }
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder
    func group(_ title: String, _ items: [AgentSession], archive: Bool = false) -> some View {
        if !items.isEmpty {
            Text("\(title) · \(items.count)").font(PN.Font.overline()).tracking(0.8).foregroundStyle(PN.Palette.textTertiary)
                .padding(.top, 2)
            ForEach(items.prefix(20)) { s in
                SessionRow(session: s, service: service, ui: ui, archive: archive)
                ForEach(service.store.children(of: s.key).filter { $0.state == .running }) { c in
                    HStack(spacing: 6) {
                        Circle().fill(PN.Palette.running).frame(width: 5, height: 5)
                        Text("\(c.title) · \(c.currentStep?.title ?? "Working")").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                    }
                    .padding(.leading, 40)
                }
            }
            if items.count > 20 { Text("+\(items.count - 20) more").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary) }
        }
    }
}

struct SessionRow: View {
    let session: AgentSession
    let service: AgentsService
    @Bindable var ui: AgentsUIState
    let archive: Bool

    var body: some View {
        let s = session
        HStack(spacing: 10) {
            Button { ui.focusedKey = s.key; ui.showAll = false } label: {
                HStack(spacing: 10) {
                    AgentTile(s.agent, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s.agent.displayName).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                            Text(s.displayTitle).font(PN.Font.caption()).foregroundStyle(PN.Palette.allow)
                        }
                        subtitle
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            trailing
        }
    }

    @ViewBuilder var subtitle: some View {
        let s = session
        if let ask = s.pending.first {
            Text(ask.title).font(PN.Font.caption()).foregroundStyle(PN.Palette.needsInput).lineLimit(1)
        } else if s.state == .needsAnswer {
            Text(s.question ?? "Asked a question").font(PN.Font.caption()).foregroundStyle(PN.Palette.needsInput).lineLimit(1)
        } else if s.state == .done, let a = s.turnStartedAt, let b = s.turnEndedAt {
            Text("Done · \(Format.duration(b.timeIntervalSince(a)))").font(PN.Font.caption()).foregroundStyle(PN.Palette.done)
        } else if s.state == .failed {
            Text(s.lastMessage ?? "Failed").font(PN.Font.caption()).foregroundStyle(PN.Palette.error).lineLimit(1)
        } else if let step = s.currentStep {
            StepElapsedText(step: step)
        } else {
            Text(s.state.label).font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
        }
    }

    @ViewBuilder var trailing: some View {
        let s = session
        if let ask = s.pending.first {
            if ask.canDecide {
                PillButton("Deny", role: .glass) { service.hub.broker.decide(ask.id, allow: false) }
                PillButton(ask.risk.isDestructive ? "Review" : "Allow", role: .allow) {
                    if ask.risk.isDestructive { ui.focusedKey = s.key; ui.showAll = false } // second confirm lives on the card
                    else { service.hub.broker.decide(ask.id, allow: true) }
                }
            } else {
                PillButton("Jump", role: .glass) { service.jump(sessionKey: s.key) }
            }
        } else if s.state == .running, let t = s.turnStartedAt {
            Elapsed(since: t, tint: PN.Palette.textSecondary)
        } else if archive {
            Button("Archive") { service.store.remove(s.key) }.buttonStyle(.plain)
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
        }
    }
}

struct StepElapsedText: View {
    let step: Step
    var body: some View {
        TimelineView(.periodic(from: step.startedAt, by: 1)) { ctx in
            let t = ctx.date.timeIntervalSince(step.startedAt)
            Text(t >= 8 ? "\(step.title) · \(Format.clock(t))" : step.title)
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
