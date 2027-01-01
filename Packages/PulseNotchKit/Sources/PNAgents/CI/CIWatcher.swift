import Foundation
import Observation

// MARK: - Model

/// One row of `gh run list --json databaseId,status,conclusion,headBranch,name,workflowName,url,createdAt,updatedAt,headSha`.
public struct CIRun: Codable, Hashable, Sendable, Identifiable {
    public var databaseId: Int
    /// `queued`, `in_progress`, `completed`, `waiting`, `requested`, `pending`, `action_required`.
    public var status: String
    /// Empty until completed: `success`, `failure`, `cancelled`, `skipped`, `neutral`, `timed_out`, `startup_failure`, `action_required`, `stale`.
    public var conclusion: String?
    public var headBranch: String?
    public var name: String?
    public var workflowName: String?
    public var url: String?
    public var createdAt: Date?
    public var updatedAt: Date?
    public var headSha: String?

    public var id: Int { databaseId }
    public var isCompleted: Bool { status == "completed" }
    public var isRunning: Bool { status == "in_progress" }
    public var isFailed: Bool { isCompleted && ["failure", "timed_out", "startup_failure", "action_required"].contains(conclusion ?? "") }
    public var isCancelled: Bool { isCompleted && conclusion == "cancelled" }

    public init(databaseId: Int, status: String, conclusion: String? = nil, headBranch: String? = nil, name: String? = nil,
                workflowName: String? = nil, url: String? = nil, createdAt: Date? = nil, updatedAt: Date? = nil, headSha: String? = nil) {
        self.databaseId = databaseId; self.status = status; self.conclusion = conclusion; self.headBranch = headBranch
        self.name = name; self.workflowName = workflowName; self.url = url; self.createdAt = createdAt
        self.updatedAt = updatedAt; self.headSha = headSha
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        databaseId = try c.decode(Int.self, forKey: .databaseId)
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "completed"
        let conc = try c.decodeIfPresent(String.self, forKey: .conclusion)
        conclusion = conc?.isEmpty == true ? nil : conc
        headBranch = try c.decodeIfPresent(String.self, forKey: .headBranch)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        workflowName = try c.decodeIfPresent(String.self, forKey: .workflowName)
        url = try c.decodeIfPresent(String.self, forKey: .url)
        createdAt = try? c.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try? c.decodeIfPresent(Date.self, forKey: .updatedAt)
        headSha = try c.decodeIfPresent(String.self, forKey: .headSha)
    }

    public static func decodeList(_ data: Data) throws -> [CIRun] {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode([CIRun].self, from: data)
    }
}

public enum CIOverall: Hashable, Sendable {
    case none, queued, running, success, failure, cancelled
    /// `gh` missing, not signed in, not a GitHub repo …; never an error the user has to dismiss.
    case unavailable(String)

    public var isActive: Bool { self == .queued || self == .running }
}

public struct CIStatus: Hashable, Sendable {
    /// Runs for this push (newest first), one per workflow.
    public var runs: [CIRun]
    public var overall: CIOverall
    /// The run to open: the first failing one, else the newest.
    public var url: URL?
    public var pushedAt: Date
    public var checkedAt: Date?

    public init(runs: [CIRun] = [], overall: CIOverall = .none, url: URL? = nil, pushedAt: Date, checkedAt: Date? = nil) {
        self.runs = runs; self.overall = overall; self.url = url; self.pushedAt = pushedAt; self.checkedAt = checkedAt
    }

    /// Summarises the runs (AGENTS.md §11.2 chip): any failure wins, then running, then queued;
    /// all completed → cancelled if any was, else success (skipped / neutral count as success).
    public static func overall(of runs: [CIRun]) -> CIOverall {
        if runs.isEmpty { return .none }
        if runs.contains(where: \.isFailed) { return .failure }
        if runs.contains(where: \.isRunning) { return .running }
        if runs.contains(where: { !$0.isCompleted }) { return .queued }
        if runs.contains(where: \.isCancelled) { return .cancelled }
        return .success
    }
}

public struct CIKey: Hashable, Sendable {
    public var repoDir: String
    public var branch: String
    public init(repoDir: String, branch: String) {
        self.repoDir = URL(fileURLWithPath: repoDir).standardizedFileURL.path
        self.branch = branch
    }
}

// MARK: - Injection points

public struct CICommandResult: Sendable {
    public var exitCode: Int32
    public var stdout: Data
    public var stderr: String
    public init(exitCode: Int32, stdout: Data, stderr: String = "") {
        self.exitCode = exitCode; self.stdout = stdout; self.stderr = stderr
    }
}

