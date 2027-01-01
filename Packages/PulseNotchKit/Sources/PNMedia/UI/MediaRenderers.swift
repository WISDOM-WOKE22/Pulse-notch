import SwiftUI
import PNCore
import PNDesign

/// Compact wings and peeks for music (LIVE_ACTIVITIES L12/L12c/L13, MUSIC M01/M06).
@MainActor
public enum MediaRenderers {
    public static func register(in registry: RendererRegistry, hub: MediaHub) {
        registry.register("media.nowPlaying", ActivityRenderer(
            leading: { _, _ in AnyView(CompactArt(hub: hub)) },
            trailing: { a, _ in AnyView(Visualizer(playing: a.content.meta["playing"] == "1", colors: hub.artwork?.colors ?? [], bars: 4, height: 14)) },
            banner: { a, ctx in AnyView(TrackPeek(activity: a, hub: hub, redacted: ctx.redacted)) },
            bubble: { a, _ in AnyView(BubbleArt(hub: hub, playing: a.content.meta["playing"] == "1")) }))
        registry.register("media.track", ActivityRenderer(
            leading: { _, _ in AnyView(CompactArt(hub: hub)) },
            trailing: { _, _ in AnyView(Visualizer(playing: true, colors: hub.artwork?.colors ?? [], bars: 4, height: 14)) },
            banner: { a, ctx in AnyView(TrackPeek(activity: a, hub: hub, redacted: ctx.redacted)) }))
        registry.register("media.lyricLine", ActivityRenderer(
            leading: { _, _ in AnyView(CompactArt(hub: hub)) },
            trailing: { _, _ in AnyView(Visualizer(playing: true, colors: hub.artwork?.colors ?? [], bars: 4, height: 14)) },
            banner: { a, ctx in AnyView(LyricLinePeek(activity: a, hub: hub, redacted: ctx.redacted)) }))
        registry.register("media.identify", ActivityRenderer(
            leading: { _, _ in AnyView(Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.running)) },
            banner: { a, ctx in AnyView(IdentifyPeek(activity: a, perform: ctx.perform)) }))
        registry.register("media.upnext", ActivityRenderer(
            leading: { _, _ in AnyView(CompactArt(hub: hub)) },
            banner: { a, ctx in AnyView(UpNextPeek(activity: a, hub: hub, redacted: ctx.redacted, perform: ctx.perform)) }))
    }
}

/// Split Island bubble: album art, a touch larger than the wing art; dims slightly when paused.
struct BubbleArt: View {
    let hub: MediaHub
    let playing: Bool
    var body: some View {
        let wide = hub.ownerIsVideo && !hub.artworkIsAppIcon
        ArtworkView(hub.artwork?.small, size: wide ? 20 : 24, radius: wide ? 5 : 7, aspect: wide ? 16 / 9 : 1, isIcon: hub.artworkIsAppIcon)
            .id(hub.artwork?.key ?? "none")
            .opacity(playing ? 1 : 0.6)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: hub.artwork?.key)
            .accessibilityLabel("Now playing")
    }
}

struct CompactArt: View {
    let hub: MediaHub
    var body: some View {
        // Video: the poster as a wide thumbnail (Figma V02); no artwork: the app's own icon (V04).
        let wide = hub.ownerIsVideo && !hub.artworkIsAppIcon
        ArtworkView(hub.artwork?.small, size: wide ? 19 : 22, radius: wide ? 5 : 6, aspect: wide ? 16 / 9 : 1, isIcon: hub.artworkIsAppIcon)
            .id(hub.artwork?.key ?? "none")
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            .animation(.spring(response: 0.45, dampingFraction: 0.6), value: hub.artwork?.key)
    }
}

/// L12/L13: art flips/slides in, title + artist, mini visualiser.
struct TrackPeek: View {
    let activity: Activity
    let hub: MediaHub
    let redacted: Bool

