import SwiftUI
import PNDesign

/// Figma M07 "Music sources": what each source can do and its connect action (MUSIC.md §2, §9).
public struct MusicSourcesView: View {
    let hub: MediaHub
    let spotifyKeyConnected: Bool
    @Binding var ytmCompanion: Bool
    let onAddSpotifyKey: () -> Void
    let onRemoveSpotifyKey: () -> Void
    let onClose: () -> Void

    public init(hub: MediaHub, spotifyKeyConnected: Bool, ytmCompanion: Binding<Bool>,
                onAddSpotifyKey: @escaping () -> Void, onRemoveSpotifyKey: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.hub = hub
        self.spotifyKeyConnected = spotifyKeyConnected
        self._ytmCompanion = ytmCompanion
        self.onAddSpotifyKey = onAddSpotifyKey
        self.onRemoveSpotifyKey = onRemoveSpotifyKey
        self.onClose = onClose
    }

    enum Cap { case yes, partial, no }

    public var body: some View {
        VStack(alignment: .leading, spacing: PN.Space.sm) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Music sources").font(.system(size: 17, weight: .semibold)).foregroundStyle(PN.Palette.textPrimary)
                    Text("PulseNotch follows whatever is playing. Connect an app to unlock more.")
                        .font(PN.Font.caption()).foregroundStyle(PN.Palette.textSecondary)
                }
                Spacer()
                IconButton("xmark", label: "Close", size: 26, action: onClose)
            }
            ScrollView {
                VStack(spacing: PN.Space.sm) {
                    row(.appleMusic, bundle: "com.apple.Music", status: appleStatus,
                        caps: [("Now playing", .yes), ("Controls", appleControls), ("Up Next", .partial), ("Lyrics", .yes)]) {
                        automationButton("com.apple.Music")
                    }
                    row(.spotify, bundle: "com.spotify.client", status: spotifyStatus,
                        caps: [("Now playing", .yes), ("Controls", spotifyControls), ("Up Next", spotifyKeyConnected ? .yes : .partial),
                               ("Lyrics", spotifyKeyConnected ? .no : .yes)]) {
                        if spotifyKeyConnected {
                            ActionLabel("Remove key", plain: true, action: onRemoveSpotifyKey)
                        } else {
                            ActionLabel("Add key", action: onAddSpotifyKey)
                        }
                    }
                    row(.youTubeMusic, bundle: nil,
                        status: ytmCompanion ? "Desktop app connection on · adds the queue" : "In the browser · desktop app adds the queue",
                        caps: [("Now playing", hub.limitedMode ? .no : .yes), ("Controls", hub.limitedMode ? .no : .yes),
                               ("Up Next", ytmCompanion ? .yes : .no), ("Lyrics", .yes)]) {
                        ActionLabel(ytmCompanion ? "Disconnect" : "Connect app", plain: ytmCompanion) { ytmCompanion.toggle() }
                    }
                    row(.other, bundle: nil,
                        status: hub.limitedMode ? "Needs the Now Playing helper (Limited mode)" : "Anything that reports to macOS Now Playing",
                        caps: [("Now playing", hub.limitedMode ? .no : .yes), ("Controls", hub.limitedMode ? .no : .yes),
                               ("Up Next", .no), ("Lyrics", .yes)], showsOthers: true) {
                        Text(hub.limitedMode ? "Limited" : "Automatic").font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textSecondary)
                    }
                }
            }
            .scrollIndicators(.never)
        }
    }

    // MARK: Status lines

    private var appleStatus: String {
        switch hub.automation["com.apple.Music"] {
        case .granted: "Connected · Automation allowed"
        case .denied: "Automation denied · allow it in System Settings → Privacy → Automation"
        case .appNotRunning: "Open Music to connect"
        default: "Following · allow Automation for controls and artwork"
        }
    }
    private var appleControls: Cap { hub.automation["com.apple.Music"] == .granted || !hub.limitedMode ? .yes : .partial }

    private var spotifyStatus: String {
        let auto = hub.automation["com.spotify.client"]
        let base = auto == .granted ? "Connected" : (auto == .denied ? "Automation denied" : (auto == .appNotRunning ? "Open Spotify to connect" : "Following"))
        return spotifyKeyConnected ? "\(base) · queue from your Spotify key" : "\(base) · Up Next needs your Spotify developer key"
    }
    private var spotifyControls: Cap { hub.automation["com.spotify.client"] == .granted || !hub.limitedMode ? .yes : .partial }

    @ViewBuilder private func automationButton(_ bundle: String) -> some View {
        switch hub.automation[bundle] {
        case .granted: ActionLabel("Manage", plain: true) { openAutomationSettings() }
        case .denied: ActionLabel("Open Settings") { openAutomationSettings() }
        case .appNotRunning: ActionLabel("Open Music", plain: true) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
        }
        default: ActionLabel("Connect") { hub.requestAutomation(bundle) }
        }
    }

    private func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
    }

    // MARK: Row

    private func row<Action: View>(_ source: MusicSource, bundle: String?, status: String, caps: [(String, Cap)],
                                   showsOthers: Bool = false, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: PN.Space.md) {
            SourceTile(source, bundleID: bundle, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(source == .other ? "Anything else" : source.displayName).font(PN.Font.bodyEmphasis()).foregroundStyle(PN.Palette.textPrimary)
                Text(status).font(PN.Font.caption()).foregroundStyle(PN.Palette.textTertiary).lineLimit(1)
                if showsOthers {
                    HStack(spacing: 6) {
                        ForEach([MusicSource.tidal, .deezer, .pandora, .youTube, .vlc], id: \.self) { s in
                            SourceMark(s).frame(width: 13, height: 13)
                        }
                    }
                }
                HStack(spacing: 6) { ForEach(caps, id: \.0) { CapChip(title: $0.0, cap: $0.1) } }
            }
            Spacer(minLength: PN.Space.sm)
            action()
        }
        .padding(PN.Space.md)
        .background(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).fill(PN.Palette.elevated))
        .overlay(RoundedRectangle(cornerRadius: PN.Radius.row, style: .continuous).strokeBorder(PN.Palette.hairline, lineWidth: 0.5))
    }
}

struct CapChip: View {
    let title: String
    let cap: MusicSourcesView.Cap
    var body: some View {
        let (mark, tint): (String, Color) = switch cap {
        case .yes: ("✓", PN.Palette.done)
        case .partial: ("◐", PN.Palette.needsInput)
        case .no: ("–", PN.Palette.textTertiary)
        }
        Text("\(mark) \(title)").font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7).frame(height: 18)
            .background(Capsule().fill(tint.opacity(cap == .no ? 0.08 : 0.14)))
    }
}

struct ActionLabel: View {
    let title: String
    let plain: Bool
    let action: () -> Void
    init(_ title: String, plain: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.plain = plain
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            Text(title).font(PN.Font.bodyEmphasis()).foregroundStyle(plain ? PN.Palette.textSecondary : PN.Palette.textPrimary)
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(plain ? Color.clear : PN.Palette.glassStrong))
        }
        .buttonStyle(.plain)
    }
}