/// Runs `gh` with arguments in a directory. Returns nil if `gh` can't be launched (not installed).
public protocol CICommandRunner: Sendable {
    func run(_ arguments: [String], in directory: URL) async -> CICommandResult?
}

public protocol CICancellable: AnyObject { func cancel() }

/// Schedules work after a delay; tests use a manual scheduler so nothing sleeps.
@MainActor
public protocol CIScheduler: AnyObject {
    func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () async -> Void) -> any CICancellable
}

@MainActor
public final class TaskCIScheduler: CIScheduler {
    final class Handle: CICancellable {
        var task: Task<Void, Never>?
        func cancel() { task?.cancel() }
    }

    public init() {}

    public func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () async -> Void) -> any CICancellable {
        let h = Handle()
        h.task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await work()
        }
        return h
    }
}

// MARK: - Watcher

/// AGENTS.md §11.2 / F16: after an agent's `git push`, watches the branch's GitHub Actions runs with `gh`.
/// Polls every 15 s only while a run for the push is queued or running, gives runs `appearGrace`
/// to show up, stops when all are complete or 30 min after the push. The status stays readable for
/// those 30 min (the session's CI chip), then `status(repoDir:branch:)` returns nil.
@MainActor
@Observable
public final class CIWatcher {
    public static let pollInterval: TimeInterval = 15
    public static let watchWindow: TimeInterval = 30 * 60
    /// How long to wait for the push's runs to appear before giving up with `.none`.
    public static let appearGrace: TimeInterval = 3 * 60
    /// Runs created this long before the push still count (clock skew between the Mac and GitHub).
    public static let skew: TimeInterval = 60

    public private(set) var statuses: [CIKey: CIStatus] = [:]

    @ObservationIgnored private let runner: any CICommandRunner
    @ObservationIgnored private let scheduler: any CIScheduler
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var pending: [CIKey: any CICancellable] = [:]
    @ObservationIgnored private var shas: [CIKey: String] = [:]
    @ObservationIgnored private var generation: [CIKey: Int] = [:]

    public init(runner: any CICommandRunner = GHCommandRunner(), scheduler: (any CIScheduler)? = nil,
                now: @escaping @MainActor () -> Date = { Date() }) {
        self.runner = runner
        self.scheduler = scheduler ?? TaskCIScheduler()
        self.now = now
    }

    /// Current status for the session's (repo, branch), or nil if nothing was pushed in the last 30 min.
    public func status(repoDir: String, branch: String) -> CIStatus? {
        let key = CIKey(repoDir: repoDir, branch: branch)
        guard let s = statuses[key], now().timeIntervalSince(s.pushedAt) < Self.watchWindow else { return nil }
        return s
    }

    /// True while a poll is scheduled for the key.
    public func isPolling(repoDir: String, branch: String) -> Bool { pending[CIKey(repoDir: repoDir, branch: branch)] != nil }

    /// Entry point: an agent's `git push` step succeeded. `headSha` (if known) narrows the runs to that commit.
    @discardableResult
    public func didPush(repoDir: String, branch: String, at: Date, headSha: String? = nil) -> Task<Void, Never> {
        let key = CIKey(repoDir: repoDir, branch: branch)
        pending.removeValue(forKey: key)?.cancel()
        shas[key] = headSha
        let gen = (generation[key] ?? 0) + 1
        generation[key] = gen
        statuses[key] = CIStatus(overall: .queued, pushedAt: at)
        return Task { @MainActor in await self.poll(key, generation: gen) }
    }

    /// Stops everything (app quit / feature off).
    public func stopAll() {
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
    }

    /// Drops statuses older than the watch window.
    public func prune() {
        let t = now()
        for (k, s) in statuses where t.timeIntervalSince(s.pushedAt) >= Self.watchWindow {
            statuses.removeValue(forKey: k)
            pending.removeValue(forKey: k)?.cancel()
        }
    }

