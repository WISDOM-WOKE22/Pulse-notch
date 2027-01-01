import AppKit
import Foundation
import Observation
import PNCore
import PNDesign
import PNProtocol
import SwiftUI

/// F14 Command Watcher: commands wrapped with `pn run` (or reported with `pn push --agent pn`).
@MainActor
@Observable
public final class CommandWatcher: NotchService {
    public struct Command: Identifiable, Sendable {
        public let id: String
        public var title: String
        public var cwd: String?
        public var startedAt: Date
        public var endedAt: Date?
        public var exitMessage: String?
        public var succeeded: Bool?
        public var progress: Double?
        /// Reported by the shell integration (not `pn run`).
        public var fromShell = false
        public var running: Bool { endedAt == nil }
    }

    public nonisolated let id = "commands"
    public nonisolated let category: ActivityCategory = .commands
    public private(set) var commands: [Command] = []
    @ObservationIgnored private weak var sink: (any ActivitySink)?
    /// Finished commands shorter than this don't peek (F14: only long commands are interesting).
    public var minimumDuration: TimeInterval = 10

    public init() {}

    public func start(sink: any ActivitySink) async throws { self.sink = sink }
    public func stop() async {}

    /// Messages from the socket with `agent == "pn"`.
    public func ingest(_ msg: HookMessage) {
        let json = (try? JSONSerialization.jsonObject(with: Data(msg.raw.utf8))) as? [String: Any] ?? [:]
        let key = (json["session"] as? String) ?? "\(msg.env.pid ?? 0)"
        let title = (json["title"] as? String) ?? "Command"
        switch msg.event {
        case "start":
            commands.removeAll { $0.id == key }
            var c = Command(id: key, title: title, cwd: json["detail"] as? String ?? msg.env.cwd, startedAt: msg.ts)
            c.fromShell = (json["source"] as? String) == "shell"
            // The shell reports only after 3 s; date the start back so the clock is right.
            if c.fromShell { c.startedAt = msg.ts.addingTimeInterval(-3) }
            commands.insert(c, at: 0)
            if commands.count > 30 { commands.removeLast(commands.count - 30) }
        case "progress":
            if let i = index(key) { commands[i].progress = json["progress"] as? Double }
        case "done", "failed":
            if let i = index(key) {
                commands[i].endedAt = msg.ts
                commands[i].succeeded = msg.event == "done"
                commands[i].exitMessage = json["message"] as? String
            }
        default: return
        }
        publish(key)
    }

    public func clearFinished() {
        for c in commands where !c.running { sink?.remove(id: "commands.done.\(c.id)") }
        commands.removeAll { !$0.running }
    }

    private func index(_ key: String) -> Int? { commands.firstIndex { $0.id == key } }

