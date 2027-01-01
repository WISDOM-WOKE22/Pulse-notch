import SwiftUI
import PNDesign

/// Figma M04 (real queue) and M05 (Apple Music "From playlist" with the honest note).
/// Actions a source can't perform are hidden, not disabled (MUSIC.md §4.4).
public struct UpNextView: View {
    let hub: MediaHub
    let state: QueueState
    let capabilities: QueueCapabilities
    let onPlayNow: (QueueItem) -> Void
    let onRemove: (QueueItem) -> Void
    let onMove: (Int, Int) -> Void
    let onClear: () -> Void
    let onAddKey: () -> Void
    let onRefresh: () -> Void

    public init(hub: MediaHub, state: QueueState, capabilities: QueueCapabilities,
                onPlayNow: @escaping (QueueItem) -> Void, onRemove: @escaping (QueueItem) -> Void,
                onMove: @escaping (Int, Int) -> Void, onClear: @escaping () -> Void,
                onAddKey: @escaping () -> Void, onRefresh: @escaping () -> Void) {
        self.hub = hub
        self.state = state
        self.capabilities = capabilities
        self.onPlayNow = onPlayNow
        self.onRemove = onRemove
        self.onMove = onMove
        self.onClear = onClear
        self.onAddKey = onAddKey
        self.onRefresh = onRefresh
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: PN.Space.sm) {
            switch state {
            case .queue(let context, let items, let canPlayNow, let canReorder):
                if let context {
                    HStack(spacing: 4) {
                        Text("Playing from").foregroundStyle(PN.Palette.textTertiary)
                        Text(context).foregroundStyle(PN.Palette.textPrimary)
                    }
                    .font(PN.Font.caption())
                }
                list(items, canPlayNow: canPlayNow && capabilities.contains(.playNow), canReorder: canReorder && capabilities.contains(.reorder))
                if capabilities.contains(.clear) {
                    HStack {
                        Spacer()
                        Button("Clear", action: onClear).buttonStyle(.plain).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textSecondary)
                    }
                }
            case .fromPlaylist(let name, let items):
                HStack(alignment: .top, spacing: PN.Space.sm) {
                    Image(systemName: "music.note.list").font(.system(size: 14)).foregroundStyle(PN.Palette.textSecondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("From playlist · \(name)").font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                        Text("Music doesn't share its Up Next list, so songs you queued with Play Next won't show here.")
                            .font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(PN.Space.md)
                .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
                .overlay(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).strokeBorder(PN.Palette.hairline, lineWidth: 0.5))
                list(items, canPlayNow: false, canReorder: false)
            case .needsSpotifyKey:
                notice("Add your Spotify key to see the queue.",
                       detail: "Spotify only shares its queue with your own free developer key. It stays in your Keychain.") {
                    PillButton("Add key", role: .glass, action: onAddKey)
                }
            case .loading:
                notice("Loading the queue…", detail: nil) { EmptyView() }
            case .failed(let m):
                notice("Couldn't load the queue", detail: m) { PillButton("Try again", role: .glass, action: onRefresh) }
            case .unavailable:
                notice("No Up Next for this app", detail: "This source doesn't share its queue.") { EmptyView() }
            }
        }
    }

    private func list(_ items: [QueueItem], canPlayNow: Bool, canReorder: Bool) -> some View {
        ScrollView {
            VStack(spacing: 2) {
                if let s = hub.owner {
                    nowPlayingRow(s)
                }
                ForEach(Array(items.prefix(20).enumerated()), id: \.element.id) { i, item in
                    QueueRow(item: item, canPlayNow: canPlayNow, canReorder: canReorder,
                             canRemove: capabilities.contains(.remove),
                             onPlayNow: { onPlayNow(item) }, onRemove: { onRemove(item) },
                             onMoveUp: i > 0 ? { onMove(i, i - 1) } : nil,
                             onMoveDown: i < items.count - 1 ? { onMove(i, i + 1) } : nil)
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func nowPlayingRow(_ s: PlaybackState) -> some View {
        let tint = (hub.artwork?.colors.first) ?? PN.Palette.done
        return HStack(spacing: PN.Space.md) {
            ArtworkView(hub.artwork?.small, size: 34, radius: 7)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.track.title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                Text(s.track.artist).font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            }
            Spacer()
            Visualizer(playing: s.isPlaying, colors: [tint, tint.opacity(0.7)], bars: 5, height: 14)
            Text("Now playing").font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
        }
        .padding(.horizontal, PN.Space.sm).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(PN.Palette.glass))
    }

    private func notice<A: View>(_ title: String, detail: String?, @ViewBuilder action: () -> A) -> some View {
        HStack(spacing: PN.Space.md) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                if let detail { Text(detail).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary) }
            }
            Spacer()
            action()
        }
        .padding(PN.Space.md)
        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
    }
}

struct QueueRow: View {
    let item: QueueItem
    let canPlayNow: Bool
    let canReorder: Bool
    let canRemove: Bool
    let onPlayNow: () -> Void
    let onRemove: () -> Void
    let onMoveUp: (() -> Void)?
    let onMoveDown: (() -> Void)?
    @State private var hover = false

    var body: some View {
        HStack(spacing: PN.Space.md) {
            AsyncArt(url: item.artworkURL, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.track.title).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                Text(item.track.artist).font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            }
            Spacer()
            if item.track.duration > 0 {
                Text(TimeText.string(item.track.duration)).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(PN.Palette.textTertiary)
            }
            if canReorder {
                Menu {
                    if let onMoveUp { Button("Move up", action: onMoveUp) }
                    if let onMoveDown { Button("Move down", action: onMoveDown) }
                    if canRemove { Button("Remove", role: .destructive, action: onRemove) }
                } label: {
                    Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(PN.Palette.textTertiary)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Reorder \(item.track.title)")
            }
        }
        .padding(.horizontal, PN.Space.sm).frame(height: 46)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover && canPlayNow ? PN.Palette.elevated : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { if canPlayNow { onPlayNow() } }
        .help(canPlayNow ? "Play now" : "")
    }
}
