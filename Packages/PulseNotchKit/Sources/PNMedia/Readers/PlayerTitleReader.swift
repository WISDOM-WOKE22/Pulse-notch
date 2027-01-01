import AppKit

/// What's playing in apps that only tell us "I'm making sound" (Figma Music › Any Media, V05):
/// the playing browser tab's title, or the TV app / VLC / QuickTime's current item, over Apple
/// Events. Runs only for apps the user allowed (macOS Automation); the first ask comes from the
/// "Show what's playing" button, never on its own. Scripts never launch an app.
public enum PlayerTitleReader {
    /// Apps we can ask: browsers (tab title + URL) and scriptable video players.
    public static func canRead(_ bundleID: String) -> Bool {
        tabScript(bundleID) != nil || playerScript(bundleID) != nil
    }

    /// Scriptable players can also play/pause and seek.
    public static func canControl(_ bundleID: String) -> Bool { playerScript(bundleID) != nil }

    public static func read(_ bundleID: String, appName: String, now: Date = Date()) async -> PlaybackState? {
        if let script = tabScript(bundleID) {
            guard let text = await AppleScriptBridge.shared.run(script)?.stringValue else { return nil }
            return parseTabs(text, bundleID: bundleID, now: now)
        }
        if let script = playerScript(bundleID) {
            guard let text = await AppleScriptBridge.shared.run(script)?.stringValue else { return nil }
            return parsePlayer(text, bundleID: bundleID, now: now)
        }
        return nil
    }

    // MARK: Browsers

    static let chromium: Set<String> = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac",
                                        "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "company.thebrowser.Browser", "company.thebrowser.dia"]

    /// Lists every tab as `url␟title␞`, the front window's current tab first.
    static func tabScript(_ bundleID: String) -> String? {
        let title: String, current: String
        if bundleID == "com.apple.Safari" { title = "name"; current = "current tab" }
        else if chromium.contains(bundleID) { title = "title"; current = "active tab" }
        else { return nil }
        return """
        if application id "\(bundleID)" is running then
          tell application id "\(bundleID)"
            set s to (ASCII character 31)
            set r to (ASCII character 30)
            set out to ""
            try
              set t to \(current) of front window
              set out to out & (URL of t) & s & (\(title) of t) & r
            end try
            repeat with w in windows
              repeat with t in tabs of w
                try
                  set out to out & (URL of t) & s & (\(title) of t) & r
                end try
              end repeat
            end repeat
            return out
          end tell
        end if
        return ""
        """
    }

