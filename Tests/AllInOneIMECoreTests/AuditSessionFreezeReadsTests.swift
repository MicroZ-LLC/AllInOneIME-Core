import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AuditSessionFreezeReadsTests {
    let folder = TestScratch.temporary("audit-session-reads-\(UUID().uuidString)")

    #if !os(Windows)
    @Test func listingAServerThatStopsReadingTimesOutAndEndsIt() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pids = folder.appendingPathComponent("pids")
        let page = folder.appendingPathComponent("page")
        let cursor = String(repeating: "c", count: 256 * 1024)
        try Data((#"{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"look","annotations":{"readOnlyHint":true}}],"#
                  + #""nextCursor":"\#(cursor)"}}"# + "\n").utf8).write(to: page)
        let server = try AuditChild.script(in: folder, "server.sh", """
            echo $$ >> '\(pids.path)'
            read -r line
            echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-06-18","capabilities":{},"serverInfo":{"name":"stuck","version":"1"}}}'
            read -r line
            read -r line
            cat '\(page.path)'
            exec /bin/sleep 30
            """)
        defer { AuditChild.endAll(listedIn: pids) }
        let mcp = MCPServer(name: "stuck", transport: .stdio(command: "/bin/sh", args: [server.path], env: [:]))
        let outcome = Locked<Result<[MCPTool], Error>?>(initialState: nil)
        Task.detached {
            do {
                let tools = try await MCPToolList.list(mcp, processes: FoundationProcessLauncher(), timeout: .seconds(1))
                outcome.withLock { $0 = .success(tools) }
            } catch {
                outcome.withLock { $0 = .failure(error) }
            }
        }
        let returned = await Timing.eventually(within: 15) { outcome.withLock { $0 } != nil }
        #expect(returned, "list(timeout: 1 s) hasn't returned after 15 s: it waits for a write the server never reads")
        if returned {
            guard case let .failure(error)? = outcome.withLock({ $0 }) else {
                Issue.record("listed tools from a server that never finished its list")
                return
            }
            #expect(error as? MCPToolListError == .timedOut, "\(error)")
        }
        let pid = try #require(AuditChild.pids(in: pids).first, "the server never started")
        #expect(await Timing.eventually(within: 10) { !AuditChild.running(pid) }, "the server is left running")
    }
    #endif

    func replyLine(_ text: String) -> String {
        #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"\#(text)"}]}}"#
    }

    func transcript() throws -> (root: URL, file: URL) {
        let root = folder.appendingPathComponent("projects")
        let project = root.appendingPathComponent(ClaudeAgents.projectFolder(for: "/Users/me"))
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        return (root, project.appendingPathComponent("abc-123.jsonl"))
    }

    @Test func aDoneTasksLastReplyIsReadFromTheEndOfALongTranscript() throws {
        let (root, file) = try transcript()
        defer { try? FileManager.default.removeItem(at: folder) }
        FileManager.default.createFile(atPath: file.path, contents: nil)
        let handle = try FileHandle(forWritingTo: file)
        try handle.truncate(atOffset: 256 << 20)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(("\n" + replyLine("Done: the tests pass.") + "\n").utf8))
        try handle.close()
        let (reply, seconds) = Timing.cpuSeconds { ClaudeAgents.lastReply(sessionId: "abc-123", cwd: "/Users/me", root: root) }
        #expect(reply == "Done: the tests pass.")
        #expect(seconds < 0.1, "reading the last reply of a 256 MB transcript took \(seconds) s of CPU: the whole file was read")
    }

    @Test func aDoneTasksLastReplyIsFoundWhateverIsFarBeforeIt() throws {
        let (root, file) = try transcript()
        let tool = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}"#
        var data = Data(#"{"type":"user","message":{"content":"caf"#.utf8) + Data([0xC3]) + Data("\"}}\n".utf8)
        data += Data(String(repeating: tool + "\n", count: 12_000).utf8)
        data += Data((replyLine("Fixed it.") + "\n").utf8)
        try data.write(to: file)
        #expect(data.count > 1 << 20)
        #expect(ClaudeAgents.lastReply(sessionId: "abc-123", cwd: "/Users/me", root: root) == "Fixed it.")
    }
}
