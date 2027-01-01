import Foundation

/// Adds up today's tokens from the logs the agents keep themselves (AGENTS.md §12):
/// Claude Code `~/.claude/projects/**/*.jsonl` and Codex `~/.codex/sessions/**/rollout-*.jsonl`.
///
/// These logs also hold whole conversations. Only the token counts, model and time of a line are used;
/// nothing else is kept, shown or written anywhere. Files get large (hundreds of MB in a day), so each
/// one is read once and after that only what was added to it.
///
/// Not thread-safe: `UsageLogWatcher` keeps it on one queue.
public final class UsageLogScanner {
    struct FileState {
        var offset: UInt64 = 0
        /// Codex: model of the current turn and the running total of the session.
        var model: String?
        var total: CodexTokenUsage?
    }

    let claudeRoots: [URL]
    let codexRoot: URL
    let calendar: Calendar
    let chunk: Int
    private var files: [String: FileState] = [:]
    /// Claude repeats a request's usage on every line of its answer, and copies lines into the new
    /// file when a session is resumed: count each request once.
    private var seen: Set<String> = []
    public private(set) var usage: DailyUsage

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, calendar: Calendar = .current,
                now: Date = Date(), chunk: Int = 4 << 20) {
        claudeRoots = [home.appending(path: ".claude/projects"), home.appending(path: ".config/claude/projects")]
        codexRoot = home.appending(path: ".codex/sessions")
        self.calendar = calendar
        self.chunk = max(16, chunk)
        usage = DailyUsage(dayStart: calendar.startOfDay(for: now))
    }

    /// Reads what's new and returns today's totals.
    @discardableResult
    public func scan(now: Date = Date()) -> DailyUsage {
        let today = calendar.startOfDay(for: now)
        if today != usage.dayStart {
            usage = DailyUsage(dayStart: today)
            seen.removeAll()
        }
        for root in claudeRoots {
            for f in changed(under: root, since: today, matching: { $0.hasSuffix(".jsonl") }) {
                read(f, needles: ["\"usage\""]) { [self] line, _ in
                    guard let (key, entry) = Self.claudeEntry(line), entry.at >= today, seen.insert(key).inserted else { return }
                    usage.add(entry, calendar: calendar)
                }
            }
        }
        for f in changed(under: codexRoot, since: today, matching: { $0.hasPrefix("rollout-") && $0.hasSuffix(".jsonl") }) {
            read(f, needles: ["token_count", "turn_context"]) { [self] line, state in
                if let entry = Self.codexEntry(line, state: &state) { usage.add(entry, calendar: calendar) }
            }
        }
        return usage
    }

    // MARK: Files

    private func changed(under root: URL, since: Date, matching: (String) -> Bool) -> [URL] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var out: [URL] = []
        for case let url as URL in walker where matching(url.lastPathComponent) {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true,
                  let m = v.contentModificationDate, m >= since else { continue }
            if let s = files[url.path], UInt64(v.fileSize ?? 0) == s.offset { continue }
            out.append(url)
        }
        return out.sorted { $0.path < $1.path }
    }

    /// Calls `body` with each new complete line containing one of the needles. A last line that is
    /// still being written stays for the next scan.
    private func read(_ url: URL, needles: [String], _ body: (Data, inout FileState) -> Void) {
        guard let h = try? FileHandle(forReadingFrom: url), let size = try? h.seekToEnd() else { return }
        defer { try? h.close() }
        var state = files[url.path] ?? FileState()
        if size < state.offset { state = FileState() } // replaced or cut short: start over
        defer { files[url.path] = state }
        guard (try? h.seek(toOffset: state.offset)) != nil else { return }
        let needles = needles.map { Array($0.utf8) }
        var carry = Data()
        var more = true
        while more {
            autoreleasepool {
                guard let d = try? h.read(upToCount: chunk), !d.isEmpty else { more = false; return }
                guard let lastNewline = d.lastIndex(of: 0x0A) else { carry.append(d); return }
                carry.append(d[d.startIndex...lastNewline])
                let complete = carry
                carry = Data(d[d.index(after: lastNewline)...])
                complete.withUnsafeBytes { raw in
                    guard let base = raw.baseAddress else { return }
                    var start = 0
                    while start < raw.count, let nl = memchr(base + start, 0x0A, raw.count - start) {
                        let length = UnsafeRawPointer(nl) - (base + start)
                        if needles.contains(where: { memmem(base + start, length, $0, $0.count) != nil }) {
                            body(Data(bytes: base + start, count: length), &state)
                        }
                        start += length + 1
                    }
                }
                state.offset += UInt64(complete.count)
            }
        }
    }

    // MARK: Lines

    /// An assistant line of a Claude Code transcript → the request's key and usage.
    static func claudeEntry(_ line: Data) -> (key: String, entry: UsageEntry)? {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], o["type"] as? String == "assistant",
              let m = o["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
              let model = m["model"] as? String, model != "<synthetic>",
              let at = UsageParsing.date(o["timestamp"]) else { return nil }
        func int(_ d: [String: Any]?, _ k: String) -> Int { max(0, Int(UsageParsing.number(d?[k]) ?? 0)) }
        let split = u["cache_creation"] as? [String: Any]
        let written = int(u, "cache_creation_input_tokens")
        let hour = min(written, int(split, "ephemeral_1h_input_tokens"))
        let t = TokenTally(input: int(u, "input_tokens"), cacheWrite5m: written - hour, cacheWrite1h: hour,
                           cacheRead: int(u, "cache_read_input_tokens"), output: int(u, "output_tokens"))
        var cost = TokenPrice.of(model: model)?.cost(t)
        if u["speed"] as? String == "fast" { cost = cost.map { $0 * 2 } }          // fast mode: 2×
        if u["inference_geo"] as? String == "us" { cost = cost.map { $0 * 1.1 } }  // US-only inference: 1.1×
        cost = cost.map { $0 + Double(int(u["server_tool_use"] as? [String: Any], "web_search_requests")) * 0.01 }
        let id = m["id"] as? String, request = o["requestId"] as? String
        let key = id == nil && request == nil ? (o["uuid"] as? String ?? UUID().uuidString) : "\(id ?? "")|\(request ?? "")"
        return (key, UsageEntry(agent: .claudeCode, at: at, tokens: t, cost: cost))
    }

    /// A Codex rollout line. `token_count` carries the session's running total and is sometimes written
    /// twice, so each request is the difference with the total before it.
    static func codexEntry(_ line: Data, state: inout FileState) -> UsageEntry? {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return nil }
        let payload = UsageParsing.object(o, "payload") ?? UsageParsing.object(o, "msg") ?? o
        if o["type"] as? String == "turn_context" || payload["type"] as? String == "turn_context" {
            if let m = payload["model"] as? String { state.model = m }
            return nil
        }
        guard payload["type"] as? String == "token_count", let info = UsageParsing.object(payload, "info"),
              let total = CodexUsageReader.tokenUsage(in: o) else { return nil }
        let previous = state.total
        state.total = total
        func tally(_ input: Int?, _ cached: Int?, _ output: Int?) -> TokenTally {
            let i = max(0, input ?? 0), c = min(i, max(0, cached ?? 0))
            return TokenTally(input: i - c, cacheRead: c, output: max(0, output ?? 0))
        }
        let t: TokenTally
        if let p = previous, (total.totalTokens ?? 0) >= (p.totalTokens ?? 0) {
            t = tally((total.inputTokens ?? 0) - (p.inputTokens ?? 0), (total.cachedInputTokens ?? 0) - (p.cachedInputTokens ?? 0),
                      (total.outputTokens ?? 0) - (p.outputTokens ?? 0))
        } else if let last = UsageParsing.object(info, "last_token_usage", "lastTokenUsage") {
            // First count in this file (a resumed session's total includes older work) or a new total.
            func int(_ a: String, _ b: String) -> Int? { UsageParsing.number(UsageParsing.value(last, a, b)).map { Int($0) } }
            t = tally(int("input_tokens", "inputTokens"), int("cached_input_tokens", "cachedInputTokens"), int("output_tokens", "outputTokens"))
        } else {
            t = tally(total.inputTokens, total.cachedInputTokens, total.outputTokens)
        }
        guard t != TokenTally(), let at = UsageParsing.date(o["timestamp"]) else { return nil }
        return UsageEntry(agent: .codex, at: at, tokens: t, cost: state.model.flatMap(TokenPrice.of(model:))?.cost(t))
    }
}

