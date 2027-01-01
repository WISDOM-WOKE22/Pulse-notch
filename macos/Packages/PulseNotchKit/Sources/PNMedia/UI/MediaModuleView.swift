import SwiftUI
import AVKit
import PNCore
import PNDesign

/// Which tab the Media module shows; it reopens on the last one used (MUSIC.md §6).
@MainActor
@Observable
public final class MediaUIState {
    public enum Tab: String, CaseIterable, Sendable { case player, lyrics, upNext }
    public var tab: Tab = .player
    /// Bundle id picked in the switcher; nil = follow the owner.
    public var pinnedBundle: String?
    public init() {}
}

/// System output volume, provided by the app (PNSystem) so PNMedia stays independent.
public struct VolumeControl {
    public var get: @MainActor () -> Double
    public var set: @MainActor (Double) -> Void
    public init(get: @escaping @MainActor () -> Double, set: @escaping @MainActor (Double) -> Void) {
        self.get = get
        self.set = set
    }
}

/// Expanded Media module: Player · Lyrics · Up Next (Figma M02–M05).
public struct MediaModuleView<Lyrics: View, UpNext: View>: View {
    let hub: MediaHub
    @Bindable var ui: MediaUIState
    let volume: VolumeControl?
    let glow: Bool
    /// Whether the Up Next tab may appear for this source (MUSIC.md §4.1).
    let upNextAvailable: Bool
    let nextUp: QueueItem?
    let lyrics: () -> Lyrics
    let upNext: () -> UpNext

    public init(hub: MediaHub, ui: MediaUIState, volume: VolumeControl?, glow: Bool = true,
                upNextAvailable: Bool, nextUp: QueueItem?,
                @ViewBuilder lyrics: @escaping () -> Lyrics, @ViewBuilder upNext: @escaping () -> UpNext) {
        self.hub = hub
        self.ui = ui
        self.volume = volume
        self.glow = glow
        self.upNextAvailable = upNextAvailable
        self.nextUp = nextUp
        self.lyrics = lyrics
        self.upNext = upNext
    }

    var state: PlaybackState? { ui.pinnedBundle.flatMap { hub.states[$0] } ?? hub.owner }

    public var body: some View {
        ZStack {
            if glow, let colors = hub.artwork?.colors, colors.count >= 2 {
                ArtGlow(colors: colors).allowsHitTesting(false)
            }
            if let s = state {
                VStack(alignment: .leading, spacing: PN.Space.md) {
                    header(s)
                    switch effectiveTab {
                    case .player: PlayerView(hub: hub, state: s, ui: ui, volume: volume, nextUp: nextUp, upNextAvailable: upNextAvailable)
                    case .lyrics: lyrics()
                    case .upNext: upNext()
                    }
                }
                .padding(.top, PN.Space.xs)
            } else {
                ModuleEmptyState(symbol: "music.note", title: "Nothing playing",
                                 message: hub.limitedMode
                                    ? "Play something in Apple Music or Spotify. Other apps and browsers need the Now Playing helper."
                                    : "Play something in any app or browser.")
            }
        }
    }

    private var effectiveTab: MediaUIState.Tab {
        if ui.tab == .upNext && !upNextAvailable { return .player }
        if ui.tab == .lyrics, let s = state, !hub.hasLyrics(s) { return .player } // video: no lyrics
        return ui.tab
    }

    /// Short on room (small island sizes): first the Mac's name goes, then the other tabs' labels.
    /// Nothing is ever cut off mid-word.
    private func header(_ s: PlaybackState) -> some View {
        ViewThatFits(in: .horizontal) {
            headerRow(s, output: true, allLabels: true)
            headerRow(s, output: false, allLabels: true)
            headerRow(s, output: false, allLabels: false)
        }
    }

    private func headerRow(_ s: PlaybackState, output: Bool, allLabels: Bool) -> some View {
        HStack(spacing: PN.Space.sm) {
            SegmentedTabs(selection: $ui.tab, showUpNext: upNextAvailable, showLyrics: hub.hasLyrics(s), allLabels: allLabels)
            if !hub.others.isEmpty {
                // Several apps playing: switcher (long-press art does the same, MUSIC.md §7).
                Menu {
                    ForEach([s] + hub.others, id: \.bundleID) { o in
                        Button("\(o.source == .other ? o.bundleID : o.source.displayName) — \(o.track.title)") { ui.pinnedBundle = o.bundleID }
                    }
                    Button("Follow what's playing") { ui.pinnedBundle = nil }
                } label: {
                    Text("\(hub.others.count + 1) playing").font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
                }
                .menuStyle(.borderlessButton).fixedSize()
            }
            Spacer()
            if effectiveTab == .lyrics {
                MiniTrack(state: s, art: hub.artwork?.small)
            } else {
                SourceChip(s.source, bundleID: s.bundleID, output: output && ui.tab == .player ? Host.current().localizedName : nil)
            }
        }
    }
}

