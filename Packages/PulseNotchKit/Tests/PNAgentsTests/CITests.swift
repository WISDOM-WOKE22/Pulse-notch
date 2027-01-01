import Foundation
import Testing
@testable import PNAgents

private func ciFixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: "ci/\(name).json")
    return try Data(contentsOf: url)
}

/// Returns queued responses in order (the last one repeats) and records each call.
final class FixtureRunner: CICommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [CICommandResult?]
    private(set) var calls: [([String], URL)] = []
    init(_ responses: [CICommandResult?]) { self.responses = responses }
    var callCount: Int { lock.withLock { calls.count } }
    func run(_ arguments: [String], in directory: URL) async -> CICommandResult? {
        lock.withLock {
            calls.append((arguments, directory))
            return responses.count > 1 ? responses.removeFirst() : responses.first ?? nil
        }
    }
    static func json(_ names: String...) throws -> FixtureRunner {
        FixtureRunner(try names.map { CICommandResult(exitCode: 0, stdout: try ciFixture($0)) })
    }
}

/// Collects scheduled work; tests fire it after moving the fake clock.
@MainActor
final class ManualScheduler: CIScheduler {
    final class Item: CICancellable {
        let after: TimeInterval
        let work: @MainActor () async -> Void
        var cancelled = false
        init(after: TimeInterval, work: @escaping @MainActor () async -> Void) { self.after = after; self.work = work }
        func cancel() { cancelled = true }
    }
    var items: [Item] = []
    var live: [Item] { items.filter { !$0.cancelled } }
    func schedule(after seconds: TimeInterval, _ work: @escaping @MainActor () async -> Void) -> any CICancellable {
        let i = Item(after: seconds, work: work); items.append(i); return i
    }
    /// Runs the pending items (once each).
    func fire() async {
        let due = live
        items.removeAll()
        for i in due { await i.work() }
    }
}

@MainActor
final class Clock { var now: Date; init(_ d: Date) { now = d } }

@MainActor
@Suite("CI watcher (S42)")
struct CIWatcherTests {
    let pushedAt = try! Date("2026-12-31T09:30:00Z", strategy: .iso8601)
    let repo = "/Users/dev/app"
    let branch = "feature/login"

    func make(_ runner: FixtureRunner) -> (CIWatcher, ManualScheduler, Clock) {
        let clock = Clock(pushedAt.addingTimeInterval(5))
        let sched = ManualScheduler()
        let w = CIWatcher(runner: runner, scheduler: sched, now: { clock.now })
        return (w, sched, clock)
    }

    func overall(_ fixture: String) async throws -> CIStatus {
        let (w, _, _) = make(try .json(fixture))
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        return try #require(w.status(repoDir: repo, branch: branch))
    }

    @Test("Status per fixture", arguments: [
        ("queued", CIOverall.queued), ("in-progress", .running), ("success", .success),
        ("failure", .failure), ("cancelled", .cancelled), ("rerun", .success),
    ])
    func statuses(_ fixture: String, _ expected: CIOverall) async throws {
        let s = try await overall(fixture)
        #expect(s.overall == expected)
        #expect(!s.runs.contains { $0.databaseId == 53_000_000_001 }, "the previous push's run is ignored")
    }

    @Test("Failure links to the failing run; rerun keeps only the newest attempt per workflow")
    func urls() async throws {
        let f = try await overall("failure")
        #expect(f.url?.absoluteString == "https://github.com/example/app/actions/runs/53000000010")
        let r = try await overall("rerun")
        #expect(r.runs.count == 1)
        #expect(r.runs[0].databaseId == 53_000_000_012)
    }

