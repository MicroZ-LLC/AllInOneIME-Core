import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Quality079SessionMCPLockAcceptanceTests {
    let folder = TestScratch.temporary("aio-q079-mcp-lock-\(UUID().uuidString)", isDirectory: true)

    static let key = "q079-FAKE-MCP-TOKEN-not-a-real-one"
    static let server = SessionMCP([.init(server: MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [],
                                                                                            env: ["TOKEN": key])),
                                          tools: ["search"])])
    static let program = URL(fileURLWithPath: "/opt/agents/claude")

    var mcpFile: URL { folder.appendingPathComponent(ClaudeSession.mcpFile) }

    static func holdsTheKey(_ url: URL) -> Bool {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self).contains(key) } ?? false
    }

    func session(_ hold: AuditHold, platform: AuditQuietPlatform) -> ClaudeSessionManager {
        let launcher = ProcessClaudeSessionLauncher(processes: platform, executable: { Self.program }, environment: { [:] })
        return ClaudeSessionManager(backend: Q079HeldMCPBackend(hold: hold), launcher: launcher,
                                    store: ClaudeSessionStore(directory: folder, files: []), answerClock: ManualClock(),
                                    userSettings: { nil }, mcp: { Self.server })
    }

    @Test func settingsAndStopDontWaitWhileAStartMakesItsMCPServersFiles() async throws {
        let hold = AuditHold()
        let platform = AuditQuietPlatform()
        let session = session(hold, platform: platform)
        defer {
            hold.open()
            Thread.detachNewThread { session.stop() }
        }
        let warming = AuditCall { session.prewarm() }
        try #require(await Timing.eventually(within: 10) { hold.entered }, "the start never made the MCP servers' files")
        let settings = AuditCall { _ = session.availability }
        #expect(await settings.returned(within: 3), "reading availability waits while the start makes the MCP servers' files")
        let stop = AuditCall { session.stop() }
        #expect(await stop.returned(within: 3), "stop() waits while the start makes the MCP servers' files")
        hold.open()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await Timing.eventually(within: 10) { !session.isRunning && platform.allEnded },
                "the process stopped while it started is left running")
    }

    @Test func theMCPServersFileIsWrittenWhileTheStateLockIsHeldElsewhere() async throws {
        let hold = AuditHold()
        let platform = AuditQuietPlatform()
        let session = session(hold, platform: platform)
        let lock = try #require(Self.stateLock(of: session),
                                "setup: ClaudeSessionManager's `state` (a Locked, its NSLock `lock`) isn't where this test reaches it")
        let holder = Q079LockHolder(lock)
        defer {
            hold.open()
            holder.release()
            Thread.detachNewThread { session.stop() }
        }
        let warming = AuditCall { session.prewarm() }
        try #require(await Timing.eventually(within: 10) { hold.entered }, "the start never made the MCP servers' files")
        holder.take()
        try #require(await Timing.eventually(within: 10) { holder.taken != nil }, "the test's thread never tried the lock")
        try #require(holder.taken == true, "the state lock is held while the start makes the MCP servers' files (3 s)")
        hold.open()
        let written = await Timing.eventually(within: 10) { Self.holdsTheKey(mcpFile) }
        #expect(written, "the MCP servers' file isn't written while the state lock is held elsewhere: its write waits for the lock")
        holder.release()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await Timing.eventually(within: 10) { session.isRunning }, "no process was started once the lock was let go")
    }

    static func stateLock(of session: ClaudeSessionManager) -> NSLock? {
        guard let state = Mirror(reflecting: session).children.first(where: { $0.label == "state" })?.value else { return nil }
        return Mirror(reflecting: state).children.first(where: { $0.label == "lock" })?.value as? NSLock
    }

    @Test func aStartGivenUpByAStopLeavesNoMCPServersFileBehind() async throws {
        let fake = FakeClaude()
        let (before, after) = (AuditHold(), AuditHold())
        let reads = Locked(initialState: 0)
        let session = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder, files: []),
                                           answerClock: ManualClock(), userSettings: { nil }, mcp: {
            let read = reads.withLock { reads -> Int in
                reads += 1
                return reads
            }
            if read == 1 {
                before.pass(if: true)
                return Self.server
            }
            after.pass(if: true)
            return .none
        })
        let stream = Locked<AsyncThrowingStream<String, Error>?>(initialState: nil)
        defer {
            before.open()
            after.open()
            Thread.detachNewThread { session.stop() }
        }
        let warming = AuditCall { session.prewarm() }
        try #require(await Timing.eventually(within: 10) { before.entered }, "the prewarm's start never read the MCP servers")
        let stop = AuditCall { session.stop() }
        try #require(await stop.returned(within: 5), "stop() waits for the prewarm's start")
        let asking = AuditCall { stream.withLock { $0 = session.ask("q", in: nil) } }
        try #require(await Timing.eventually(within: 10) { after.entered }, "the question's start never read the MCP servers")
        after.open()
        try #require(await Timing.eventually(within: 10) { fake.processes.contains { $0.messages == ["q"] } },
                     "no process was started for the question")
        before.open()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await asking.returned(within: 10), "the question was never asked")
        let holding = (FileManager.default.subpaths(atPath: folder.path) ?? [])
            .filter { Self.holdsTheKey(folder.appendingPathComponent($0)) }
        #expect(holding.isEmpty, "the unchecked server's token is on disk after the start given up went on: \(holding)")
        let withServer = fake.processes.filter { $0.arguments.contains("--mcp-config") }
        #expect(withServer.isEmpty, "\(withServer.count) process(es) started with the unchecked server")
    }
}

struct Q079HeldMCPBackend: SessionBackend {
    let base = ClaudeCodeBackend()
    let hold: AuditHold
    private let held = Locked(initialState: false)

    init(hold: AuditHold) {
        self.hold = hold
    }

    func mcpFiles(_ mcp: SessionMCP) -> [SessionFile] {
        let first = !mcp.isEmpty && held.withLock { held -> Bool in
            defer { held = true }
            return !held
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

final class Q079LockHolder: Sendable {
    private let state = Locked(initialState: (take: false, taken: Bool?.none, release: false))

    init(_ lock: NSLock) {
        let state = state
        Thread.detachNewThread {
            let start = Date()
            while !state.withLock({ $0.take || $0.release }), Date().timeIntervalSince(start) < 20 {
                Thread.sleep(forTimeInterval: 0.005)
            }
            guard state.withLock({ !$0.release }) else { return }
            let got = lock.lock(before: Date(timeIntervalSinceNow: 3))
            state.withLock { $0.taken = got }
            guard got else { return }
            let held = Date()
            while !state.withLock({ $0.release }), Date().timeIntervalSince(held) < 20 { Thread.sleep(forTimeInterval: 0.005) }
            lock.unlock()
        }
    }

    var taken: Bool? { state.withLock { $0.taken } }

    func take() { state.withLock { $0.take = true } }

    func release() { state.withLock { $0.release = true } }
}
