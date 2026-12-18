import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 4 (at 4c83697), finding "A superseded launch can remove the active session's MCP
/// file" (ClaudeSessionManager.swift:1339): a start reads what it needs and writes the MCP servers' files with the
/// session's lock let go (`launch`, `launchInputs`, `ClaudeSessionStore.writeMCP(_:while:)`), and gives up only when a
/// `stop` came meanwhile. Each answer given to a request still waiting for its process asks for a start (`pump` →
/// `.launch`), so two answers queued behind a restricted question (web tools kept to what the user typed: no MCP
/// servers, their files removed) make two starts for the same question. One stalls before its write; the other starts
/// the process, the question is answered, and the next question (open web, an MCP server checked) starts its own
/// process with the server's file. No stop came, so the stalled start, going on, writes its files (none: the server's
/// file removed) under the running process. Kiro reads that file before each question (`SessionDriver.refusal`) and
/// refuses the session; any agent's process started again (a retry) finds it gone.
///
/// Decided (the review's): a start that another start superseded (the process it was for was started by another, or
/// it would start none) writes nothing: the files of a running process are those its own start wrote, there until
/// another start or a stop. The stall is the making of the files' content (`SessionBackend.mcpFiles`, a backend of the
/// test's: Claude Code's but for that hold), the last step before the write, so a start that looks whether it is still
/// current before that and writes after it isn't taken for one that looks as it writes.
struct Quality079SupersededLaunchAcceptanceTests {
    let folder = TestScratch.temporary("aio-q079-superseded-\(UUID().uuidString)", isDirectory: true)

    typealias MCPLock = Quality079SessionMCPLockAcceptanceTests

    /// The path a process was started with for its MCP servers (`--mcp-config`), nil: none.
    static func mcpConfig(_ process: FakeClaude.Process) -> URL? {
        guard let flag = process.arguments.firstIndex(of: "--mcp-config"), flag + 1 < process.arguments.count else { return nil }
        return URL(fileURLWithPath: process.arguments[flag + 1])
    }

    /// A restricted question (no web: a writing task's own conversation) is answered twice over: the first answer's start
    /// stalls as it makes its MCP servers' files (none), the second's (not waiting for it, as today) starts the process
    /// and the question goes to it. It is answered; the next question, of a conversation with open web tools, starts a
    /// process of its own with the MCP server checked (its file holding the server's token). Then the stalled start goes
    /// on, and returns. After it: the file that process was started with still holds the server, the process runs, and
    /// no other process was started. (Fails today: the stalled start, never stopped, removes the file under the running
    /// process.)
    @Test func aStartSupersededByAnotherNeverRemovesTheRunningProcesssMCPServersFile() async throws {
        let fake = FakeClaude()
        let hold = AuditHold()
        let session = ClaudeSessionManager(backend: Q079GatedMCPBackend(hold: hold), launcher: fake,
                                           store: ClaudeSessionStore(directory: folder, files: []), answerClock: ManualClock(),
                                           userSettings: { nil }, mcp: { MCPLock.server })
        let streams = Locked<[AsyncThrowingStream<SessionReply, Error>]>(initialState: [])
        defer {
            hold.open()
            Thread.detachNewThread { session.stop() }
        }
        let restricted = session.request(QuestionConversation(web: .only([])))
        let open = session.request(QuestionConversation(web: .open))

        // Each stream kept (one let go of ends its turn), made outside the lock that keeps them: the first call stalls.
        let first = AuditCall {
            let stream = restricted.answer("q1")
            streams.withLock { $0.append(stream) }
        }
        try #require(await Timing.eventually(within: 10) { hold.entered }, "the first answer's start never made its MCP servers' files")
        let second = AuditCall {
            let stream = open.answer("q2")
            streams.withLock { $0.append(stream) }
        }
        #expect(await second.returned(within: 10), "the second answer waits for the stalled start")
        try #require(await Timing.eventually(within: 10) { fake.processes.first?.messages == ["q1"] },
                     "the restricted question never went to a process (\(fake.processes.map(\.messages)))")
        let restrictedProcess = try #require(fake.processes.first)

