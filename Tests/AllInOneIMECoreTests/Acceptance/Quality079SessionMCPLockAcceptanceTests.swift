import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// PR #17's independent review, round 3, finding "MCP writes flush to disk while holding the session lock"
/// (SessionMCP.swift:357): a start of the session's process (`ClaudeSessionManager.start`) writes the MCP servers' files
/// (`ClaudeSessionStore.writeMCP`, now `SystemFileOps.writeCredential`: a new file, `fsync`, a rename) under the
/// manager's state lock, the lock Esc (`stop`) and Settings (`availability`) take on the main thread. A slow disk (a
/// home folder on a network volume, a disk busy with a backup) stalls them for as long as the flush takes.
///
/// Decided (the review's own fix, and how the start already treats what it reads, `LaunchInputs`): the files are made,
/// content and write, with the lock let go, before the lock is taken to start the process; the start checks under the
/// lock that it is still current. No regular file's write can be made slow in a test (the write is the core's own
/// `open`/`write`/`fsync`/`rename`, nothing of the test's runs inside it), so the tests hold what the write needs first:
/// the making of the files' content, the backend's `mcpFiles` (a `SessionBackend` of the test's, Claude Code's own but
/// for that hold). Then:
/// - while it is held, Settings and Esc don't wait (the public behaviour);
/// - while it is held, the test can take the state lock, and holding it does not keep the files from being written once
///   the making goes on (the write itself needs no state lock). No call of the manager holds its lock for as long as
///   the test needs, so the test takes it itself: `ClaudeSessionManager.state`, reached by reflection.
/// And a control (passes today) for what moving the write out of the lock may break: a start given up (a stop came while
/// it read what it needs) leaves no file of its own behind for the process started after it.
struct Quality079SessionMCPLockAcceptanceTests {
    let folder = TestScratch.temporary("aio-q079-mcp-lock-\(UUID().uuidString)", isDirectory: true)

    /// A token that stands for a server's (fake).
    static let key = "q079-FAKE-MCP-TOKEN-not-a-real-one"
    /// An MCP server checked, its `env` holding the token.
    static let server = SessionMCP([.init(server: MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [],
                                                                                            env: ["TOKEN": key])),
                                          tools: ["search"])])
    /// The program, never run: the platform runs nothing.
    static let program = URL(fileURLWithPath: "/opt/agents/claude")

    /// The MCP servers' file Claude Code's start writes, in the session's folder.
    var mcpFile: URL { folder.appendingPathComponent(ClaudeSession.mcpFile) }

    /// Whether `url` is a file that holds the server's token.
    static func holdsTheKey(_ url: URL) -> Bool {
        (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self).contains(key) } ?? false
    }

    /// A session of Claude Code whose start's making of the MCP servers' files waits for `hold` (the first time there are
    /// servers), its process started on a platform that runs nothing.
    func session(_ hold: AuditHold, platform: AuditQuietPlatform) -> ClaudeSessionManager {
        let launcher = ProcessClaudeSessionLauncher(processes: platform, executable: { Self.program }, environment: { [:] })
        return ClaudeSessionManager(backend: Q079HeldMCPBackend(hold: hold), launcher: launcher,
                                    store: ClaudeSessionStore(directory: folder, files: []), answerClock: ManualClock(),
                                    userSettings: { nil }, mcp: { Self.server })
    }

    // MARK: - Settings and Esc while the files are made

    /// A prewarm starts the process with an MCP server checked; while its start makes the servers' files, Settings reading
    /// whether the agent can answer (`availability`) and Esc (`stop`) return at once. Once made, the prewarm returns, and
    /// the process stopped while it started isn't left running. (Fails today: both wait, the files are made under the
    /// state lock that both take.)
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

    // MARK: - The write needs no state lock

    /// The same start; while it makes the files, the test takes the session's state lock (it can: the lock is let go)
    /// and holds it. Then the making goes on: the file is written (on disk, holding the server and its token) while the
    /// test still holds the lock: the write and its flush never wait for it, nor stall a caller waiting on it. Once let
    /// go, the start goes on (the process started with the server). (Fails today: the lock can't be taken, the start
    /// holds it while it makes and writes the files.)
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

    /// The manager's state lock: its `state` (a `Locked`), that one's `lock` (an `NSLock`).
    static func stateLock(of session: ClaudeSessionManager) -> NSLock? {
        guard let state = Mirror(reflecting: session).children.first(where: { $0.label == "state" })?.value else { return nil }
        return Mirror(reflecting: state).children.first(where: { $0.label == "lock" })?.value as? NSLock
    }

    // MARK: - A start given up leaves no file behind (a control)

    /// A control (passes today), for a fix that moves the write out of the lock: a prewarm's start reads the MCP servers
    /// (one checked) and, before it goes on, the user unchecks the server in Settings (Settings stops the session) and
    /// asks a question; the question's start reads none, writes its files (no server: none) and starts its process. Then
    /// the prewarm's start, given up by the stop, goes on. After it: no file of the session's folder holds the unchecked
    /// server's token, and no process was started with the server. (A start that writes its files before it knows it was
    /// given up must take them back, or write only while it is current.)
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
            // The first read, the server still checked; every later one, after it was unchecked.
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
        // The question's start goes first, then the one from before the stop.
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

/// Claude Code's backend, but for its making of the MCP servers' files (`mcpFiles`), which waits for `hold` the first time
/// it is given servers.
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

/// A thread of the test's own that takes an `NSLock` when told (`take`: tried for 3 s at most), holds it until `release`
/// (20 s at most, so that nothing waits for ever), then lets it go: an `NSLock` is let go by the thread that took it.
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

    /// Whether the lock was taken (nil: not tried yet).
    var taken: Bool? { state.withLock { $0.taken } }

    func take() { state.withLock { $0.take = true } }

    func release() { state.withLock { $0.release = true } }
}
