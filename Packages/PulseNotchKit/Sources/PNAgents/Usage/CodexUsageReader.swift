import Foundation

/// Token counts from a Codex `token_count` event (AGENTS.md §12). Not part of `UsageSample`.
public struct CodexTokenUsage: Hashable, Sendable {
    public var inputTokens: Int?
    public var cachedInputTokens: Int?
    public var outputTokens: Int?
    public var reasoningOutputTokens: Int?
    public var totalTokens: Int?
    /// Tokens of the last request (what currently sits in the context window).
    public var lastTotalTokens: Int?
    public var contextWindow: Int?
}

/// One reading from the newest rollout file.
public struct CodexUsageReading: Hashable, Sendable {
    /// Codex session id (the uuid at the end of `rollout-<time>-<uuid>.jsonl`), matching the hooks' `session_id`.
    public var sessionID: String?
    public var sample: UsageSample
    public var tokens: CodexTokenUsage?
    /// The line's own `timestamp`, if any.
    public var at: Date?
    public var file: URL
}

/// Reads Codex rate limits from `~/.codex/sessions/**/rollout-*.jsonl` (AGENTS.md §12).
/// The format is undocumented: the parser accepts snake_case and camelCase, `rate_limits` at the
/// payload or line level, and `resets_in_seconds` or `resets_at`. Label results "estimate" in the UI.
/// Only the tail of the newest file is read.
public struct CodexUsageReader: Sendable {
    public var root: URL
    /// How much of the file's end is read first; doubled up to `maxTail` if no rate-limit line is found.
    public var tailBytes: Int
    public var maxTail: Int

    public init(root: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions"),
                tailBytes: Int = 128 * 1024, maxTail: Int = 2 * 1024 * 1024) {
        self.root = root; self.tailBytes = tailBytes; self.maxTail = maxTail
    }

    /// Latest reading from the newest rollout file, or nil (no Codex, no files, no limits yet).
    public func read(now: Date = Date()) -> CodexUsageReading? {
        guard let file = newestRollout() else { return nil }
        return Self.read(file: file, tailBytes: tailBytes, maxTail: maxTail, now: now)
    }

    /// The most recently modified `rollout-*.jsonl` under `root`.
    public func newestRollout() -> URL? {
        let fm = FileManager.default
        guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else { return nil }
        var best: (URL, Date)?
        for case let url as URL in walker {
            let name = url.lastPathComponent
            guard name.hasPrefix("rollout-"), name.hasSuffix(".jsonl") else { continue }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if best == nil || date > best!.1 || (date == best!.1 && name > best!.0.lastPathComponent) { best = (url, date) }
        }
        return best?.0
    }

