import Foundation

/// Runs AppleScript source and returns the result as text. `NSAppleScript` is not thread-safe, so
/// runners are main-actor bound.
public protocol AppleScriptRunner: Sendable {
    @MainActor func run(_ source: String) throws -> String
}

public struct AppleScriptError: Error, Equatable, Sendable {
    public var number: Int
    public var message: String
    public init(number: Int, message: String) {
        self.number = number
        self.message = message
    }
    /// errAEEventNotPermitted: the user denied (or hasn't granted) Automation for Music.
    public var isNotPermitted: Bool { number == -1743 }
}

/// Real runner. Compiled scripts are cached by source. Never used in tests.
@MainActor
public final class NSAppleScriptRunner: AppleScriptRunner {
    private var compiled: [String: NSAppleScript] = [:]

    public init() {}

    public func run(_ source: String) throws -> String {
        let script: NSAppleScript
        if let s = compiled[source] {
            script = s
        } else {
            guard let s = NSAppleScript(source: source) else { throw AppleScriptError(number: -2700, message: "Couldn't create script") }
            var compileError: NSDictionary?
            guard s.compileAndReturnError(&compileError) else { throw Self.error(compileError) }
            compiled[source] = s
            script = s
        }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error { throw Self.error(error) }
        return result.stringValue ?? ""
    }

    private static func error(_ dict: NSDictionary?) -> AppleScriptError {
        AppleScriptError(number: (dict?[NSAppleScript.errorNumber] as? Int) ?? -1,
                         message: (dict?[NSAppleScript.errorMessage] as? String) ?? "AppleScript error")
    }
}

/// Apple Music has no public Up Next API, so we show the rest of the current playlist under
/// "From playlist · <name>" (MUSIC.md §4.1, screen M05). With shuffle on, the playlist order is
/// not the play order; the UI note covers that Play Next / shuffle aren't reflected.
public struct AppleMusicPlaylistQueue: QueueProvider {
    static let recordSeparator: Character = "\u{1E}"
    static let unitSeparator: Character = "\u{1F}"
    static let header = "PN1"

    /// Returns `PN1␟<playlist name>␟<current index>␟<track count>` then, for each of the next
    /// ≤ 20 tracks, `␞<name>␟<artist>␟<album>␟<duration s>␟<persistent ID>`.
    /// Empty when Music isn't running, is stopped, or has no current playlist (radio, Up Next only).
    /// Checks `is running` first so the query never launches Music.
    public static let script = """
    if application "Music" is not running then return ""
    set RS to ASCII character 30
    set US to ASCII character 31
    tell application "Music"
        if player state is stopped then return ""
        try
            set pl to current playlist
            set idx to index of current track
            set plName to name of pl
            set total to count of tracks of pl
        on error
            return ""
        end try
        set out to "\(header)" & US & plName & US & (idx as text) & US & (total as text)
        set lastIdx to idx + \(QueueLimits.maxItems)
        if lastIdx > total then set lastIdx to total
        if idx < total then
            repeat with i from (idx + 1) to lastIdx
                try
                    set t to track i of pl
                    set out to out & RS & (name of t) & US & (artist of t) & US & (album of t) & US & ((duration of t) as text) & US & (persistent ID of t)
                end try
            end repeat
        end if
        return out
    end tell
    """

    let runner: any AppleScriptRunner

    public init(runner: any AppleScriptRunner) { self.runner = runner }

    public func queue(for state: PlaybackState) async -> QueueState {
        guard state.source == .appleMusic else { return .unavailable }
        do {
            let output = try await runner.run(Self.script)
            return Self.parse(output)
        } catch let error as AppleScriptError where error.isNotPermitted {
            return .failed("Allow PulseNotch to control Music in System Settings → Privacy & Security → Automation.")
        } catch {
            return .failed("Couldn't read the playlist from Music.")
        }
    }

    /// Parses the script output. Unknown or empty output → `.unavailable`.
    static func parse(_ output: String) -> QueueState {
        let records = output.split(separator: recordSeparator, omittingEmptySubsequences: false)
        guard let first = records.first else { return .unavailable }
        let head = first.split(separator: unitSeparator, omittingEmptySubsequences: false)
        guard head.count >= 2, head[0] == header else { return .unavailable }
        let name = String(head[1])
        var items: [QueueItem] = []
        for (n, record) in records.dropFirst().enumerated() {
            let f = record.split(separator: unitSeparator, omittingEmptySubsequences: false).map(String.init)
            guard f.count >= 5 else { continue }
            let pid = f[4].trimmingCharacters(in: .whitespacesAndNewlines)
            let track = Track(title: f[0], artist: f[1], album: f[2], duration: seconds(f[3]), id: pid.isEmpty ? nil : pid)
            items.append(QueueItem(id: "am:\(n):\(pid)", track: track))
            if items.count == QueueLimits.maxItems { break }
        }
        return .fromPlaylist(name: name, items: items)
    }

    /// AppleScript formats reals with the user's decimal separator ("245,5" in many locales).
    static func seconds(_ s: String) -> TimeInterval {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}
