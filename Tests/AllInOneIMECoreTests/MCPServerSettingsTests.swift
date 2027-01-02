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

    #if !os(Windows)
    @Test func toolsThatCannotBeSavedAreNotSaidToBeListed() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#), (late, go) = AsyncStream.makeStream(of: Void.self)
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in [Self.server("github")] },
            list: { _ in
                for await _ in late { break }
                return [MCPTool(name: "search", readOnly: true)]
            })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.github", .bool(true)) == nil)
        let folder = rig.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        go.finish()
        try await wait { rig.field("ai.mcp")?.items?.first?.detail?.hasPrefix("Couldn't save: ") == true }
        #expect(rig.field("ai.mcp")?.items?.first?.detail?.hasPrefix("Couldn't save: ") == true)
        #expect(try rig.config().sessionMCP == ["codex": ["github": []]])
    }
    #endif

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
        try await Task.sleep(for: .milliseconds(100))
        #expect(try rig.config().sessionMCP.isEmpty && rig.field("ai.mcp")?.items?.first?.detail == "Check it to list its tools")
    }

    @Test func theAnswerOfTheLastCheckCountsEvenWhenAnEarlierOneComesLater() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (asked, (late, go)) = (Locked(initialState: 0), AsyncStream.makeStream(of: Void.self))
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in [Self.server("slow")] },
            list: { _ in
                let turn = asked.withLock { count in
                    count += 1
                    return count
                }
                if turn == 1 { for await _ in late { break } }
                return [MCPTool(name: turn == 1 ? "old" : "new", readOnly: true)]
            })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.slow", .bool(true)) == nil)
        try await wait { asked.withLock { $0 } == 1 }
        #expect(rig.set("ai.mcp.slow", .bool(false)) == nil && rig.set("ai.mcp.slow", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["codex"]?["slow"]) == ["new"] }
        go.yield()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try rig.config().sessionMCP["codex"]?["slow"] == ["new"])
    }

    @Test func aServerDefinedAnewListsItsToolsAnew() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (command, time) = (Locked(initialState: "one"), Locked(initialState: Date(timeIntervalSince1970: 0)))
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in [MCPServer(name: "tools", transport: .stdio(command: command.withLock { $0 }, args: [], env: [:]))] },
            list: { server in
                guard case let .stdio(command, _, _) = server.transport else { return [] }
                return [MCPTool(name: command, readOnly: true)]
            }, now: { time.withLock { $0 } })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.tools", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["codex"]?["tools"]) == ["one"] }
        command.withLock { $0 = "two" }
        time.withLock { $0 += 60 }
        try await wait { _ = rig.field("ai.mcp"); return (try? rig.config().sessionMCP["codex"]?["tools"]) == ["two"] }
        #expect(try rig.config().sessionMCP["codex"]?["tools"] == ["two"])
    }

    @Test(arguments: [true, false])
    func aServerDefinedAnewThatCannotBeListedKeepsNoTools(_ comesBack: Bool) async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (command, time) = (Locked<String?>(initialState: "one"), Locked(initialState: Date(timeIntervalSince1970: 0)))
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in command.withLock { $0 }.map { [MCPServer(name: "tools", transport: .stdio(command: $0, args: [], env: [:]))] } ?? [] },
            list: { server in
                guard case .stdio("one", _, _) = server.transport else { throw MCPToolListError.failed }
                return [MCPTool(name: "read", readOnly: true)]
            }, now: { time.withLock { $0 } })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.tools", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["codex"]?["tools"]) == ["read"] }
        if comesBack {
            command.withLock { $0 = nil }
            time.withLock { $0 += 60 }
            try await wait { rig.field("ai.mcp")?.items == nil }
            #expect(try rig.config().sessionMCP["codex"]?["tools"] == [])
        }
        command.withLock { $0 = "two" }
        time.withLock { $0 += 60 }
        try await wait { rig.field("ai.mcp")?.items?.first?.detail == "Couldn't list its tools" }
        #expect(try rig.config().sessionMCP["codex"]?["tools"] == [])
    }

    @Test func aServerThatComesBackListsItsToolsAnew() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (tool, time) = (Locked<String?>(initialState: "one"), Locked(initialState: Date(timeIntervalSince1970: 0)))
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in tool.withLock { $0 } == nil ? [] : [Self.server("tools")] },
            list: { _ in [MCPTool(name: tool.withLock { $0 } ?? "", readOnly: true)] }, now: { time.withLock { $0 } })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.tools", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["codex"]?["tools"]) == ["one"] }
        tool.withLock { $0 = nil }
        time.withLock { $0 += 60 }
        try await wait { rig.field("ai.mcp")?.items == nil }
        tool.withLock { $0 = "two" }
        time.withLock { $0 += 60 }
        try await wait { _ = rig.field("ai.mcp"); return (try? rig.config().sessionMCP["codex"]?["tools"]) == ["two"] }
        #expect(try rig.config().sessionMCP["codex"]?["tools"] == ["two"])
        try await wait { rig.field("ai.mcp")?.items?.first?.detail == "1 read-only tools (of 1)" }
        #expect(rig.field("ai.mcp")?.items?.first?.detail == "1 read-only tools (of 1)")
    }

    @Test func aServerTurnedOffWhileTheyAreLookedForListsNothing() async throws {
        let rig = try SettingsRig(#""questionBackend": "codexSession""#)
        let (command, time) = (Locked(initialState: "one"), Locked(initialState: Date(timeIntervalSince1970: 0)))
        let (looking, go, listed) = (Locked(initialState: false), DispatchSemaphore(value: 0), Locked<[String]>(initialState: []))
        rig.service.mcpServers = MCPServerSettings(
            found: { _ in
                let name = command.withLock { $0 }
                if name == "two" {
                    looking.withLock { $0 = true }
                    go.wait()
                }
                return [MCPServer(name: "tools", transport: .stdio(command: name, args: [], env: [:]))]
            },
            list: { server in
                guard case let .stdio(command, _, _) = server.transport else { return [] }
                listed.withLock { $0.append(command) }
                return [MCPTool(name: command, readOnly: true)]
            }, now: { time.withLock { $0 } })
        try await wait { rig.field("ai.mcp")?.items != nil }
        #expect(rig.set("ai.mcp.tools", .bool(true)) == nil)
        try await wait { (try? rig.config().sessionMCP["codex"]?["tools"]) == ["one"] }
        command.withLock { $0 = "two" }
        time.withLock { $0 += 60 }
        try await wait { _ = rig.field("ai.mcp"); return looking.withLock { $0 } }
        #expect(rig.set("ai.mcp.tools", .bool(false)) == nil)
        go.signal()
        try await Task.sleep(for: .milliseconds(200))
        #expect(listed.withLock { $0 } == ["one"])
        #expect(try rig.config().sessionMCP.isEmpty && rig.field("ai.mcp")?.items?.first?.detail == "Check it to list its tools")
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
