import Testing
import PNProtocol
@testable import PNAgents

@Suite("Reply rung 4: terminal typing")
struct TerminalTyperTests {
    @Test("Target: tmux pane first, then iTerm2 session, then Terminal tty; nothing for unknown")
    func targets() {
        #expect(TerminalTyper.target(for: HookEnv(term: "iTerm.app", termSession: "w0t1p0:ABCD-12", tmux: "/tmp/tmux-501/default,1,0", tmuxPane: "%3"))
                == .tmux(pane: "%3", socket: "/tmp/tmux-501/default,1,0"))
        #expect(TerminalTyper.target(for: HookEnv(term: "iTerm.app", termSession: "w0t1p0:ABCD-12")) == .iTerm(sessionID: "ABCD-12"))
        #expect(TerminalTyper.target(for: HookEnv(tty: "/dev/ttys004", term: "Apple_Terminal")) == .terminal(tty: "/dev/ttys004"))
        #expect(TerminalTyper.target(for: HookEnv(term: "ghostty")) == nil)
        #expect(TerminalTyper.target(for: HookEnv(tmuxPane: "%3; rm -rf /")) == nil, "malformed pane id")
        #expect(TerminalTyper.target(for: HookEnv(term: "iTerm.app", termSession: "x\" & do shell script \"y")) == nil)
        #expect(TerminalTyper.target(for: HookEnv(tty: "/dev/ttys004; x", term: "Apple_Terminal")) == nil)
    }

    @Test("One line, no control characters, AppleScript-escaped")
    func sanitize() {
        #expect(TerminalTyper.sanitize("yes\nplease\u{1B}[2J ") == "yes please[2J")
        #expect(TerminalTyper.appleScriptEscape(#"say "hi" \ bye"#) == #"say \"hi\" \\ bye"#)
        #expect(TerminalTyper.sanitize(String(repeating: "a", count: 5000)).count == 2000)
    }
}
