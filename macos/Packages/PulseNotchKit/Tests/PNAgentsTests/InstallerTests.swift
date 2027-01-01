import Foundation
import Testing
@testable import PNAgents

@Suite("Hook installer (AGENTS.md §16)")
struct InstallerTests {
    func sandbox() throws -> (HookInstaller, URL) {
        let root = FileManager.default.temporaryDirectory.appending(path: "pn-inst-\(UUID())")
        try FileManager.default.createDirectory(at: root.appending(path: ".claude"), withIntermediateDirectories: true)
        let inst = HookInstaller(home: root, hookPath: "/Users/me/.local/bin/pulsenotch-hook", stateDir: root.appending(path: "state"))
        return (inst, root)
    }

    let userSettings = """
    {
      "model": "opus",
      "hooks": {
        "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "~/bin/guard.sh" } ] } ]
      }
    }

    """

    @Test("Install keeps the user's own hooks and settings; uninstall restores the exact bytes")
    func roundTrip() throws {
        let (inst, root) = try sandbox()
        let url = root.appending(path: ".claude/settings.json")
        try Data(userSettings.utf8).write(to: url)
        let plan = try inst.planInstall(.claudeCode)
        #expect(plan.diff.contains("+ "))
        try inst.apply(plan, isInstall: true)
        let installed = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(installed["model"] as? String == "opus")
        let hooks = installed["hooks"] as! [String: Any]
        let pre = hooks["PreToolUse"] as! [[String: Any]]
        #expect(pre.count == 2, "user's guard.sh kept")
        let perm = (hooks["PermissionRequest"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]]
        #expect(perm[0]["timeout"] as? Int == 315, "longest decision timeout + 15, whatever the setting")
        #expect(perm[0]["command"] as? String == "/Users/me/.local/bin/pulsenotch-hook claude-code PermissionRequest")
        #expect(inst.isInstalled(.claudeCode))
        // Reinstall doesn't duplicate.
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        let again = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(((again["hooks"] as! [String: Any])["PreToolUse"] as! [Any]).count == 2)
        try inst.apply(try inst.planUninstall(.claudeCode), isInstall: false)
        #expect(try String(contentsOf: url, encoding: .utf8) == userSettings, "byte-identical")
        #expect(!inst.isInstalled(.claudeCode))
    }

    @Test("If the user edited the file after install, uninstall removes only our entries")
    func surgical() throws {
        let (inst, root) = try sandbox()
        let url = root.appending(path: ".claude/settings.json")
        try Data(userSettings.utf8).write(to: url)
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        var obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        obj["theme"] = "dark"
        try JSONSerialization.data(withJSONObject: obj).write(to: url)
        try inst.apply(try inst.planUninstall(.claudeCode), isInstall: false)
        let after = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        #expect(after["theme"] as? String == "dark")
        #expect(((after["hooks"] as! [String: Any])["PreToolUse"] as! [Any]).count == 1)
        #expect((after["hooks"] as! [String: Any])["Stop"] == nil)
    }

    @Test("No settings file before: uninstall deletes the file it created")
    func fresh() throws {
        let (inst, root) = try sandbox()
        let url = root.appending(path: ".claude/settings.json")
        try inst.apply(try inst.planInstall(.claudeCode), isInstall: true)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try inst.apply(try inst.planUninstall(.claudeCode), isInstall: false)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Copilot gets its own file; Codex SessionEnd stays within its 1 s cap; broken JSON is refused")
    func others() throws {
        let (inst, root) = try sandbox()
        try inst.apply(try inst.planInstall(.copilot), isInstall: true)
        let cp = try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: ".copilot/hooks/pulsenotch.json"))) as! [String: Any]
        #expect(cp["version"] as? Int == 1)
        let pr = ((cp["hooks"] as! [String: Any])["permissionRequest"] as! [[String: Any]])[0]
        #expect(pr["timeoutSec"] as? Int == 315)
        let codex = try JSONSerialization.jsonObject(with: inst.planInstall(.codex).after!) as! [String: Any]
        let end = (((codex["hooks"] as! [String: Any])["SessionEnd"] as! [[String: Any]])[0]["hooks"] as! [[String: Any]])[0]
        #expect(end["timeout"] as? Int == 1)
        try Data("{ not json".utf8).write(to: root.appending(path: ".claude/settings.json"))
        #expect(throws: HookInstaller.InstallError.self) { try inst.planInstall(.claudeCode) }
    }
}