    @Test("Runs gh run list for the branch, in the repo directory")
    func arguments() async throws {
        let runner = try FixtureRunner.json("success")
        let (w, _, _) = make(runner)
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        let (args, dir) = try #require(runner.calls.first)
        #expect(args == ["run", "list", "--branch", branch, "--limit", "5", "--json",
                         "databaseId,status,conclusion,headBranch,name,workflowName,url,createdAt,updatedAt,headSha"])
        #expect(dir.path == repo)
    }

    @Test("Polls every 15 s while a run is active and stops once all complete")
    func pollUntilDone() async throws {
        let runner = try FixtureRunner.json("queued", "in-progress", "failure", "success")
        let (w, sched, clock) = make(runner)
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        #expect(w.status(repoDir: repo, branch: branch)?.overall == .queued)
        #expect(sched.live.map(\.after) == [15])
        #expect(w.isPolling(repoDir: repo, branch: branch))
        clock.now += 15; await sched.fire()
        #expect(w.status(repoDir: repo, branch: branch)?.overall == .running)
        clock.now += 15; await sched.fire()
        #expect(w.status(repoDir: repo, branch: branch)?.overall == .failure)
        #expect(sched.live.count == 1, "Lint still running: keep polling after a failure")
        clock.now += 15; await sched.fire()
        #expect(w.status(repoDir: repo, branch: branch)?.overall == .success)
        #expect(sched.live.isEmpty, "all complete: no more polls")
        #expect(!w.isPolling(repoDir: repo, branch: branch))
        #expect(runner.callCount == 4)
    }

    @Test("Completed at the first check: no polling at all")
    func completedImmediately() async throws {
        let (w, sched, _) = make(try .json("success"))
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        #expect(sched.live.isEmpty)
    }

    @Test("Runs not there yet: waits up to the grace period, then gives up with .none")
    func noRunsAppear() async throws {
        let runner = try FixtureRunner.json("old-only")
        let (w, sched, clock) = make(runner)
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        #expect(w.status(repoDir: repo, branch: branch)?.overall == .queued)
        while !sched.live.isEmpty {
            clock.now += 15; await sched.fire()
        }
        #expect(w.status(repoDir: repo, branch: branch)?.overall == CIOverall.none)
        #expect(clock.now.timeIntervalSince(pushedAt) <= CIWatcher.appearGrace + 15)
        #expect(runner.callCount <= Int(CIWatcher.appearGrace / 15) + 2)
    }

    @Test("Stops 30 min after the push even if a run is stuck; status expires then")
    func stopsAfterWindow() async throws {
        let runner = try FixtureRunner.json("in-progress")
        let (w, sched, clock) = make(runner)
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        var polls = 0
        while !sched.live.isEmpty && polls < 1000 {
            clock.now += 15; await sched.fire(); polls += 1
        }
        #expect(sched.live.isEmpty)
        #expect(clock.now.timeIntervalSince(pushedAt) <= CIWatcher.watchWindow + 1)
        #expect(polls >= 100 && polls <= 121)
        clock.now = pushedAt.addingTimeInterval(CIWatcher.watchWindow + 1)
        #expect(w.status(repoDir: repo, branch: branch) == nil)
        w.prune()
        #expect(w.statuses.isEmpty)
    }

    @Test("A new push replaces the old watch (old poll cancelled)")
    func rePush() async throws {
        let (w, sched, clock) = make(try .json("in-progress"))
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        let first = try #require(sched.live.first)
        clock.now += 60
        await w.didPush(repoDir: repo, branch: branch, at: clock.now).value
        #expect(first.cancelled)
        #expect(sched.live.count == 1)
    }

    @Test("headSha narrows runs to the pushed commit")
    func sha() async throws {
        let (w, _, _) = make(try .json("in-progress"))
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt, headSha: "0000000000000000000000000000000000000001").value
        let s = try #require(w.status(repoDir: repo, branch: branch))
        #expect(s.runs.map(\.databaseId) == [53_000_000_001])
        #expect(s.overall == .success)
    }

    @Test("gh missing, signed out, no remote, garbage: .unavailable, no polling", arguments: [
        (nil as CICommandResult?, "isn't installed"),
        (CICommandResult(exitCode: 4, stdout: Data(), stderr: "To get started with GitHub CLI, please run:  gh auth login"), "signed in"),
        (CICommandResult(exitCode: 1, stdout: Data(), stderr: "failed to determine base repo: failed to run git: fatal: not a git repository (or any of the parent directories): .git"), "Not a git repository"),
        (CICommandResult(exitCode: 1, stdout: Data(), stderr: "none of the git remotes configured for this repository point to a known GitHub host."), "No GitHub remote"),
        (CICommandResult(exitCode: 0, stdout: Data("<html>".utf8)), "Unexpected"),
    ])
    func unavailable(_ result: CICommandResult?, _ reason: String) async throws {
        let (w, sched, _) = make(FixtureRunner([result]))
        await w.didPush(repoDir: repo, branch: branch, at: pushedAt).value
        let s = try #require(w.status(repoDir: repo, branch: branch))
        guard case .unavailable(let r) = s.overall else { Issue.record("expected unavailable, got \(s.overall)"); return }
        #expect(r.contains(reason))
        #expect(sched.live.isEmpty)
    }

    @Test("Decodes real gh shape (empty conclusion = nil)")
    func decode() throws {
        let runs = try CIRun.decodeList(try ciFixture("in-progress"))
        #expect(runs.count == 3)
        #expect(runs[0].conclusion == nil && runs[0].isRunning)
        #expect(runs[0].createdAt == (try Date("2026-12-31T09:30:20Z", strategy: .iso8601)))
        #expect(try CIRun.decodeList(try ciFixture("empty")).isEmpty)
    }
}

@Suite("Git push detector (S42)")
struct GitPushDetectorTests {
    @Test("Pushes", arguments: [
        "git push", "git push origin main", "cd api && git push", "cd ~/src/app && git push -u origin HEAD",
        "git -C api push", "GIT_SSH_COMMAND='ssh -i k' git push --force-with-lease", "npm test && git push origin feature/x",
        "git commit -m 'wip' && git push", "/usr/bin/git push",
    ])
    func pushes(_ c: String) { #expect(GitPushDetector.isPush(command: c)) }

    @Test("Not pushes", arguments: [
        "git push --dry-run", "git push -n origin main", "git push --help", "echo \"git push\"", "git status",
        "git pull", "gitpush", "git log --grep push", "git stash push", "echo 'run git push later'",
    ])
    func notPushes(_ c: String) { #expect(!GitPushDetector.isPush(command: c)) }

    @Test("Extracts directory, remote and branch")
    func parse() {
        #expect(GitPushDetector.parse(command: "cd api && git push origin HEAD:release/1.2")
                == .init(directory: "api", remote: "origin", branch: "release/1.2"))
        #expect(GitPushDetector.parse(command: "git -C /x/y push -u origin feature")
                == .init(directory: "/x/y", remote: "origin", branch: "feature"))
        #expect(GitPushDetector.parse(command: "git push") == .init(directory: nil, remote: nil, branch: nil))
        #expect(GitPushDetector.parse(command: "git push origin HEAD")?.branch == nil)
        #expect(GitPushDetector.parse(command: "git push origin +refs/heads/main")?.branch == "main")
    }
}
