import AppKit
import Foundation
import PNCore
import PNProtocol

/// AGENTS.md §13: bring the session's terminal tab or editor window to the front.
@MainActor
public enum JumpToWindow {
    public enum Result: Equatable, Sendable { case tmux, iTerm, terminal, editor, app(String), failed }

    @discardableResult
    public static func jump(env: HookEnv, cwd: String?) -> Result {
        if let pane = env.tmuxPane, tmuxSelect(pane: pane, socket: env.tmux) {
            activateTerminal(env)
            return .tmux
        }
        if env.term == "iTerm.app", let sid = env.termSession, iTermSelect(sessionID: sid) { return .iTerm }
        if env.term == "Apple_Terminal", let tty = env.tty, terminalSelect(tty: tty) { return .terminal }
        if let id = editorBundleID(env), let cwd, openInEditor(bundleID: id, folder: cwd) { return .editor }
        if let name = activateAncestorApp(pid: env.pid) { return .app(name) }
        if activateTerminal(env) { return .app(env.term ?? "terminal") }
        return .failed
    }

    // MARK: tmux

    static func tmuxSelect(pane: String, socket: String?) -> Bool {
        guard let tmux = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"].first(where: FileManager.default.isExecutableFile(atPath:)) else { return false }
        var base: [String] = []
        if let socket, let path = socket.split(separator: ",").first { base = ["-S", String(path)] }
        return run(tmux, base + ["select-window", "-t", pane]) && run(tmux, base + ["select-pane", "-t", pane])
    }

    // MARK: iTerm2 / Terminal (Automation permission, asked by macOS on first use)

    static func iTermSelect(sessionID: String) -> Bool {
        let uuid = sessionID.split(separator: ":").last.map(String.init) ?? sessionID
        guard uuid.allSatisfy({ $0.isHexDigit || $0 == "-" }) else { return false }
        return appleScript("""
        tell application "iTerm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if unique id of s is "\(uuid)" then
                  select w
                  select t
                  select s
                  activate
                  return true
                end if
              end repeat
            end repeat
          end repeat
        end tell
        return false
        """)
    }

    static func terminalSelect(tty: String) -> Bool {
        guard tty.hasPrefix("/dev/ttys"), tty.dropFirst(9).allSatisfy(\.isNumber) else { return false }
        return appleScript("""
        tell application "Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(tty)" then
                set selected of t to true
                set index of w to 1
                activate
                return true
              end if
            end repeat
          end repeat
        end tell
        return false
        """)
    }

    // MARK: Editors

    static func editorBundleID(_ env: HookEnv) -> String? {
        if let b = env.bundleID, ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf"].contains(b) { return b }
        if env.term == "vscode" { return env.bundleID ?? "com.microsoft.VSCode" }
        return nil
    }

    static func openInEditor(bundleID: String, folder: String) -> Bool {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: app, configuration: cfg)
        return true
    }

    // MARK: Fallbacks

    @discardableResult
    static func activateTerminal(_ env: HookEnv) -> Bool {
        let ids: [String: String] = ["Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2", "ghostty": "com.mitchellh.ghostty",
                                     "WezTerm": "com.github.wez.wezterm", "WarpTerminal": "dev.warp.Warp-Stable", "vscode": "com.microsoft.VSCode"]
        let bundle = env.bundleID ?? env.term.flatMap { ids[$0] }
        guard let bundle, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first else { return false }
        return app.activate()
    }

    /// Walks parent processes to the first GUI app.
    static func activateAncestorApp(pid: Int32?) -> String? {
        var current = pid
        for _ in 0..<12 {
            guard let p = current, p > 1 else { return nil }
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular {
                app.activate()
                return app.localizedName
            }
            current = parent(of: p)
        }
        return nil
    }

    static func parent(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    static func appleScript(_ source: String) -> Bool {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { Log.core.info("Jump AppleScript failed: \(error, privacy: .public)") }
        return result?.booleanValue ?? false
    }

    static func run(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit() } catch { return false }
        return p.terminationStatus == 0
    }
}