    public static func read(file: URL, tailBytes: Int = 128 * 1024, maxTail: Int = 2 * 1024 * 1024, now: Date = Date()) -> CodexUsageReading? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd() else { return nil }
        var want = UInt64(max(1, tailBytes))
        while true {
            let start = size > want ? size - want : 0
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return nil }
            var lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
            if start > 0, !lines.isEmpty { lines.removeFirst() } // partial first line
            var tokens: CodexTokenUsage?
            for line in lines.reversed() {
                guard let obj = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
                if tokens == nil { tokens = tokenUsage(in: obj) }
                guard let limits = rateLimits(in: obj) else { continue }
                let at = UsageParsing.date(obj["timestamp"])
                var sample = sample(from: limits, lineTime: at ?? now)
                let t = tokens ?? tokenUsage(in: obj)
                if let last = t?.lastTotalTokens, let window = t?.contextWindow, window > 0 {
                    sample.contextUsed = UsageParsing.clampPercent(Double(last) / Double(window) * 100)
                }
                return CodexUsageReading(sessionID: sessionID(fromFileName: file.lastPathComponent), sample: sample,
                                         tokens: t, at: at, file: file)
            }
            if start == 0 || want >= UInt64(maxTail) { return nil }
            want = min(UInt64(maxTail), want * 2)
        }
    }

    // MARK: Parsing

    /// `rate_limits` in `payload` (event_msg token_count), `payload.info`, `msg`, or the line itself.
    static func rateLimits(in line: [String: Any]) -> [String: Any]? {
        let containers: [[String: Any]?] = [
            UsageParsing.object(line, "payload"),
            UsageParsing.object(UsageParsing.object(line, "payload"), "info"),
            UsageParsing.object(line, "msg"),
            line,
        ]
        for c in containers {
            if let r = UsageParsing.object(c, "rate_limits", "rateLimits"),
               UsageParsing.object(r, "primary") != nil || UsageParsing.object(r, "secondary") != nil { return r }
        }
        return nil
    }

    static func tokenUsage(in line: [String: Any]) -> CodexTokenUsage? {
        let payload = UsageParsing.object(line, "payload") ?? UsageParsing.object(line, "msg") ?? line
        guard let info = UsageParsing.object(payload, "info") ?? UsageParsing.object(payload, "token_usage", "tokenUsage") else { return nil }
        let total = UsageParsing.object(info, "total_token_usage", "totalTokenUsage") ?? info
        let last = UsageParsing.object(info, "last_token_usage", "lastTokenUsage")
        func int(_ o: [String: Any]?, _ keys: String...) -> Int? {
            guard let o else { return nil }
            for k in keys { if let n = UsageParsing.number(o[k]) { return Int(n) } }
            return nil
        }
        let t = CodexTokenUsage(inputTokens: int(total, "input_tokens", "inputTokens"),
                                cachedInputTokens: int(total, "cached_input_tokens", "cachedInputTokens"),
                                outputTokens: int(total, "output_tokens", "outputTokens"),
                                reasoningOutputTokens: int(total, "reasoning_output_tokens", "reasoningOutputTokens"),
                                totalTokens: int(total, "total_tokens", "totalTokens"),
                                lastTotalTokens: int(last, "total_tokens", "totalTokens"),
                                contextWindow: int(info, "model_context_window", "modelContextWindow"))
        return t == CodexTokenUsage() ? nil : t
    }

    /// primary → five-hour, secondary → weekly; `window_minutes` overrides the slot when it clearly says otherwise.
    static func sample(from limits: [String: Any], lineTime: Date) -> UsageSample {
        var s = UsageSample()
        for (slot, isPrimary) in [("primary", true), ("secondary", false)] {
            guard let w = UsageParsing.object(limits, slot) else { continue }
            let used = UsageParsing.clampPercent(UsageParsing.number(UsageParsing.value(w, "used_percent", "usedPercent",
                                                                                         "used_percentage", "usedPercentage")))
            var resets = UsageParsing.date(UsageParsing.value(w, "resets_at", "resetsAt"))
            if resets == nil, let secs = UsageParsing.number(UsageParsing.value(w, "resets_in_seconds", "resetsInSeconds")) {
                resets = lineTime.addingTimeInterval(secs)
            }
            let minutes = UsageParsing.number(UsageParsing.value(w, "window_minutes", "windowMinutes"))
            let weekly = minutes.map { $0 >= 24 * 60 } ?? !isPrimary
            if weekly { s.weekUsed = used; s.weekResetsAt = resets } else { s.fiveHourUsed = used; s.fiveHourResetsAt = resets }
        }
        return s
    }

    /// `rollout-2026-12-31T09-41-03-<uuid>.jsonl` → `<uuid>`.
    static func sessionID(fromFileName name: String) -> String? {
        guard name.hasSuffix(".jsonl") else { return nil }
        let stem = name.dropLast(6)
        guard stem.count >= 36 else { return nil }
        let candidate = String(stem.suffix(36))
        return UUID(uuidString: candidate) != nil ? candidate.lowercased() : nil
    }
}

/// Polls the newest rollout file every 30 s, only while started, and reports changed samples.
/// Callbacks arrive on `callbackQueue` (main by default).
public final class CodexUsageWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable (_ sessionID: String?, _ sample: UsageSample) -> Void

    private let reader: CodexUsageReader
    private let interval: TimeInterval
    private let queue = DispatchQueue(label: "pulsenotch.codex-usage")
    private let callbackQueue: DispatchQueue
    private let onSample: Handler
    private var timer: (any DispatchSourceTimer)?
    private var last: CodexUsageReading?
    private var lastStamp: (URL, Date, UInt64)?

    public init(reader: CodexUsageReader = CodexUsageReader(), interval: TimeInterval = 30,
                callbackQueue: DispatchQueue = .main, onSample: @escaping Handler) {
        self.reader = reader; self.interval = interval; self.callbackQueue = callbackQueue; self.onSample = onSample
    }

    deinit { timer?.cancel() }

    public var isRunning: Bool { queue.sync { timer != nil } }

    public func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: interval, leeway: .seconds(2))
            t.setEventHandler { [weak self] in self?.pollLocked() }
            timer = t
            t.resume()
        }
    }

    public func stop() {
        queue.async { [self] in timer?.cancel(); timer = nil }
    }

    /// One poll now (also what the timer runs). Returns the reading when it changed.
    @discardableResult
    public func poll() -> CodexUsageReading? { queue.sync { pollLocked() } }

    @discardableResult
    private func pollLocked() -> CodexUsageReading? {
        guard let file = reader.newestRollout() else { return nil }
        let attrs = try? FileManager.default.attributesOfItem(atPath: file.path)
        let stamp = (file, attrs?[.modificationDate] as? Date ?? .distantPast, (attrs?[.size] as? NSNumber)?.uint64Value ?? 0)
        if let l = lastStamp, l.0 == stamp.0, l.1 == stamp.1, l.2 == stamp.2 { return nil } // unchanged file
        lastStamp = stamp
        guard let reading = CodexUsageReader.read(file: file, tailBytes: reader.tailBytes, maxTail: reader.maxTail) else { return nil }
        guard reading.sample != last?.sample || reading.sessionID != last?.sessionID else { return nil }
        last = reading
        let handler = onSample
        callbackQueue.async { handler(reading.sessionID, reading.sample) }
        return reading
    }
}