/// Runs the scanner in the background: once a minute, and at once when the usage is about to be shown.
public final class UsageLogWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "pulsenotch.daily-usage", qos: .utility)
    private let interval: TimeInterval
    private let onChange: @MainActor @Sendable (DailyUsage) -> Void
    private let make: @Sendable () -> UsageLogScanner
    // Only touched on `queue`.
    private var scanner: UsageLogScanner?
    private var timer: (any DispatchSourceTimer)?
    private var last: DailyUsage?
    private var lastScan = Date.distantPast

    public init(interval: TimeInterval = 60, scanner: @escaping @Sendable () -> UsageLogScanner = { UsageLogScanner() },
                onChange: @escaping @MainActor @Sendable (DailyUsage) -> Void) {
        self.interval = interval; make = scanner; self.onChange = onChange
    }

    deinit { timer?.cancel() }

    public func start() {
        queue.async { [self] in
            guard timer == nil else { return }
            scanner = make()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: interval, leeway: .seconds(10))
            t.setEventHandler { [weak self] in self?.scan() }
            timer = t
            t.resume()
        }
    }

    public func stop() { queue.async { [self] in timer?.cancel(); timer = nil; scanner = nil; last = nil; lastScan = .distantPast } }

    /// The strip or the Usage view opened: don't make the user look at minute-old numbers.
    public func refresh() {
        queue.async { [self] in
            guard timer != nil, Date().timeIntervalSince(lastScan) > 3 else { return }
            scan()
        }
    }

    private func scan() {
        guard let u = scanner?.scan() else { return }
        lastScan = Date()
        guard u != last else { return }
        last = u
        let report = onChange
        Task { @MainActor in report(u) }
    }
}
