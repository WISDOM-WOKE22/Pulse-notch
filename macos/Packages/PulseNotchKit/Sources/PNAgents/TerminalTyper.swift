import AppKit
import Foundation
import PNCore
import PNProtocol

/// AGENTS.md §9 rung 4: type a reply into the agent's own terminal, then Return.
/// Off by default (Phase 3 flag). Never types while the target terminal is frontmost (the user may
/// be typing there), never into an unknown target, one line only. tmux needs no permission;
/// iTerm2 and Terminal.app use AppleScript (macOS asks for Automation once per app).
public enum TerminalTyper {
    public enum Target: Equatable, Sendable {
        case tmux(pane: String, socket: String?)
        case iTerm(sessionID: String)
        case terminal(tty: String)
    }

    public enum Outcome: Equatable, Sendable { case typed, unavailable, terminalFrontmost, failed }

    /// Pure: where a reply for this session can be typed, most reliable first.
    public static func target(for env: HookEnv) -> Target? {
        if let pane = env.tmuxPane, pane.hasPrefix("%"), pane.dropFirst().allSatisfy(\.isNumber) {
            return .tmux(pane: pane, socket: env.tmux)
        }
        if env.term == "iTerm.app", let sid = env.termSession {
            let uuid = sid.split(separator: ":").last.map(String.init) ?? sid
            if !uuid.isEmpty, uuid.allSatisfy({ $0.isHexDigit || $0 == "-" }) { return .iTerm(sessionID: uuid) }
        }
        if env.term == "Apple_Terminal", let tty = env.tty, tty.hasPrefix("/dev/ttys"), tty.dropFirst(9).allSatisfy(\.isNumber) {
            return .terminal(tty: tty)
        }
        return nil
    }

    /// Pure: one line, no control characters, ≤ 2 000 chars.
    public static func sanitize(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
        return String(flat.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(2000).map(Character.init))
            .trimmingCharacters(in: .whitespaces)
    }

    /// Pure: AppleScript string literal body.
    public static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    static let bundleIDs: [String: String] = ["Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2"]

    /// Is the app hosting this session frontmost (the user may be typing in it)?
    @MainActor static func terminalIsFrontmost(_ env: HookEnv) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        if let id = env.bundleID ?? env.term.flatMap({ bundleIDs[$0] }), front.bundleIdentifier == id { return true }
        if let pid = env.pid, SmartAlerting.appPID(for: pid) == front.processIdentifier { return true }
        return false
    }

    public static func type(_ text: String, env: HookEnv) async -> Outcome {
        let line = sanitize(text)
        guard !line.isEmpty, let target = target(for: env) else { return .unavailable }
        if await MainActor.run(body: { terminalIsFrontmost(env) }) { return .terminalFrontmost }
        return await Task.detached(priority: .userInitiated) { send(line, to: target) ? .typed : .failed }.value
    }

    static func send(_ line: String, to target: Target) -> Bool {
        switch target {
        case .tmux(let pane, let socket):
            guard let tmux = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/usr/bin/tmux"].first(where: FileManager.default.isExecutableFile(atPath:)) else { return false }
            var base: [String] = []
            if let socket, let path = socket.split(separator: ",").first { base = ["-S", String(path)] }
            // -l sends the text literally (no key-name parsing); Enter separately.
            return run(tmux, base + ["send-keys", "-t", pane, "-l", line])
                && run(tmux, base + ["send-keys", "-t", pane, "Enter"])
        case .iTerm(let sid):
            return appleScriptOnMain("""
            tell application "iTerm2"
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if unique id of s is "\(sid)" then
                      tell s to write text "\(appleScriptEscape(line))"
                      return true
                    end if
                  end repeat
                end repeat
              end repeat
            end tell
            return false
            """)
        case .terminal(let tty):
            return appleScriptOnMain("""
            tell application "Terminal"
              repeat with w in windows
                repeat with t in tabs of w
                  if tty of t is "\(tty)" then
                    do script "\(appleScriptEscape(line))" in t
                    return true
                  end if
                end repeat
              end repeat
            end tell
            return false
            """)
        }
    }

    private static func appleScriptOnMain(_ source: String) -> Bool {
        DispatchQueue.main.sync { MainActor.assumeIsolated { JumpToWindow.appleScript(source) } }
    }

    private static func run(_ path: String, _ args: [String]) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit() } catch { return false }
        return p.terminationStatus == 0
    }
}
