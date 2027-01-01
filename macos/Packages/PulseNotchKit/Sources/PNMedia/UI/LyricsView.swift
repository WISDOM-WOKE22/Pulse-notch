import SwiftUI
import PNDesign

/// Figma M03 (synced, word by word) and M08 (consent card, Not synced, Instrumental, No lyrics).
public struct LyricsView: View {
    let hub: MediaHub
    let lyrics: LyricsService
    let onEnable: () -> Void
    let onNotNow: () -> Void
    @State private var textScale: CGFloat = 1
    @State private var userScrolledAt: Date?

    public init(hub: MediaHub, lyrics: LyricsService, onEnable: @escaping () -> Void, onNotNow: @escaping () -> Void) {
        self.hub = hub
        self.lyrics = lyrics
        self.onEnable = onEnable
        self.onNotNow = onNotNow
    }

    public var body: some View {
        Group {
            if !lyrics.enabled {
                ConsentCard(onEnable: onEnable, onNotNow: onNotNow)
            } else {
                switch lyrics.state {
                case .synced:
                    if let t = lyrics.timeline { SyncedLines(hub: hub, timeline: t, scale: textScale) }
                case .plain:
                    if let t = lyrics.timeline { PlainLines(hub: hub, timeline: t, scale: textScale) }
                case .loading:
                    StateCard(symbol: "quote.opening", title: "Finding lyrics…", message: nil)
                case .instrumental:
                    StateCard(symbol: "mic", title: "Instrumental", message: "No words in this one. Enjoy the music.") {
                        Visualizer(playing: hub.owner?.isPlaying ?? false, colors: [PN.Palette.focus, PN.Palette.focus.opacity(0.6)], bars: 11, height: 28)
                    }
                case .notFound:
                    StateCard(symbol: "sparkles", title: "No lyrics found", message: "Nothing matched this song yet.") {
                        Button("Search again") { lyrics.retry() }.buttonStyle(.plain).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textSecondary)
                    }
                case .blockedByPolicy:
                    StateCard(symbol: "lock", title: "Lyrics are off for Spotify",
                              message: "Spotify's rules don't allow other lyrics next to its songs while your Spotify key is connected.")
                case .failed(let m):
                    StateCard(symbol: "exclamationmark.triangle", title: "Couldn't load lyrics", message: m) {
                        Button("Try again") { lyrics.retry() }.buttonStyle(.plain).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textSecondary)
                    }
                case .off:
                    StateCard(symbol: "quote.opening", title: "No lyrics for this", message: "Podcasts, audiobooks and video don't show lyrics.")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .safeAreaInset(edge: .bottom) { if lyrics.enabled, lyrics.timeline != nil { footer } }
    }

    private var footer: some View {
        HStack(spacing: PN.Space.sm) {
            Image(systemName: "checkmark.circle").font(.system(size: 11, weight: .semibold)).foregroundStyle(PN.Palette.done)
            Text(footerText).font(.system(size: 11, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            Spacer()
            if lyrics.timeline?.isSynced == true {
                HStack(spacing: 10) {
                    Button("−0.5s") { lyrics.nudge(by: -1) }
                    Text(String(format: "Sync %+.1f", lyrics.nudge).replacingOccurrences(of: "+0.0", with: "0.0"))
                        .foregroundStyle(PN.Palette.textPrimary)
                        .onTapGesture(count: 2) { lyrics.resetNudge() }
                    Button("+0.5s") { lyrics.nudge(by: 1) }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(PN.Palette.textSecondary)
                .padding(.horizontal, 10).frame(height: 24)
                .background(Capsule().fill(PN.Palette.glass))
                .help("Lyrics early or late? Nudge them. Double-click Sync to reset.")
            }
            Button { textScale = textScale >= 1.2 ? 0.9 : textScale + 0.15 } label: {
                Text("Aa").font(.system(size: 13, weight: .medium)).foregroundStyle(PN.Palette.textSecondary).frame(width: 26, height: 24)
            }
            .buttonStyle(.plain).help("Text size")
        }
        .padding(.top, 4)
    }

    private var footerText: String {
        let kind = lyrics.timeline?.hasWordTiming == true ? "Synced lyrics · word timing"
            : (lyrics.timeline?.isSynced == true ? "Synced lyrics" : "Not synced · scrolls with the song")
        return [kind, lyrics.attribution].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Previous line dim, the current line large with word fill, next lines fading (M03 / Motion M10).
struct SyncedLines: View {
    let hub: MediaHub
    let timeline: LyricTimeline
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !(hub.owner?.isPlaying ?? false))) { tl in
            let elapsed = hub.owner?.elapsed(at: tl.date) ?? 0
            let current = timeline.lineIndex(at: elapsed) ?? -1
            let progress = timeline.wordProgress(at: elapsed)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10 * scale) {
                        ForEach(Array(timeline.lines.enumerated()), id: \.offset) { i, line in
                            LyricLineView(line: line, state: i < current ? .past : (i == current ? .current : .upcoming(i - current)),
                                          fill: i == current ? fill(line: line, progress: progress, elapsed: elapsed) : 0,
                                          scale: scale, reduceMotion: reduceMotion)
                                .id(i)
                                .onTapGesture { hub.send(.seek(line.start - timeline.offset + 0.05)) }
                        }
                        Color.clear.frame(height: 60)
                    }
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.never)
                .onChange(of: current) { _, new in
                    guard new >= 0 else { return }
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.82)) {
                        proxy.scrollTo(max(0, new - 1), anchor: .top)
                    }
                }
                .onAppear { if current > 0 { proxy.scrollTo(current - 1, anchor: .top) } }
            }
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
        }
    }

    /// 0…1 across the current line: word-accurate when timings exist, else linear over the line.
    private func fill(line: LyricTimeline.Line, progress: (line: Int, word: Int, fraction: Double)?, elapsed: TimeInterval) -> Double {
        if let words = line.words, !words.isEmpty, let p = progress {
            let total = words.reduce(0) { $0 + $1.text.count + 1 }
            let before = words.prefix(p.word).reduce(0) { $0 + $1.text.count + 1 }
            let cur = Double(words[min(p.word, words.count - 1)].text.count + 1) * p.fraction
            return (Double(before) + cur) / Double(max(1, total))
        }
        let t = elapsed + timeline.offset
        return min(1, max(0, (t - line.start) / max(0.1, line.end - line.start)))
    }
}

