import Foundation

/// F15 one-click setup: the exact command each agent's own CLI uses to add the PulseNotch MCP
/// server. PulseNotch shows and copies them; it never edits an agent's MCP config itself.
public enum MCPInstall {
    public struct Recipe: Equatable, Sendable {
        public let agent: String
        public let text: String
        public let isCommand: Bool
    }

    static func quote(_ s: String) -> String {
        s.allSatisfy { $0.isLetter || $0.isNumber || "/._-~+".contains($0) } ? s : "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func recipes(serverPath: String) -> [Recipe] {
        let p = quote(serverPath)
        let json = """
        {
          "mcpServers": {
            "pulsenotch": { "command": "\(serverPath.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))" }
          }
        }
        """
        return [
            Recipe(agent: "Claude Code", text: "claude mcp add --scope user pulsenotch -- \(p)", isCommand: true),
            Recipe(agent: "Codex CLI", text: "codex mcp add pulsenotch -- \(p)", isCommand: true),
            Recipe(agent: "Gemini CLI", text: "gemini mcp add --scope user pulsenotch \(p)", isCommand: true),
            Recipe(agent: "Other MCP clients (JSON config)", text: json, isCommand: false),
        ]
    }

    /// The setup text shown in the sheet and copied as one block.
    public static func sheet(serverPath: String, shellInit: String) -> String {
        var lines = ["# Report progress from any agent through MCP (tools: pulsenotch_status, pulsenotch_step, pulsenotch_ask).",
                     "# Run the line for your agent in a terminal. Nothing here can approve a permission request.", ""]
        for r in recipes(serverPath: serverPath) {
            lines.append("# \(r.agent)")
            lines.append(r.text)
            lines.append("")
        }
        lines.append("# Long shell commands in the notch (no `pn run` needed): add this line to ~/.zshrc")
        lines.append(shellInit)
        return lines.joined(separator: "\n")
    }
}
