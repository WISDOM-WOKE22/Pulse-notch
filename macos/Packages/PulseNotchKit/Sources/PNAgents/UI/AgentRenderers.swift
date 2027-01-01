import PNCore
import PNDesign
import SwiftUI

/// Renderers for agent activities (AGENTS.md §7.1, Figma Screens 10, 22–26).
@MainActor
public enum AgentRenderers {
    public static func register(in registry: RendererRegistry) {
        registry.register("agent", ActivityRenderer(
            leading: { a, _ in AnyView(AgentWingLeading(activity: a)) },
            trailing: { a, ctx in AnyView(AgentWingTrailing(activity: a, groupCount: ctx.groupCount)) },
            banner: { a, ctx in
                switch a.kind {
                case .agentNeedsInput: AnyView(AgentAttentionBanner(activity: a, context: ctx))
                case .completed: AnyView(AgentFinishedBanner(activity: a, context: ctx))
                default: AnyView(AgentRunningBanner(activity: a, context: ctx))
                }
            },
            bubble: { a, _ in AnyView(AgentBubble(activity: a)) }))
    }
}

/// Split Island bubble: the agent's logo inside its status ring (Figma S06).
struct AgentBubble: View {
    let activity: Activity
    @State private var spin = false
    @Environment(\.pnMotion) private var motion
    var body: some View {
        let agent = AgentKind(wire: activity.content.meta["agent"] ?? "")
        let tint = activity.content.status.tint
        ZStack {
            Circle().stroke(tint.opacity(0.22), lineWidth: 2)
            if let p = activity.content.progress {
                Circle().trim(from: 0, to: p).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
            } else if activity.kind == .agentRunning {
                Circle().trim(from: 0, to: 0.3).stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .onAppear {
                        guard motion.allowsScale else { return }
                        withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { spin = true }
                    }
            }
            AgentTile(agent, size: 16)
        }
        .frame(width: 26, height: 26)
        .accessibilityLabel("\(activity.content.meta["agentName"] ?? "Agent") running")
    }
}

struct AgentWingLeading: View {
    let activity: Activity
    var body: some View {
        let agent = AgentKind(wire: activity.content.meta["agent"] ?? "")
        let groups = activity.kind == .agentRunning ? ProviderGroup.groups(of: activity) : []
        HStack(spacing: 6) {
            if groups.count > 1 { AgentLogoStack(agents: groups.map(\.agent)) } else { AgentTile(agent, size: 20) }
            if activity.kind == .agentRunning, groups.count <= 1, let p = activity.content.progress {
                ProgressRing(value: p, tint: PN.Palette.running, lineWidth: 2).frame(width: 12, height: 12)
            }
        }
    }
}

struct AgentWingTrailing: View {
    let activity: Activity
    let groupCount: Int
    var body: some View {
        if groupCount > 1 {
            Badge("\(groupCount)", tint: activity.content.status.tint.opacity(0.85))
        } else if activity.kind == .agentRunning {
            // No timer: a spinner per provider, with the number of its sessions inside.
            AgentProviderSpinners(groups: ProviderGroup.groups(of: activity))
        } else {
            StatusIndicator(activity.content.status, size: 10)
        }
    }
}

/// Two-line text block used by every agent peek.
struct PeekText: View {
    // Shown at full width before the buttons get space (Figma 10: the title is never cut).
    let title: String
    let subtitle: String?
    var mono = false
    var subtitleTint: Color = PN.Palette.textSecondary
    @Environment(\.pnTextScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(PN.Font.bodyEmphasis(scale)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                .minimumScaleFactor(0.85)
            if let subtitle {
                Text(subtitle).font(mono ? PN.Font.mono(scale * 0.95) : PN.Font.caption(scale * 1.08))
                    .foregroundStyle(subtitleTint).lineLimit(1)
            }
        }
    }
}

