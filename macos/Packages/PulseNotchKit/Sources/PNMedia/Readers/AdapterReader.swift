import Foundation

/// System Now Playing (title, artist, cover, position) from any app, through our own helper in
/// `App/Helpers/NowPlaying` (MUSIC.md §3.1).
///
/// Since macOS 15.4 apps can't read MediaRemote directly; the helper runs inside `/usr/bin/perl`,
/// which can. It streams JSON lines: `{"type":"data","diff":Bool,"payload":{…}}`. Without it (or if
/// a macOS update breaks it) the module runs in Limited mode: Music + Spotify only.
@MainActor
public final class AdapterReader {
    public struct Location: Sendable {
        public var script: URL
        public var library: URL
    }

    public var onState: ((PlaybackState?) -> Void)?
    /// Called once when the helper keeps failing and we stop restarting it.
    public var onUnavailable: (() -> Void)?
    private var process: Process?
    private var startedAt = Date.distantPast
    private var quickFailures = 0
    private var gaveUp = false
    private var buffer = Data()
    private var merged: [String: Any] = [:]
    public let location: Location?

    public init(location: Location? = AdapterReader.bundledLocation()) {
        self.location = location
    }

    public nonisolated static func bundledLocation(bundle: Bundle = .main) -> Location? {
        guard let dir = bundle.resourceURL?.appendingPathComponent("NowPlaying") else { return nil }
        let script = dir.appendingPathComponent("now-playing.pl")
        let library = dir.appendingPathComponent("libPNNowPlaying.dylib")
        let fm = FileManager.default
        guard fm.fileExists(atPath: script.path), fm.fileExists(atPath: library.path) else { return nil }
        return Location(script: script, library: library)
    }

    public var isAvailable: Bool { location != nil && !gaveUp }

    /// Runs the adapter's self-test (exit 0 = MediaRemote reachable on this macOS).
    public nonisolated static func selfTest(_ loc: Location) async -> Bool {
        await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [loc.script.path, loc.library.path, "test"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { cont.resume(returning: false) }
        }
    }

    public func start() {
        guard let loc = location, process == nil, !gaveUp else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [loc.script.path, loc.library.path, "stream"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            if chunk.isEmpty { h.readabilityHandler = nil; return } // end of file, or it spins
            Task { @MainActor in self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.process != nil else { return } // stopped on purpose
                self.process = nil
                self.buffer = Data(); self.merged = [:]
                // Restart after a crash; five quick failures in a row mean it can't work here.
                self.quickFailures = Date().timeIntervalSince(self.startedAt) < 10 ? self.quickFailures + 1 : 0
                if self.quickFailures >= 5 { self.gaveUp = true; self.onUnavailable?(); return }
                try? await Task.sleep(for: .seconds(2))
                self.start()
            }
        }
        startedAt = Date()
        do { try p.run(); process = p } catch { process = nil }
    }

    public func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
    }

    func consume(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        buffer.append(chunk)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            if let state = ingest(line: Data(line)) { onState?(state.value) }
        }
    }

    /// One stream line → the new merged state (nil inside = nothing playing).
    /// Returns nil when the line isn't a data line.
    func ingest(line: Data, now: Date = Date()) -> Box<PlaybackState?>? {
        guard let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              obj["type"] as? String == "data" else { return nil }
        let payload = obj["payload"] as? [String: Any] ?? [:]
        if obj["diff"] as? Bool == true {
            for (k, v) in payload { if v is NSNull { merged[k] = nil } else { merged[k] = v } }
        } else {
            merged = payload
        }
        return Box(Self.state(from: merged, now: now))
    }

    nonisolated static func state(from p: [String: Any], now: Date) -> PlaybackState? {
        guard let title = p["title"] as? String, !title.isEmpty,
              let client = p["bundleIdentifier"] as? String else { return nil }
        func num(_ k: String) -> Double? { PlayerNotifications.number(p[k]) }
        let parent = p["parentApplicationBundleIdentifier"] as? String
        // The app the user sees: Safari, not its com.apple.WebKit.GPU process.
        let bundle = parent.flatMap { $0.isEmpty ? nil : $0 } ?? client
        // Timestamps: epoch seconds or microseconds depending on adapter version.
        var stamp = now
        if let t = num("timestamp") { stamp = Date(timeIntervalSince1970: t > 1e12 ? t / 1e6 : t) }
        if let t = num("timestampEpochMicros") { stamp = Date(timeIntervalSince1970: t / 1e6) }
        let elapsed = num("elapsedTime") ?? (num("elapsedTimeMicros").map { $0 / 1e6 } ?? 0)
        let duration = num("duration") ?? (num("durationMicros").map { $0 / 1e6 } ?? 0)
        let playing = (p["playing"] as? Bool) ?? ((num("playbackRate") ?? 0) > 0)
        let art = (p["artworkData"] as? String).flatMap { Data(base64Encoded: $0) }
        let repeatMode: RepeatMode? = num("repeatMode").map { $0 == 1 ? .one : ($0 >= 2 ? .all : .off) }
        return PlaybackState(bundleID: bundle, source: MusicSource.detect(bundleID: client, parentBundleID: parent),
                             track: Track(title: title, artist: p["artist"] as? String ?? "", album: p["album"] as? String ?? "",
                                          duration: duration, id: p["uniqueIdentifier"] as? String),
                             isPlaying: playing, elapsed: elapsed, timestamp: stamp,
                             rate: num("playbackRate") ?? (playing ? 1 : 0),
                             shuffle: num("shuffleMode").map { $0 > 0 }, repeatMode: repeatMode,
                             artwork: art, capabilities: [.playPause, .skip, .seek])
    }

    /// Commands: `send <id>` (0 play, 1 pause, 2 toggle, 4 next, 5 previous) and `seek <µs>`.
    public func send(_ command: MediaCommand) {
        guard let loc = location else { return }
        let args: [String]
        switch command {
        case .play: args = ["send", "0"]
        case .pause: args = ["send", "1"]
        case .toggle: args = ["send", "2"]
        case .next: args = ["send", "4"]
        case .previous: args = ["send", "5"]
        case .seek(let t): args = ["seek", String(Int(max(0, t) * 1_000_000))]
        default: return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [loc.script.path, loc.library.path] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

/// Distinguishes "no line" from "line says nothing is playing".
public struct Box<T> {
    public var value: T
    public init(_ v: T) { value = v }
}