    private func publish(_ key: String) {
        guard let c = commands.first(where: { $0.id == key }) else { return }
        let runID = "commands.run.\(c.id)"
        if c.running {
            sink?.upsert(Activity(id: runID, kind: .agentRunning, category: .commands,
                                  content: .init(title: c.title, subtitle: c.cwd.map { ($0 as NSString).lastPathComponent }, symbol: "terminal",
                                                 status: .running, progress: c.progress),
                                  renderer: "command", startedAt: c.startedAt))
            return
        }
        sink?.remove(id: runID)
        let elapsed = (c.endedAt ?? c.startedAt).timeIntervalSince(c.startedAt)
        // Long commands peek; a quick failure peeks only for `pn run` (the user asked to watch it).
        guard elapsed >= minimumDuration || (c.succeeded == false && !c.fromShell) else { return }
        let ok = c.succeeded == true
        // F2: a failed watched command ranks with "needs input"; success with "completed".
        sink?.upsert(Activity(id: "commands.done.\(c.id)", kind: ok ? .completed : .agentNeedsInput, category: .commands,
                              lifetime: ok ? .transient(seconds: 5) : .transientThenDot(seconds: 8),
                              content: .init(title: c.title, subtitle: ok ? "Done · \(Self.duration(elapsed))" : (c.exitMessage ?? "Failed"),
                                             symbol: ok ? "checkmark" : "xmark", status: ok ? .done : .error,
                                             meta: ["groupNoun": "commands"]),
                              renderer: "command", startedAt: c.endedAt ?? Date()))
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t)
        return s < 60 ? "\(s)s" : s < 3600 ? "\(s / 60)m \(s % 60)s" : "\(s / 3600)h \((s % 3600) / 60)m"
    }

    // MARK: UI

    public static func register(in registry: RendererRegistry) {
        registry.register("command", ActivityRenderer(
            leading: { a, _ in AnyView(Image(systemName: "terminal").font(.system(size: 12, weight: .semibold)).foregroundStyle(a.content.status.tint)) },
            trailing: { a, ctx in
                if a.kind == .agentRunning {
                    return AnyView(TimelineView(.periodic(from: a.startedAt, by: 1)) { t in
                        Text(clock(t.date.timeIntervalSince(a.startedAt))).font(PN.Font.numeral(12)).foregroundStyle(PN.Palette.running)
                    })
                }
                return ActivityRenderer.standardTrailing(a, ctx)
            }))
    }

    static func clock(_ t: TimeInterval) -> String {
        let s = Int(max(0, t))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Commands tab (Figma 04).
public struct CommandsView: View {
    let watcher: CommandWatcher
    public init(watcher: CommandWatcher) { self.watcher = watcher }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "terminal").font(.system(size: 12, weight: .medium))
                Text("Commands").font(PN.Font.body())
                Spacer()
                if !watcher.commands.isEmpty {
                    Text("pn run · \(watcher.commands.count) watched").font(PN.Font.mono(0.9))
                    if watcher.commands.contains(where: { !$0.running }) {
                        Button("Clear") { watcher.clearFinished() }.buttonStyle(.plain).font(PN.Font.caption())
                    }
                }
            }
            .foregroundStyle(PN.Palette.textSecondary)
            if watcher.commands.isEmpty {
                ModuleEmptyState(symbol: "terminal", title: "No commands yet",
                                 message: "Prefix a long command with `pn run` (e.g. `pn run npm test`) to watch it here and get a peek when it ends.")
            } else {
                ScrollView {
                    VStack(spacing: 10) { ForEach(watcher.commands) { c in CommandRow(command: c) } }
                }
                .scrollIndicators(.never)
            }
        }
    }
}

struct CommandRow: View {
    let command: CommandWatcher.Command
    @State private var copied = false

    var body: some View {
        let c = command
        let failed = c.succeeded == false
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "terminal").font(.system(size: 12, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.10)))
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(c.title).font(PN.Font.mono()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                    Spacer(minLength: 8)
                    trailing
                }
                if failed {
                    Text([c.exitMessage, c.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath }].compactMap { $0 }.joined(separator: " · "))
                        .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                } else if c.running {
                    if let p = c.progress { ProgressBar(value: p, tint: PN.Palette.running) } else { IndeterminateBar() }
                } else {
                    ProgressBar(value: 1, tint: PN.Palette.done)
                }
            }
            if failed {
                Button(copied ? "Copied" : "Copy command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(c.title, forType: .string)
                    copied = true
                }
                .buttonStyle(.plain).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.allowText)
                .padding(.horizontal, 14).frame(height: 30).background(Capsule().fill(PN.Palette.allow))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(failed ? PN.Palette.error.opacity(0.85) : Color.white.opacity(0.06)))
    }

    @ViewBuilder var trailing: some View {
        let c = command
        if c.running {
            TimelineView(.periodic(from: c.startedAt, by: 1)) { t in
                Text(CommandWatcher.clock(t.date.timeIntervalSince(c.startedAt))).font(PN.Font.mono(0.9)).foregroundStyle(PN.Palette.textTertiary)
            }
        } else if c.succeeded == true {
            Text("✓ \(CommandWatcher.duration((c.endedAt ?? c.startedAt).timeIntervalSince(c.startedAt)))")
                .font(PN.Font.mono(0.9)).foregroundStyle(PN.Palette.done)
        } else {
            Text(c.exitMessage ?? "failed").font(PN.Font.mono(0.9)).foregroundStyle(PN.Palette.error)
        }
    }
}

/// Moving highlight for commands with no progress to report.
struct IndeterminateBar: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.10))
                    Capsule().fill(PN.Palette.running).frame(width: g.size.width * 0.3)
                        .offset(x: (g.size.width * 1.3) * t - g.size.width * 0.3)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 4)
    }
}