struct PeekPill: View {
    let title: String
    var primary = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(PN.Font.bodyEmphasis())
                .foregroundStyle(primary ? PN.Palette.allowText : PN.Palette.textPrimary)
                .padding(.horizontal, 14).frame(height: 28)
                .background(Capsule().fill(primary ? PN.Palette.allow : Color.white.opacity(0.14)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Permission and question peeks (Figma 10, 23, 24). Deny · Allow arm after 400 ms; a destructive
/// command needs Allow twice (AGENTS.md §8.4). Observe mode shows Jump.
struct AgentAttentionBanner: View {
    let activity: Activity
    let context: RenderContext
    @State private var armed = false
    @State private var confirming = false

    var body: some View {
        let meta = activity.content.meta
        let agent = AgentKind(wire: meta["agent"] ?? "")
        let queue = Int(meta["queue"] ?? "1") ?? 1
        let isQuestion = meta["permission"] == nil
        HStack(spacing: 14) {
            AgentTile(agent, size: 40, badge: isQuestion ? .question : .permission)
            Group {
            if context.redacted {
                PeekText(title: "An agent needs you", subtitle: nil)
            } else if isQuestion {
                PeekText(title: activity.content.title, subtitle: activity.content.subtitle)
            } else {
                PeekText(title: queue > 1 ? "\(queue) agents need you" : activity.content.title,
                         subtitle: confirming ? "Press Allow again to confirm" : (meta["detail"] ?? activity.content.subtitle),
                         mono: !confirming, subtitleTint: confirming || meta["risk"] != nil ? PN.Palette.error : PN.Palette.allow)
            }
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            if queue > 1 && !isQuestion {
                Text("1 of \(queue)").font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary)
                    .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(Color.white.opacity(0.10)))
            }
            ForEach(activity.actions.filter { !(isQuestion && $0.id.hasPrefix("agents.jump")) }) { action in
                let allow = action.id.hasPrefix("agents.allow")
                PeekPill(title: allow && confirming ? "Confirm" : action.title, primary: allow || action.id.hasPrefix("agents.open")) {
                    tap(action, destructive: meta["destructive"] != nil)
                }
                .disabled(!armed && (allow || action.id.hasPrefix("agents.deny")))
                .opacity(!armed && allow ? 0.6 : 1)
            }
        }
        .task(id: activity.id) {
            armed = false
            confirming = false
            try? await Task.sleep(for: .milliseconds(400))
            armed = true
        }
        .accessibilityElement(children: .contain)
    }

    private func tap(_ action: ActivityAction, destructive: Bool) {
        if action.id.hasPrefix("agents.allow"), destructive, !confirming {
            confirming = true
            return
        }
        context.perform(action)
    }
}

/// Done / failed peeks, grouped when several finish together (Figma 25, 26).
struct AgentFinishedBanner: View {
    let activity: Activity
    let context: RenderContext

    var body: some View {
        let meta = activity.content.meta
        let agent = AgentKind(wire: meta["agent"] ?? "")
        let failed = activity.content.status == .error
        let others = (meta["batchAgents"] ?? "").split(separator: ",").map { AgentKind(wire: String($0)) }
        let grouped = context.groupCount > 1 || others.count > 1
        let name = meta["agentName"] ?? agent.displayName
        HStack(spacing: 14) {
            AgentTile(agent, size: 40, badge: failed ? .failed : .done)
            if context.redacted {
                PeekText(title: failed ? "An agent failed" : "Agent finished", subtitle: nil)
            } else if grouped {
                PeekText(title: "\(max(context.groupCount, others.count)) agents \(failed ? "failed" : "finished")",
                         subtitle: meta["batch"])
            } else if failed {
                PeekText(title: "\(name) · turn failed", subtitle: activity.content.subtitle)
            } else {
                PeekText(title: "\(name) · \(activity.content.title)", subtitle: activity.content.subtitle)
            }
            Spacer(minLength: 8)
            if grouped {
                HStack(spacing: 4) {
                    ForEach(Array(others.dropFirst().prefix(3).enumerated()), id: \.offset) { _, a in AgentTile(a, size: 24) }
                }
            } else if failed, let jump = activity.actions.first {
                PeekPill(title: "Jump") { context.perform(jump) }
            }
        }
    }
}

/// Running peek: tile with spinner badge, "Codex · api", current step, elapsed (Figma 22).
struct AgentRunningBanner: View {
    let activity: Activity
    let context: RenderContext

    var body: some View {
        let meta = activity.content.meta
        let agent = AgentKind(wire: meta["agent"] ?? "")
        HStack(spacing: 14) {
            AgentTile(agent, size: 40, badge: .running)
            PeekText(title: context.redacted ? "Agent running" : "\(meta["agentName"] ?? agent.displayName) · \(activity.content.title)",
                     subtitle: context.redacted ? nil : activity.content.subtitle)
            Spacer(minLength: 8)
            Elapsed(since: activity.startedAt, font: PN.Font.numeral(13), tint: PN.Palette.textTertiary)
        }
    }
}
