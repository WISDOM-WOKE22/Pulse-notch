import AppKit
import CoreServices

/// Apple Events to Music.app and Spotify: full state, artwork and controls (MUSIC.md §2, §3.1).
///
/// - Every script first checks `application "X" is running`, so we never launch a player.
/// - Scripts run on one serial background thread (NSAppleScript isn't thread-safe, and the first
///   call may block on the Automation prompt, which must never freeze the island).
/// - Without Automation permission we don't call at all (see `permission(for:)`): the
///   notifications still give title, artist and state.
public final class AppleScriptBridge: @unchecked Sendable {
    public static let shared = AppleScriptBridge()
    private let queue = DispatchQueue(label: "app.pulsenotch.applescript", qos: .userInitiated)

    public enum Permission: Sendable, Equatable { case granted, notAsked, denied, appNotRunning, unknown }

    public init() {}

    /// Checks Automation consent without prompting (`AEDeterminePermissionToAutomateTarget`).
    public static func permission(for bundleID: String, ask: Bool = false) -> Permission {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first != nil else { return .appNotRunning }
        var target = AEAddressDesc()
        let bytes = Array(bundleID.utf8)
        guard AECreateDesc(typeApplicationBundleID, bytes, bytes.count, &target) == noErr else { return .unknown }
        defer { AEDisposeDesc(&target) }
        let status = AEDeterminePermissionToAutomateTarget(&target, typeWildCard, typeWildCard, ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(procNotFound): return .appNotRunning
        default: return .unknown
        }
    }

    // MARK: Running scripts

    /// Runs `source` and returns the result's string value (or raw data for artwork).
    func run(_ source: String) async -> NSAppleEventDescriptor? {
        await withCheckedContinuation { cont in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                cont.resume(returning: error == nil ? result : nil)
            }
        }
    }

    static let sep = "\u{1F}"

    // MARK: State

    /// Full state for Music or Spotify, or nil when not running / not permitted.
    public func state(bundleID: String, now: Date = Date()) async -> PlaybackState? {
        guard let script = Self.stateScript(bundleID) else { return nil }
        guard let text = await run(script)?.stringValue, !text.isEmpty else { return nil }
        return Self.parseState(text, bundleID: bundleID, now: now)
    }

    static func stateScript(_ bundleID: String) -> String? {
        switch bundleID {
        case "com.spotify.client":
            return """
            if application id "com.spotify.client" is running then
              tell application id "com.spotify.client"
                if player state is stopped then return "stopped"
                set s to (ASCII character 31)
                set t to current track
                return (player state as string) & s & (name of t) & s & (artist of t) & s & (album of t) & s & ((duration of t) as string) & s & ((player position) as string) & s & (id of t) & s & (artwork url of t) & s & (shuffling as string) & s & (repeating as string) & s & ""
              end tell
            end if
            return ""
            """
        case "com.apple.Music":
            return """
            if application id "com.apple.Music" is running then
              tell application id "com.apple.Music"
                if player state is stopped then return "stopped"
                set s to (ASCII character 31)
                set t to current track
                set fav to ""
                try
                  set fav to (favorited of t) as string
                end try
                return (player state as string) & s & (name of t) & s & (artist of t) & s & (album of t) & s & ((duration of t) as string) & s & ((player position) as string) & s & (persistent ID of t) & s & "" & s & (shuffle enabled as string) & s & (song repeat as string) & s & fav
              end tell
            end if
            return ""
            """
        default: return nil
        }
    }

    /// Parses the 11-field reply. Spotify durations are ms, Music's are seconds. Locale-safe
    /// number parsing: AppleScript may print "12,5" on some locales.
    static func parseState(_ text: String, bundleID: String, now: Date) -> PlaybackState? {
        if text == "stopped" { return nil }
        let f = text.components(separatedBy: sep)
        guard f.count >= 11 else { return nil }
        func num(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
        let spotify = bundleID == "com.spotify.client"
        let duration = (num(f[4]) ?? 0) / (spotify ? 1000 : 1)
        let track = Track(title: f[1], artist: f[2], album: f[3], duration: duration, id: f[6].isEmpty ? nil : f[6])
        let repeatMode: RepeatMode? = spotify
            ? (f[9] == "true" ? .all : .off)
            : ["off": .off, "one": .one, "all": .all][f[9]]
        var s = PlaybackState(bundleID: bundleID, track: track, isPlaying: f[0] == "playing",
                              elapsed: num(f[5]) ?? 0, timestamp: now,
                              shuffle: f[8] == "true", repeatMode: repeatMode,
                              liked: f[10].isEmpty ? nil : f[10] == "true",
                              capabilities: spotify ? [.playPause, .skip, .seek, .shuffle, .repeatMode] : .all)
        if spotify, let url = URL(string: f[7]), url.scheme == "https" { s.artworkURL = url }
        return s
    }

    /// Music.app artwork bytes for the current track.
    public func musicArtwork() async -> Data? {
        let script = """
        if application id "com.apple.Music" is running then
          tell application id "com.apple.Music"
            try
              return data of artwork 1 of current track
            end try
          end tell
        end if
        return ""
        """
        guard let d = await run(script), d.descriptorType != typeUnicodeText else { return nil }
        let data = d.data
        return data.isEmpty ? nil : data
    }

    // MARK: Controls

    public func send(_ command: MediaCommand, to bundleID: String) async {
        guard let body = Self.commandBody(command, bundleID: bundleID) else { return }
        _ = await run("""
        if application id "\(bundleID)" is running then
          tell application id "\(bundleID)" to \(body)
        end if
        """)
    }

    static func commandBody(_ c: MediaCommand, bundleID: String) -> String? {
        let spotify = bundleID == "com.spotify.client"
        guard spotify || bundleID == "com.apple.Music" else { return nil }
        switch c {
        case .play: return "play"
        case .pause: return "pause"
        case .toggle: return "playpause"
        case .next: return "next track"
        case .previous: return spotify ? "previous track" : "back track"
        case .seek(let t): return "set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), max(0, t)))"
        case .setShuffle(let on): return spotify ? "set shuffling to \(on)" : "set shuffle enabled to \(on)"
        case .setRepeat(let m):
            if spotify { return "set repeating to \(m != .off)" }
            return "set song repeat to \(m.rawValue)"
        case .like(let on): return spotify ? nil : "set favorited of current track to \(on)"
        }
    }
}