    var body: some View {
        HStack(spacing: PN.Space.md) {
            ArtworkView(hub.artwork?.large, size: 48, radius: 10)
                .id(hub.artwork?.key ?? activity.content.title)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                        removal: .move(edge: .leading).combined(with: .opacity)))
                .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(redacted ? "Now Playing" : activity.content.title)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if !redacted {
                    Text(activity.content.subtitle ?? "").font(PN.Font.body()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                }
            }
            .id(activity.content.title)
            .transition(.opacity.combined(with: .offset(y: 8)))
            Spacer(minLength: PN.Space.sm)
            Visualizer(playing: activity.content.meta["playing"] != "0", colors: hub.artwork?.colors ?? [], bars: 5, height: 20)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: activity.content.title)
    }
}

/// M01: art · current lyric line centred · visualiser.
struct LyricLinePeek: View {
    let activity: Activity
    let hub: MediaHub
    let redacted: Bool

    var body: some View {
        HStack(spacing: PN.Space.md) {
            ArtworkView(hub.artwork?.small, size: 28, radius: 7)
            Spacer(minLength: 0)
            Text(redacted ? "Now Playing" : activity.content.meta["lyric"] ?? "")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                .lineLimit(1).multilineTextAlignment(.center)
                .id(activity.content.meta["lyric"])
                .transition(.opacity)
            Spacer(minLength: 0)
            Visualizer(playing: true, colors: hub.artwork?.colors ?? [], bars: 5, height: 18)
        }
        .animation(.easeOut(duration: 0.25), value: activity.content.meta["lyric"])
    }
}

/// M06: stacked art (next slides out from behind the current), "Up next · in 0:10", Play now.
struct UpNextPeek: View {
    let activity: Activity
    let hub: MediaHub
    let redacted: Bool
    let perform: @MainActor (ActivityAction) -> Void
    @State private var shown = false

    var body: some View {
        HStack(spacing: PN.Space.md) {
            ZStack(alignment: .leading) {
                ArtworkView(hub.artwork?.small, size: 40, radius: 9).opacity(0.5).offset(x: -10)
                AsyncArt(url: activity.content.meta["art"].flatMap(URL.init(string:)), size: 48)
                    .offset(x: shown ? 6 : -10)
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
            }
            .frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                TimelineView(.periodic(from: .now, by: 1)) { tl in
                    Text("Up next · in \(remaining(tl.date))").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                }
                Text(redacted ? "Next song" : activity.content.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if !redacted { Text(activity.content.subtitle ?? "").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1) }
            }
            Spacer(minLength: PN.Space.sm)
            ForEach(activity.actions) { action in
                PillButton(action.title, symbol: "forward.end", role: .glass) { perform(action) }
            }
        }
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.68).delay(0.1)) { shown = true } }
    }

    private func remaining(_ now: Date) -> String {
        guard let ends = Double(activity.content.meta["ends"] ?? "") else { return activity.content.trailing ?? "" }
        return TimeText.string(max(0, ends - now.timeIntervalSince1970))
    }
}

/// L14: concentric rings while listening → art + title, Open in Music / Copy; or "Couldn't recognise that".
struct IdentifyPeek: View {
    let activity: Activity
    let perform: @MainActor (ActivityAction) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = activity.content.meta["phase"] ?? ""
        HStack(spacing: PN.Space.md) {
            ZStack {
                if phase == "listening" {
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        ZStack {
                            ForEach(0..<3, id: \.self) { i in
                                let p = reduceMotion ? Double(i) / 3 : (t / 1.2 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                                Circle().stroke(PN.Palette.running.opacity(0.9 * (1 - p)), lineWidth: 2)
                                    .frame(width: 14 + 34 * p, height: 14 + 34 * p)
                            }
                            Image(systemName: "waveform").font(.system(size: 13, weight: .bold)).foregroundStyle(PN.Palette.textPrimary)
                        }
                    }
                } else if phase == "found" {
                    AsyncArt(url: URL(string: activity.content.meta["art"] ?? ""), size: 48)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 22, weight: .medium))
                        .foregroundStyle(PN.Palette.textSecondary)
                }
            }
            .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.content.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                if let sub = activity.content.subtitle {
                    Text(sub).font(PN.Font.body()).foregroundStyle(PN.Palette.textSecondary).lineLimit(2)
                }
            }
            Spacer(minLength: PN.Space.sm)
            ForEach(activity.actions) { action in
                PillButton(action.title, role: action.role == .primary ? .allow : .glass) { perform(action) }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: phase)
    }
}
