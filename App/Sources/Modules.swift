import SwiftUI
import PNCore
import PNDesign
import PNShell
import PNSystem
import PNAgents
import PNCommands
import PNMedia
import PNCalendar

/// The island's module tabs (F30).
@MainActor
enum Modules {
    static func make(store: NotchStateStore, shared: IslandShared, agents: AgentsService, agentsUI: AgentsUIState, commands: CommandWatcher,
                     media: MediaController, settings: SettingsStore, volume: VolumeControl,
                     calendar: CalendarService) -> [IslandModule] {
        func count(_ category: ActivityCategory) -> Int { store.resolution.expanded.filter { $0.category == category }.count }
        var home = IslandModule(id: "home", title: "Home", symbol: "house.fill", preferredHeight: 200,
                                content: { AnyView(HomeView(store: store, shared: shared)) })
        home.height = { shared.homeModules.count > 3 ? 256 : 200 } // two rows of tiles
        // Home-only tile; its full view is Agents › Usage.
        var usage = IslandModule(id: "usage", title: "Usage", symbol: "gauge.with.dots.needle.67percent",
                                 homeTile: { AnyView(HomeTile("Usage today", symbol: "gauge.with.dots.needle.67percent") {
                                     UsageHomeTile(service: agents, presenting: store.isPresenting)
                                 }) }, showsInTabBar: false)
        usage.showsOnHome = { agents.countsDailyUsage && !agents.usageOverview.rows.isEmpty }
        usage.onTileTap = { agentsUI.mode = .usage; shared.select("agents") }
        var agentsModule =
            IslandModule(id: "agents", title: "Agents", symbol: "sparkles", preferredHeight: 360,
                         badge: { agents.store.needsYou.count },
                         content: { AnyView(AgentsModuleView(service: agents, ui: agentsUI)) },
                         homeTile: { AnyView(HomeTile("Agents", symbol: "sparkles", urgent: !agents.store.needsYou.isEmpty) {
                             AgentsSummary(store: agents.store)
                         }) }, drawsOwnHeader: true)
        agentsModule.height = { agentsUI.mode == .usage ? agents.usageHeight : 360 }
        return [
            home, agentsModule, usage,
            IslandModule(id: "commands", title: "Commands", symbol: "terminal.fill", preferredHeight: 240,
                         badge: { commands.commands.filter(\.running).count },
                         content: { AnyView(CommandsView(watcher: commands)) }, drawsOwnHeader: true),
            IslandModule(id: "media", title: "Media", symbol: "play.fill",
                         preferredHeight: 320,
                         content: { AnyView(MediaModule(media: media, settings: settings, volume: volume)) },
                         homeTile: { AnyView(HomeTile("Media", symbol: "music.note") {
                             MediaHomeTile(media: media, presenting: store.isPresenting)
                         }) }, drawsOwnHeader: true),
            IslandModule(id: "calendar", title: "Calendar", symbol: "calendar", preferredHeight: 300,
                         content: { AnyView(CalendarModuleView(service: calendar, presenting: store.isPresenting)) },
                         drawsOwnHeader: true),
            IslandModule(id: "battery", title: "Battery", symbol: "battery.75percent",
                         homeTile: { AnyView(BatteryHomeTile()) }, showsInTabBar: false),
        ]
    }
}

/// The hover strip (Figma 27–29): the song beside today's AI usage.
extension Modules {
    static func strip(store: NotchStateStore, island: IslandController, agents: AgentsService, agentsUI: AgentsUIState, media: MediaController) -> IslandStrip {
        let openUsage: () -> Void = { [weak island] in
            agentsUI.mode = .usage
            island?.open(module: "agents")
        }
        return IslandStrip(
            isAvailable: { !agents.usageOverview.rows.isEmpty },
            content: { [weak island] in
                let song = media.hub.owner
                return AnyView(UsageStripView(service: agents, presenting: store.isPresenting, hasSong: song != nil,
                                              openSong: { island?.open(module: "media") }, openUsage: openUsage) {
                    HStack(spacing: 12) {
                        ArtworkView(media.hub.artwork?.small, size: 40, radius: 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.isPresenting ? "Now Playing" : song?.track.title ?? "")
                                .font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                            if !store.isPresenting, let artist = song?.track.artist, !artist.isEmpty {
                                Text(artist).font(.system(size: 13)).foregroundStyle(PN.Palette.textSecondary)
                            }
                        }
                        .lineLimit(1)
                    }
                })
            },
            open: openUsage)
    }
}

/// Live activities of one category, as glass rows (until each module has its real view).
struct ActivityList<Empty: View>: View {
    let store: NotchStateStore
    let category: ActivityCategory
    let empty: Empty

    var body: some View {
        let items = store.resolution.expanded.filter { $0.category == category }
        if items.isEmpty {
            empty
        } else {
            ScrollView {
                VStack(spacing: PN.Space.sm) {
                    ForEach(items) { a in
                        HStack(spacing: PN.Space.sm) {
                            StatusIndicator(a.content.status, size: 10)
                            Text(store.isPresenting ? Redaction.title(for: a) : a.content.title)
                                .font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                            if !store.isPresenting, let s = a.content.subtitle {
                                Text(s).font(PN.Font.body()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            ForEach(a.actions) { action in
                                PillButton(action.title, role: action.role == .primary ? .allow : .glass) { store.perform(action, on: a) }
                            }
                        }
                        .padding(.horizontal, PN.Space.md).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }
}

struct CountLine: View {
    let count: Int
    let noun: String
    let empty: String

    var body: some View {
        Text(count == 0 ? empty : "\(count) \(noun)\(count == 1 ? "" : "s")")
            .font(count == 0 ? PN.Font.caption() : PN.Font.bodyEmphasis())
            .foregroundStyle(count == 0 ? PN.Palette.textSecondary : PN.Palette.textPrimary)
    }
}

/// Home tile summary (AGENTS.md §10): "1 needs you · 2 running · 3 done".
struct AgentsSummary: View {
    let store: SessionStore

    var body: some View {
        let parts = [(store.needsYou.count, "needs you"), (store.running.count, "running"),
                     (store.completed.filter { $0.state == .done }.count, "done")].filter { $0.0 > 0 }
        if parts.isEmpty {
            Text("No sessions").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
        } else {
            Text(parts.map { "\($0.0) \($0.1)" }.joined(separator: " · "))
                .font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(2)
        }
    }
}
