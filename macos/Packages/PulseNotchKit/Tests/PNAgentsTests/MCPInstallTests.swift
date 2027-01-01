import Foundation
import Testing
@testable import PNAgents

@Suite("MCP one-click setup")
struct MCPInstallTests {
    @Test("Commands quote paths with spaces; JSON stays valid")
    func recipes() throws {
        let r = MCPInstall.recipes(serverPath: "/Applications/Pulse Notch.app/Contents/Helpers/pulsenotch-mcp")
        #expect(r[0].text == "claude mcp add --scope user pulsenotch -- '/Applications/Pulse Notch.app/Contents/Helpers/pulsenotch-mcp'")
        #expect(r.allSatisfy { !$0.text.contains("approve") })
        let json = try #require(r.last?.text.data(using: .utf8))
        let obj = try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(((obj["mcpServers"] as? [String: Any])?["pulsenotch"] as? [String: Any])?["command"] as? String
                == "/Applications/Pulse Notch.app/Contents/Helpers/pulsenotch-mcp")
        #expect(MCPInstall.quote("/a/b-c") == "/a/b-c")
        #expect(MCPInstall.quote("it's") == #"'it'\''s'"#)
    }
}