    /// The first tab on a known music/video site (front tab preferred). Unknown sites are skipped:
    /// the sound may come from any tab, so a random title would be a guess.
    static func parseTabs(_ text: String, bundleID: String, now: Date) -> PlaybackState? {
        for row in text.split(separator: "\u{1E}") {
            let parts = row.split(separator: "\u{1F}", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, let url = URL(string: parts[0]), let host = url.host else { continue }
            var source = MusicSource.detect(bundleID: nil, site: host)
            if source == .other, host.contains("amazon."), url.path.contains("/gp/video") { source = .primeVideo }
            guard source != .other else { continue }
            let title = cleanTitle(parts[1], source: source)
            guard !title.isEmpty else { continue }
            return PlaybackState(bundleID: bundleID, source: source,
                                 track: Track(title: title, album: source.displayName, id: "tab:\(url.absoluteString)"),
                                 isPlaying: true, timestamp: now, capabilities: [])
        }
        return nil
    }

    /// "(3) Lo-fi beats - YouTube" → "Lo-fi beats"; "Watch Night Drive | Prime Video" → "Night Drive".
    static func cleanTitle(_ raw: String, source: MusicSource) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: #"^\(\d+\)\s*"#, options: .regularExpression) { t.removeSubrange(r) }
        let names = [source.displayName, source == .primeVideo ? "Amazon" : nil, source == .appleTV ? "Apple TV" : nil].compactMap { $0 }
        for name in names {
            let pattern = #"\s*[-|–—:·]\s*[^-|–—]*"# + NSRegularExpression.escapedPattern(for: name) + #"[^-|–—]*$"#
            if let r = t.range(of: pattern, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
            if t.lowercased().hasPrefix(name.lowercased() + ": ") { t = String(t.dropFirst(name.count + 2)) }
        }
        if t.hasPrefix("Watch ") { t = String(t.dropFirst(6)) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        // A tab titled only with the site ("Netflix", "Home - YouTube") says nothing.
        if names.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) || ["home", "browse"].contains(t.lowercased()) { return "" }
        return t
    }

    // MARK: Video players

    static func playerScript(_ bundleID: String) -> String? {
        let head = """
        if application id "\(bundleID)" is running then
          tell application id "\(bundleID)"
            set s to (ASCII character 31)
        """
        let tail = """
          end tell
        end if
        return ""
        """
        switch bundleID {
        case "com.apple.TV":
            return head + """
                if player state is stopped then return ""
                set t to current track
                set sh to ""
                try
                  set sh to show of t
                end try
                return (player state as string) & s & (name of t) & s & sh & s & ((duration of t) as string) & s & ((player position) as string)
            """ + tail
        case "org.videolan.vlc":
            return head + """
                if not (exists current item) then return ""
                set st to "paused"
                if playing then set st to "playing"
                return st & s & (name of current item) & s & "" & s & ((duration of current item) as string) & s & ((current time) as string)
            """ + tail
        case "com.apple.QuickTimePlayerX":
            return head + """
                if (count documents) = 0 then return ""
                set d to front document
                set st to "paused"
                if playing of d then set st to "playing"
                return st & s & (name of d) & s & "" & s & ((duration of d) as string) & s & ((current time of d) as string)
            """ + tail
        default:
            return nil
        }
    }

    static func parsePlayer(_ text: String, bundleID: String, now: Date) -> PlaybackState? {
        let f = text.components(separatedBy: AppleScriptBridge.sep)
        guard f.count >= 5, !f[1].isEmpty else { return nil }
        let num = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        let playing = f[0].lowercased().hasPrefix("play")
        return PlaybackState(bundleID: bundleID, track: Track(title: f[1], album: f[2], duration: num(f[3])),
                             isPlaying: playing, elapsed: num(f[4]), timestamp: now, capabilities: [.playPause, .seek])
    }

    // MARK: Controls (scriptable players)

    static func commandScript(_ command: MediaCommand, bundleID: String, elapsed: TimeInterval) -> String? {
        let body: String
        switch (bundleID, command) {
        case ("com.apple.TV", .toggle), ("com.apple.TV", .play), ("com.apple.TV", .pause):
            body = command == .pause ? "pause" : command == .play ? "play" : "playpause"
        case ("com.apple.TV", .seek(let t)): body = "set player position to \(Int(t))"
        case ("org.videolan.vlc", .toggle), ("org.videolan.vlc", .play), ("org.videolan.vlc", .pause): body = "play"
        case ("org.videolan.vlc", .seek(let t)): body = "set current time to \(Int(t))"
        case ("com.apple.QuickTimePlayerX", .toggle), ("com.apple.QuickTimePlayerX", .play), ("com.apple.QuickTimePlayerX", .pause):
            body = "if playing of front document then\npause front document\nelse\nplay front document\nend if"
        case ("com.apple.QuickTimePlayerX", .seek(let t)): body = "set current time of front document to \(Int(t))"
        default: return nil
        }
        return """
        if application id "\(bundleID)" is running then
          tell application id "\(bundleID)"
            \(body)
          end tell
        end if
        """
    }

    public static func send(_ command: MediaCommand, to bundleID: String, elapsed: TimeInterval) async {
        guard let script = commandScript(command, bundleID: bundleID, elapsed: elapsed) else { return }
        _ = await AppleScriptBridge.shared.run(script)
    }
}