    func poll(_ key: CIKey, generation gen: Int) async {
        guard generation[key] == gen, var status = statuses[key] else { return }
        pending.removeValue(forKey: key)
        guard now().timeIntervalSince(status.pushedAt) < Self.watchWindow else { return } // 30 min after the push: stop
        let args = ["run", "list", "--branch", key.branch, "--limit", "5", "--json",
                    "databaseId,status,conclusion,headBranch,name,workflowName,url,createdAt,updatedAt,headSha"]
        let result = await runner.run(args, in: URL(fileURLWithPath: key.repoDir))
        guard generation[key] == gen else { return } // a newer push took over while gh ran
        let t = now()
        status.checkedAt = t

        guard let result else {
            status.overall = .unavailable("GitHub CLI (gh) isn't installed")
            statuses[key] = status
            return
        }
        guard result.exitCode == 0, let all = try? CIRun.decodeList(result.stdout) else {
            status.overall = .unavailable(Self.reason(result))
            statuses[key] = status
            return
        }
        let runs = Self.relevant(all, branch: key.branch, pushedAt: status.pushedAt, sha: shas[key])
        status.runs = runs
        status.overall = CIStatus.overall(of: runs)
        if runs.isEmpty, t.timeIntervalSince(status.pushedAt) < Self.appearGrace { status.overall = .queued }
        status.url = (runs.first(where: \.isFailed) ?? runs.first)?.url.flatMap(URL.init(string:))
        statuses[key] = status

        let waiting = runs.isEmpty ? t.timeIntervalSince(status.pushedAt) < Self.appearGrace : runs.contains { !$0.isCompleted }
        guard waiting, t.timeIntervalSince(status.pushedAt) + Self.pollInterval < Self.watchWindow else { return }
        pending[key] = scheduler.schedule(after: Self.pollInterval) { [weak self] in
            await self?.poll(key, generation: gen)
        }
    }

    /// Runs for this push: same branch, matching sha when known, else created after the push (minus skew);
    /// newest per workflow (re-runs replace older attempts).
    static func relevant(_ runs: [CIRun], branch: String, pushedAt: Date, sha: String?) -> [CIRun] {
        let forPush = runs.filter { run in
            if let b = run.headBranch, b != branch { return false }
            if let sha, let h = run.headSha { return h.hasPrefix(sha) || sha.hasPrefix(h) }
            guard let c = run.createdAt else { return true }
            return c >= pushedAt.addingTimeInterval(-skew)
        }
        var seen = Set<String>()
        return forPush.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }.filter {
            seen.insert($0.workflowName ?? $0.name ?? "\($0.databaseId)").inserted
        }
    }

    static func reason(_ r: CICommandResult) -> String {
        let e = r.stderr.lowercased()
        if e.contains("gh auth login") || e.contains("not logged") || e.contains("authentication") { return "GitHub CLI isn't signed in (gh auth login)" }
        if e.contains("not a git repository") { return "Not a git repository" }
        if e.contains("no git remote") || e.contains("none of the git remotes") || e.contains("could not determine") || e.contains("failed to determine base repo") {
            return "No GitHub remote for this repository"
        }
        if e.contains("http 404") || e.contains("not found") { return "Repository not found on GitHub" }
        if r.exitCode == 0 { return "Unexpected output from gh" }
        let line = r.stderr.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        return line.isEmpty ? "gh exited with \(r.exitCode)" : String(line.prefix(120))
    }
}

// MARK: - Real runner

/// Runs the real `gh`. Apps started from Finder don't get the shell's PATH, so the usual install
/// locations are checked first.
public struct GHCommandRunner: CICommandRunner {
    public var timeout: TimeInterval
    public var candidates: [String]

    public init(timeout: TimeInterval = 20,
                candidates: [String] = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]) {
        self.timeout = timeout; self.candidates = candidates
    }

    func executable() -> String? {
        let fm = FileManager.default
        if let hit = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) { return hit }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return path.split(separator: ":").map { "\($0)/gh" }.first { fm.isExecutableFile(atPath: $0) }
    }

    public func run(_ arguments: [String], in directory: URL) async -> CICommandResult? {
        guard let gh = executable() else { return nil }
        let timeout = self.timeout
        return await withCheckedContinuation { (cont: CheckedContinuation<CICommandResult?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: gh)
                p.arguments = arguments
                p.currentDirectoryURL = directory
                var env = ProcessInfo.processInfo.environment
                env["GH_PROMPT_DISABLED"] = "1"
                env["NO_COLOR"] = "1"
                env["GH_NO_UPDATE_NOTIFIER"] = "1"
                p.environment = env
                let out = Pipe(), err = Pipe()
                p.standardOutput = out
                p.standardError = err
                p.standardInput = FileHandle.nullDevice
                do { try p.run() } catch { cont.resume(returning: nil); return }
                let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let group = DispatchGroup()
                nonisolated(unsafe) var errData = Data()
                group.enter()
                DispatchQueue.global().async { errData = err.fileHandleForReading.readDataToEndOfFile(); group.leave() }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                p.waitUntilExit()
                killer.cancel()
                cont.resume(returning: CICommandResult(exitCode: p.terminationStatus, stdout: outData,
                                                       stderr: String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}
