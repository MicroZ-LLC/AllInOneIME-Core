import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct MCPServerSettingsTests {
    private static func server(_ name: String) -> MCPServer { MCPServer(name: name, transport: .stdio(command: name, args: [], env: [:])) }

    private func wait(_ until: () -> Bool) async throws {
        for _ in 0..<500 where !until() { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aCheckedServerKeepsOnlyItsReadOnlyTools() async throws {
        let rig = try SettingsRig(#""questionBackend": "claudeSession""#)
        #expect(rig.field("ai.mcp") == nil, "no host that looks for servers")
        rig.service.mcpServers = MCPServerSettings(
            found: { $0 == .claude ? [Self.server("github"), Self.server("old")] : [] },
            list: { server in
                guard server.name == "github" else { throw MCPToolListError.signInNeeded }
                return [MCPTool(name: "search", readOnly: true), MCPTool(name: "push", readOnly: false)]
            })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.field("ai.mcp")?.items?.map(\.title) == ["github", "old"])
        #expect(rig.field("ai.mcp")?.items?.first?.detail == "Check it to list its tools")
        #expect(rig.set("ai.mcp.github", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["claude"]?["github"]) == ["search"] }
        #expect(try rig.config().sessionMCP == ["claude": ["github": ["search"]]])
        try await wait { rig.field("ai.mcp")?.items?.first?.detail == "1 read-only tools (of 2)" }
        #expect(rig.field("ai.mcp")?.items?.first?.detail == "1 read-only tools (of 2)")
        #expect(rig.set("ai.mcp.old", .bool(true)) == nil)
        try await wait { rig.field("ai.mcp")?.items?.last?.detail == "It needs a sign-in: such servers aren't supported yet" }
        #expect(rig.field("ai.mcp")?.items?.last?.detail == "It needs a sign-in: such servers aren't supported yet")
        #expect(rig.set("ai.mcp.github", .bool(false)) == nil && rig.set("ai.mcp.old", .bool(false)) == nil)
        #expect(try rig.config().sessionMCP.isEmpty)
    }

    @Test func aTurnedOffServerStaysOffWhenItsToolsComeLate() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (late, go) = AsyncStream.makeStream(of: Void.self)
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in [Self.server("slow")] },
            list: { _ in
                for await _ in late { break }
                return [MCPTool(name: "read", readOnly: true)]
            })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.slow", .bool(true)) == nil && rig.set("ai.mcp.slow", .bool(false)) == nil)
        go.yield()
        try await wait { rig.field("ai.mcp")?.items?.first?.detail == "1 read-only tools (of 1)" }
        #expect(try rig.config().sessionMCP.isEmpty)
    }

    @Test func noneAndUnsupportedAreSaid() async throws {
        let none = try SettingsRig(#""questionBackend": "kiroSession""#)
        none.service.mcpServers = MCPServerSettings(found: { _ in [] })
        try await wait { none.field("ai.mcp")?.status?.hasPrefix("No MCP") == true }
        #expect(none.field("ai.mcp")?.status == "No MCP servers in Kiro CLI's settings.")
        let never = try SettingsRig(#""questionBackend": "antigravitySession""#)
        never.service.mcpServers = MCPServerSettings(found: { _ in [] })
        #expect(never.field("ai.mcp")?.status?.contains("can't use MCP servers yet") == true)
    }

    @Test func theCLIsTheHostHasAreOfferedOnWindows() throws {
        let rig = try SettingsRig("")
        #expect(!rig.offered("provider").contains("kiroSession"))
        rig.service.sessionAvailability = { [.claude: .ready, .codex: .ready, .kiro: .ready, .antigravity: .ready] }
        #expect(rig.offered("provider").contains("kiroSession") && rig.offered("provider").contains("antigravitySession"))
    }

    @Test func antigravitysGateOnWindowsRunsInEveryShell() {
        let hooks = AntigravityBackend.hooks(in: URL(fileURLWithPath: "/x/My Data"), gate: .windows)
        #expect(
            hooks.contains(
                #"powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"/x/My Data/.agents/allinoneime-web-only.ps1\""#)
        )
        #expect((try? JSONSerialization.jsonObject(with: Data(hooks.utf8))) != nil)
        #expect(AntigravityGate.windows.content.contains("$env:ALLINONEIME_SESSION -eq 'antigravity-offline'"))
    }
}
