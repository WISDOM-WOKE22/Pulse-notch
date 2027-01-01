import Foundation
import Testing
@testable import PNAgents
import PNProtocol

/// Hooks keep working: the helper survives the app moving, and outdated installs are spotted.
@Suite("Hook health")
struct HookHealthTests {
    func sandbox(hookPath: String = "/Users/me/.local/bin/pulsenotch-hook") throws -> (HookInstaller, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "pn-health-\(UUID())")
        try FileManager.default.createDirectory(at: root.appending(path: ".claude"), withIntermediateDirectories: true)
        return (HookInstaller(home: root, hookPath: hookPath, stateDir: root.appending(path: "state")), root)
    }

    func rewrite(_ url: URL, _ change: (inout [String: Any]) -> Void) throws {
        var obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        change(&obj)
        try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]).write(to: url)
    }

    @Test("Fresh install is up to date, even after the agent reformats its file")
    func fresh() throws {
        let (inst, root) = try sandbox()
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        #expect(!inst.needsUpdate(.claudeCode))
        try rewrite(root.appending(path: ".claude/settings.json")) { $0["theme"] = "dark" } // other keys, other formatting
        #expect(!inst.needsUpdate(.claudeCode))
        #expect(!inst.needsUpdate(.codex), "not installed isn't outdated")
    }

    @Test("An old approval timeout, a missing event or another helper path needs an update; updating fixes it")
    func outdated() throws {
        let (inst, root) = try sandbox()
        let url = root.appending(path: ".claude/settings.json")
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        try rewrite(url) { obj in // what versions before 1 Jan 2027 wrote: 60 s + 15
            var hooks = obj["hooks"] as! [String: Any]
            var perm = hooks["PermissionRequest"] as! [[String: Any]]
            var inner = perm[0]["hooks"] as! [[String: Any]]
            inner[0]["timeout"] = 75
            perm[0]["hooks"] = inner; hooks["PermissionRequest"] = perm; obj["hooks"] = hooks
        }
        #expect(inst.needsUpdate(.claudeCode))
        let plan = try inst.planInstall(.claudeCode)
        #expect(plan.diff.contains("-") && plan.diff.contains("315"))
        try inst.apply(plan, isInstall: true)
        #expect(!inst.needsUpdate(.claudeCode))

        try rewrite(url) { obj in var h = obj["hooks"] as! [String: Any]; h.removeValue(forKey: "SubagentStart"); obj["hooks"] = h }
        #expect(inst.needsUpdate(.claudeCode))
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)

        let moved = HookInstaller(home: root, hookPath: "/opt/pn/pulsenotch-hook", stateDir: root.appending(path: "state"))
        #expect(moved.needsUpdate(.claudeCode))
    }

    @Test("Health reports a missing helper")
    func health() throws {
        let (inst, _) = try sandbox(hookPath: "/nonexistent/pulsenotch-hook")
        #expect(inst.health(.claudeCode) == .init(installed: false, helperOK: false, upToDate: true, problems: []))
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        let h = inst.health(.claudeCode)
        #expect(!h.ok && !h.helperOK && h.problems.count == 1)
    }

    // MARK: Helper file

    func helperDir() throws -> (URL, URL, URL) {
        let dir = FileManager.default.temporaryDirectory.appending(path: "pn-helper-\(UUID())")
        let appA = dir.appending(path: "A.app/Contents/Helpers/pulsenotch-hook")
        try FileManager.default.createDirectory(at: appA.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho A\n".utf8).write(to: appA)
        return (dir, appA, dir.appending(path: "bin/pulsenotch-hook"))
    }

    @Test("A dangling link from an old app location is replaced by a working copy")
    func danglingLink() throws {
        let (dir, appA, target) = try helperDir()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: target.path, withDestinationPath: dir.appending(path: "gone.app/Contents/Helpers/pulsenotch-hook").path)
        #expect(!FileManager.default.isExecutableFile(atPath: target.path), "broken before")
        let out = try HookHelperFile.refresh(from: appA, to: target, create: false)
        #expect(out == .written(replacedLink: dir.appending(path: "gone.app/Contents/Helpers/pulsenotch-hook").path))
        #expect(FileManager.default.isExecutableFile(atPath: target.path))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: target.path)) == nil, "a real file, not a link")
        #expect(try Data(contentsOf: target) == Data(contentsOf: appA))
        // The app moves away: the copy keeps working.
        try FileManager.default.removeItem(at: dir.appending(path: "A.app"))
        #expect(FileManager.default.isExecutableFile(atPath: target.path))
    }

    @Test("Same bytes: nothing written; newer app: replaced; nothing there and not asked: left alone")
    func refreshRules() throws {
        let (_, appA, target) = try helperDir()
        #expect(try HookHelperFile.refresh(from: appA, to: target, create: false) == .notNeeded)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        #expect(try HookHelperFile.refresh(from: appA, to: target, create: true) == .written(replacedLink: nil))
        #expect(try HookHelperFile.refresh(from: appA, to: target, create: true) == .current)
        try Data("#!/bin/sh\necho B\n".utf8).write(to: appA)
        #expect(try HookHelperFile.refresh(from: appA, to: target, create: false) == .written(replacedLink: nil))
        #expect(try String(contentsOf: target, encoding: .utf8).contains("echo B"))
        HookHelperFile.remove(at: target)
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}