/// Player · Lyrics · Up Next pill control (M02 header).
struct SegmentedTabs: View {
    @Binding var selection: MediaUIState.Tab
    let showUpNext: Bool
    var showLyrics = true
    /// false = only the selected tab shows its name.
    var allLabels = true

    var body: some View {
        HStack(spacing: 2) {
            item(.player, "Player", "play")
            if showLyrics { item(.lyrics, "Lyrics", "quote.opening") }
            if showUpNext { item(.upNext, "Up Next", "music.note.list") }
        }
        .padding(3)
        .background(Capsule().fill(PN.Palette.glass))
    }

    private func item(_ tab: MediaUIState.Tab, _ title: String, _ symbol: String) -> some View {
        Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = tab } } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                if allLabels || selection == tab {
                    Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
                }
            }
            .foregroundStyle(selection == tab ? PN.Palette.textPrimary : PN.Palette.textTertiary)
            .padding(.horizontal, 11).frame(height: 22)
            .background(Capsule().fill(selection == tab ? PN.Palette.glassStrong : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selection == tab ? .isSelected : [])
    }
}

struct MiniTrack: View {
    let state: PlaybackState
    let art: NSImage?
    var body: some View {
        HStack(spacing: 8) {
            ArtworkView(art, size: 28, radius: 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(state.track.title).font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                Text(state.track.artist).font(.system(size: 10, weight: .semibold)).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
            }
        }
        .frame(maxWidth: 170, alignment: .trailing)
    }
}

/// Soft glow from the art's two dominant colours (M02 background).
struct ArtGlow: View {
    let colors: [Color]
    var body: some View {
        ZStack {
            RadialGradient(colors: [colors[0].opacity(0.32), .clear], center: UnitPoint(x: 0.2, y: 0.45), startRadius: 0, endRadius: 260)
            RadialGradient(colors: [colors[1].opacity(0.26), .clear], center: UnitPoint(x: 0.75, y: 0.5), startRadius: 0, endRadius: 300)
        }
        .blur(radius: 30)
        .padding(-40)
    }
}

// MARK: Player (M02)

struct PlayerView: View {
    let hub: MediaHub
    let state: PlaybackState
    let ui: MediaUIState
    let volume: VolumeControl?
    let nextUp: QueueItem?
    let upNextAvailable: Bool
    @State private var showVolume = false