struct LyricLineView: View {
    enum LineState: Equatable { case past, current, upcoming(Int) }
    let line: LyricTimeline.Line
    let state: LineState
    let fill: Double
    let scale: CGFloat
    let reduceMotion: Bool

    var body: some View {
        let isCurrent = state == .current
        let base = Text(line.isGap ? "♪" : line.text)
            .font(.system(size: (isCurrent ? 15 : 13) * scale, weight: isCurrent ? .bold : .medium))
        ZStack(alignment: .leading) {
            base.foregroundStyle(PN.Palette.textPrimary.opacity(opacity))
            if isCurrent {
                // A bright copy revealed left to right (lyric.fill); Reduce Motion: whole-line highlight.
                base.foregroundStyle(PN.Palette.textPrimary)
                    .mask(alignment: .leading) {
                        GeometryReader { g in Rectangle().frame(width: reduceMotion ? g.size.width : g.size.width * fill) }
                    }
            }
        }
        .scaleEffect(isCurrent || reduceMotion ? 1 : 0.97, anchor: .leading)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.82), value: isCurrent)
        .contentShape(Rectangle())
        .contextMenu {
            Button("Copy line") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(line.text, forType: .string)
            }
        }
    }

    private var opacity: Double {
        switch state {
        case .past: 0.35
        case .current: 0.45
        case .upcoming(let n): n == 1 ? 0.75 : (n == 2 ? 0.6 : max(0.25, 0.6 - Double(n - 2) * 0.15))
        }
    }
}

/// Not synced: plain lyrics scroll with the song's progress.
struct PlainLines: View {
    let hub: MediaHub
    let timeline: LyricTimeline
    let scale: CGFloat

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let s = hub.owner
            let line = s.flatMap { timeline.progressLine(at: $0.elapsed(at: tl.date), duration: $0.track.duration) } ?? 0
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 8 * scale) {
                        ForEach(Array(timeline.lines.enumerated()), id: \.offset) { i, l in
                            Text(l.text).font(.system(size: 13 * scale, weight: .medium))
                                .foregroundStyle(PN.Palette.textPrimary.opacity(abs(i - line) <= 1 ? 0.9 : 0.45)).id(i)
                        }
                    }
                }
                .scrollIndicators(.never)
                .onChange(of: line) { _, n in withAnimation(.easeInOut(duration: 0.6)) { proxy.scrollTo(max(0, n - 1), anchor: .top) } }
            }
        }
    }
}

/// M08 consent card: lyrics are opt-in, come from a community library, never saved.
struct ConsentCard: View {
    let onEnable: () -> Void
    let onNotNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: PN.Space.sm) {
            HStack(spacing: PN.Space.sm) {
                Image(systemName: "quote.opening").font(.system(size: 18, weight: .bold)).foregroundStyle(PN.Palette.running)
                Text("Show lyrics in the notch?").font(.system(size: 14, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
            }
            Text("Lyrics come from a community lyrics library and are matched to the song by title, artist and length. They're shown live and never saved to disk.")
                .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Not now", action: onNotNow).buttonStyle(.plain).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textSecondary)
                    .padding(.horizontal, 10)
                PillButton("Turn on lyrics", role: .allow, action: onEnable)
            }
        }
        .padding(PN.Space.lg)
        .background(RoundedRectangle(cornerRadius: PN.Radius.card, style: .continuous).fill(PN.Palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: PN.Radius.card, style: .continuous).strokeBorder(PN.Palette.running.opacity(0.55), lineWidth: 1))
    }
}

struct StateCard<Extra: View>: View {
    let symbol: String
    let title: String
    let message: String?
    let extra: Extra

    init(symbol: String, title: String, message: String?, @ViewBuilder extra: () -> Extra = { EmptyView() }) {
        self.symbol = symbol
        self.title = title
        self.message = message
        self.extra = extra()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textSecondary)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
            }
            if let message { Text(message).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).fixedSize(horizontal: false, vertical: true) }
            extra
        }
        .padding(PN.Space.md)
        .frame(maxWidth: 320, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
    }
}