        // The restricted question answered; the next one, open, starts a process of its own with the MCP server.
        restrictedProcess.started()
        restrictedProcess.done("a1")
        try #require(await Timing.eventually(within: 10) { fake.processes.count == 2 && fake.processes[1].messages == ["q2"] },
                     "the open question never went to a process of its own (\(fake.processes.map(\.messages)))")
        let running = fake.processes[1]
        let config = try #require(Self.mcpConfig(running), "setup: the open question's process has no MCP servers' file")
        try #require(MCPLock.holdsTheKey(config), "setup: the open question's MCP servers' file doesn't hold the server")

        hold.open()
        try #require(await first.returned(within: 10), "the stalled start never returned")

        let kept = MCPLock.holdsTheKey(config), now = (try? String(contentsOf: config, encoding: .utf8)) ?? "<none>"
        #expect(kept, "the running process's MCP servers' file, after the superseded start went on: \(now)")
        #expect(running.isRunning, "the open question's process ended")
        #expect(fake.processes.count == 2, "\(fake.processes.count) processes were started")
        withExtendedLifetime((restricted, open, streams)) {}
    }
}

/// Claude Code's backend, but for its making of the MCP servers' files (`mcpFiles`), which waits for `hold` the first
/// time it is asked (whatever the servers: none too).
struct Q079GatedMCPBackend: SessionBackend {
    let base = ClaudeCodeBackend()
    let hold: AuditHold
    private let asked = Locked(initialState: false)

    init(hold: AuditHold) {
        self.hold = hold
    }

    func mcpFiles(_ mcp: SessionMCP) -> [SessionFile] {
        let first = asked.withLock { asked -> Bool in
            defer { asked = true }
            return !asked
        }
        hold.pass(if: first)
        return base.mcpFiles(mcp)
    }

    var agent: SessionAgent { base.agent }
    var directory: URL { base.directory }
    var files: [SessionFile] { base.files }
    var usesProviderSettings: Bool { base.usesProviderSettings }
    var retryTogglesResume: Bool { base.retryTogglesResume }
    var environment: [String: String] { base.environment }
    var availabilityInput: [Data] { base.availabilityInput }

    func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String] {
        base.arguments(sessionID: sessionID, resume: resume, settings: settings, web: web)
    }

    func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb, mcp: SessionMCP, directory: URL) -> [String] {
        base.arguments(sessionID: sessionID, resume: resume, settings: settings, web: web, mcp: mcp, directory: directory)
    }

    func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver {
        base.driver(sessionID: sessionID, agentSessionID: agentSessionID, resume: resume, directory: directory, web: web)
    }

    func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb,
                mcp: SessionMCP) -> any SessionDriver {
        base.driver(sessionID: sessionID, agentSessionID: agentSessionID, resume: resume, directory: directory, web: web, mcp: mcp)
    }

    func effective(_ web: SessionWeb) -> SessionWeb? { base.effective(web) }
    func environment(for web: SessionWeb) -> [String: String] { base.environment(for: web) }
    func signedIn(environment: [String: String], home: URL) -> Bool? { base.signedIn(environment: environment, home: home) }
    func availabilityArguments(settings: URL?) -> [String] { base.availabilityArguments(settings: settings) }
    func signedIn(line: Data) -> Bool? { base.signedIn(line: line) }
    func signedIn(status: Int32, output: Data) -> Bool? { base.signedIn(status: status, output: output) }

    func terminalArguments(program: String, sessionID: String, agentSessionID: String?, resume: Bool, followUp: Bool) -> [String] {
        base.terminalArguments(program: program, sessionID: sessionID, agentSessionID: agentSessionID, resume: resume,
                               followUp: followUp)
    }
}