    var body: some View {
        let caps = hub.canControl(state) ? state.capabilities : []
        VStack(alignment: .leading, spacing: PN.Space.md) {
            HStack(alignment: .top, spacing: PN.Space.lg + 4) {
                ArtworkView(hub.artwork?.large, size: wide ? 117 : 128, radius: wide ? 12 : 22,
                            aspect: wide ? 16 / 9 : 1, isIcon: hub.artworkIsAppIcon)
                    .shadow(color: (hub.artwork?.colors.first ?? .black).opacity(0.45), radius: 18, y: 6)
                    .id(hub.artwork?.key ?? state.track.key)
                    // Only the app's icon: clicking asks macOS to let us read the cover (Automation).
                    .onTapGesture { if hub.canAskForArtwork(state) { hub.requestAutomation(state.bundleID) } }
                    .help(hub.canAskForArtwork(state) ? "Click to show album art: macOS asks once to let PulseNotch read \(hub.appName(state.bundleID))" : "")
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                VStack(alignment: .leading, spacing: PN.Space.sm) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(state.track.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                            Text(subtitle)
                                .font(PN.Font.body()).foregroundStyle(PN.Palette.textSecondary).lineLimit(1)
                        }
                        Spacer()
                        if caps.contains(.like) {
                            RoundIcon(state.liked == true ? "heart.fill" : "heart", label: state.liked == true ? "Unlike" : "Like",
                                      tint: state.liked == true ? PN.Palette.error : nil) { hub.send(.like(!(state.liked ?? false)), to: state.bundleID) }
                        }
                        Menu {
                            Button("Open \(hub.appName(state.bundleID))") { open(state.bundleID) }
                            if hub.canAskForArtwork(state) {
                                Button(hub.automation[state.bundleID] == .denied ? "Allow Album Art in System Settings…" : "Show Album Art…") {
                                    hub.requestAutomation(state.bundleID)
                                }
                            }
                            if !soundUntitled {
                                Button(state.source.isVideo ? "Copy title" : "Copy song name") {
                                    copy(state.track.artist.isEmpty ? state.track.title : "\(state.track.title) — \(state.track.artist)")
                                }
                            }
                            if let show = hub.onShowSources { Divider(); Button("Music sources…") { show() } }
                        } label: { RoundIconLabel("ellipsis") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    }
                    if soundUntitled || (hub.soundOnly.contains(state.bundleID) && caps.isEmpty) {
                        askRow // V05: what we can't know or control, say so and offer the way in
                    } else {
                        if state.track.duration > 0 || !hub.soundOnly.contains(state.bundleID) {
                            Scrubber(state: state, canSeek: caps.contains(.seek)) { hub.send(.seek($0), to: state.bundleID) }
                        }
                        controls(caps)
                    }
                }
            }
            footer
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: hub.artwork?.key)
    }

    /// Wide poster for video with real artwork (V01); square art, or the app's icon, otherwise.
    private var wide: Bool { state.source.isVideo && !hub.artworkIsAppIcon }

    /// Known only from its sound, no title yet ("Safari is playing").
    private var soundUntitled: Bool { state.track.id?.hasPrefix("sound:") == true }

    private var subtitle: String {
        if soundUntitled { return MusicSource.isBrowser(state.bundleID) ? "A tab is making sound" : "Playing now" }
        return [state.track.artist, state.track.album].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// V05: "Show what's playing" (asks the app once, macOS Automation) and "Open <App>".
    private var askRow: some View {
        HStack(spacing: PN.Space.sm) {
            if hub.canAskForTitle(state) {
                Button { hub.requestAutomation(state.bundleID) } label: {
                    Text(hub.automation[state.bundleID] == .denied ? "Allow in System Settings" : "Show what's playing")
                        .font(PN.Font.bodyEmphasis()).foregroundStyle(.black)
                        .padding(.horizontal, 16).frame(height: 32).background(Capsule().fill(.white))
                }
                .buttonStyle(.plain)
                .help("Asks \(hub.appName(state.bundleID)) for the title of what's playing (macOS will ask you once)")
            }
            Button { open(state.bundleID) } label: {
                Text("Open \(hub.appName(state.bundleID))").font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                    .padding(.horizontal, 16).frame(height: 32).background(Capsule().fill(PN.Palette.glassStrong))
            }
            .buttonStyle(.plain)
            Spacer()
        }
        .padding(.top, PN.Space.xs)
    }

    private func controls(_ caps: PlaybackState.Capabilities) -> some View {
        HStack {
            if caps.contains(.shuffle) {
                SmallControl("shuffle", label: "Shuffle", active: state.shuffle == true) { hub.send(.setShuffle(!(state.shuffle ?? false)), to: state.bundleID) }
            } else { Color.clear.frame(width: 26) }
            Spacer()
            if state.source.isVideo, caps.contains(.seek) {
                SmallControl("gobackward.10", label: "Back 10 seconds", size: 17) {
                    hub.send(.seek(max(0, state.elapsed(at: Date()) - 10)), to: state.bundleID)
                }
            } else if caps.contains(.skip) {
                SmallControl("backward.end", label: "Previous", size: 17) { hub.send(.previous, to: state.bundleID) }
            }
            Button { hub.send(.toggle, to: state.bundleID) } label: {
                Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(PN.Palette.glassStrong))
            }
            .buttonStyle(.plain).disabled(!caps.contains(.playPause))
            .padding(.horizontal, PN.Space.lg)
            .accessibilityLabel(state.isPlaying ? "Pause" : "Play")
            if state.source.isVideo, caps.contains(.seek) {
                SmallControl("goforward.10", label: "Forward 10 seconds", size: 17) {
                    let t = state.elapsed(at: Date()) + 10
                    hub.send(.seek(state.track.duration > 0 ? min(t, state.track.duration) : t), to: state.bundleID)
                }
            } else if caps.contains(.skip) {
                SmallControl("forward.end", label: "Next", size: 17) { hub.send(.next, to: state.bundleID) }
            }
            Spacer()
            if caps.contains(.repeatMode) {
                SmallControl(state.repeatMode == .one ? "repeat.1" : "repeat", label: "Repeat", active: (state.repeatMode ?? .off) != .off) {
                    let next: RepeatMode = switch state.repeatMode ?? .off { case .off: .all; case .all: .one; case .one: .off }
                    hub.send(.setRepeat(next), to: state.bundleID)
                }
            } else { Color.clear.frame(width: 26) }
        }
    }

    private var footer: some View {
        HStack(spacing: PN.Space.md) {
            if let n = nextUp {
                Button { if upNextAvailable { ui.tab = .upNext } } label: {
                    HStack(spacing: 8) {
                        AsyncArt(url: n.artworkURL, size: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Up next").font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary)
                            Text("\(n.track.title) · \(n.track.artist)").font(.system(size: 11, weight: .medium)).foregroundStyle(PN.Palette.textPrimary).lineLimit(1)
                        }
                    }
                    .padding(.leading, 6).padding(.trailing, 12).frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(PN.Palette.glass))
                }
                .buttonStyle(.plain).frame(maxWidth: 230, alignment: .leading)
            }
            Spacer()
            if let volume {
                SmallControl("speaker.wave.2", label: "Volume", active: showVolume) { showVolume.toggle() }
                    .popover(isPresented: $showVolume, arrowEdge: .bottom) { VolumePopover(volume: volume) }
            }
            RoutePicker().frame(width: 22, height: 22).help("AirPlay output")
            if hub.hasLyrics(state) {
                SmallControl("quote.bubble", label: "Lyrics", active: ui.tab == .lyrics) { ui.tab = .lyrics }
            }
            if upNextAvailable {
                SmallControl("music.note.list", label: "Up Next", active: ui.tab == .upNext) { ui.tab = .upNext }
            }
        }
    }

    private func open(_ bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

/// Scrubber: drag previews a floating timestamp, seek on release (MUSIC.md §7).
struct Scrubber: View {
    let state: PlaybackState
    let canSeek: Bool
    let seek: (TimeInterval) -> Void
    @State private var dragging: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { tl in
            let duration = max(state.track.duration, 1)
            let elapsed = dragging.map { $0 * duration } ?? state.elapsed(at: tl.date)
            let fraction = min(1, max(0, elapsed / duration))
            VStack(spacing: 4) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(PN.Palette.glassStrong).frame(height: 4)
                        Capsule().fill(PN.Palette.textPrimary).frame(width: geo.size.width * fraction, height: 4)
                        if canSeek {
                            Circle().fill(PN.Palette.textPrimary).frame(width: dragging == nil ? 10 : 14)
                                .offset(x: geo.size.width * fraction - (dragging == nil ? 5 : 7))
                        }
                        if dragging != nil {
                            Text(TimeText.string(elapsed)).font(PN.Font.numeral(11)).foregroundStyle(PN.Palette.textPrimary)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(PN.Palette.graphite))
                                .offset(x: min(max(0, geo.size.width * fraction - 18), geo.size.width - 40), y: -18)
                        }
                    }
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in if canSeek { dragging = min(1, max(0, v.location.x / geo.size.width)) } }
                        .onEnded { _ in
                            if let d = dragging { seek(d * duration) }
                            dragging = nil
                        })
                }
                .frame(height: 14)
                HStack {
                    Text(TimeText.string(elapsed))
                    Spacer()
                    if state.track.duration > 0 { Text("−" + TimeText.string(duration - elapsed)) }
                }
                .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(PN.Palette.textTertiary)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Playback position")
        .accessibilityValue(TimeText.string(state.elapsed(at: Date())))
    }
}

struct SmallControl: View {
    let symbol: String
    let label: String
    var active = false
    var size: CGFloat = 13
    let action: () -> Void

    init(_ symbol: String, label: String, active: Bool = false, size: CGFloat = 13, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.active = active
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .medium))
                .foregroundStyle(active ? PN.Palette.allow : PN.Palette.textSecondary)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(label).accessibilityLabel(label)
    }
}

struct RoundIcon: View {
    let symbol: String
    let label: String
    let tint: Color?
    let action: () -> Void
    init(_ symbol: String, label: String, tint: Color? = nil, action: @escaping () -> Void) {
        self.symbol = symbol
        self.label = label
        self.tint = tint
        self.action = action
    }
    var body: some View {
        Button(action: action) { RoundIconLabel(symbol, tint: tint) }.buttonStyle(.plain).accessibilityLabel(label)
    }
}

struct RoundIconLabel: View {
    let symbol: String
    let tint: Color?
    init(_ symbol: String, tint: Color? = nil) {
        self.symbol = symbol
        self.tint = tint
    }
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint ?? PN.Palette.textPrimary)
            .frame(width: 32, height: 32)
            .background(Circle().fill(PN.Palette.glass))
    }
}

struct AsyncArt: View {
    let url: URL?
    let size: CGFloat
    var body: some View {
        AsyncImage(url: url) { phase in
            if let img = phase.image {
                img.resizable().aspectRatio(contentMode: .fill).frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ArtworkView(nil, size: size, radius: size * 0.22)
            }
        }
    }
}

struct VolumePopover: View {
    let volume: VolumeControl
    @State private var value: Double = 0
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: $value, in: 0...1) { _ in }.frame(width: 140)
                .onChange(of: value) { _, v in volume.set(v) }
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
        .padding(12)
        .onAppear { value = volume.get() }
    }
}

/// The system AirPlay / output picker (public AVKit).
struct RoutePicker: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.isRoutePickerButtonBordered = false
        v.setRoutePickerButtonColor(NSColor.white.withAlphaComponent(0.6), for: .normal)
        v.setRoutePickerButtonColor(NSColor(PN.Palette.allow), for: .active)
        return v
    }
    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
