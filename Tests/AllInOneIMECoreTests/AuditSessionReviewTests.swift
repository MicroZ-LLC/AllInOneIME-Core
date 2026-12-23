import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AuditSessionReviewTests {
    let folder = TestScratch.temporary("audit-session-review-\(UUID().uuidString)")
    var pids: URL { folder.appendingPathComponent("pids") }

    static let docs = MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [], env: [:]))
    static let server = SessionMCP([.init(server: docs, tools: ["search"])])

    func collect<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async -> (answers: [T], error: Error?) {
        var answers: [T] = []
        do {
            for try await answer in stream { answers.append(answer) }
            return (answers, nil)
        } catch {
            return (answers, error)
        }
    }

    @Test func aQuestionAfterAStopIsStartedWithWhatIsReadAfterTheStop() async throws {
        let fake = FakeClaude()
        let (before, after) = (AuditHold(), AuditHold())
        let reads = Locked(initialState: 0)
        let session = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), answerClock: ManualClock(),
                                           userSettings: { nil }, mcp: {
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
        before.open()
        try await Task.sleep(for: .milliseconds(500))
        after.open()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await asking.returned(within: 10), "the question was never asked")
        let asked = await Timing.eventually(within: 10) { fake.processes.contains { $0.messages == ["q"] } }
        #expect(asked, "no process was started for the question")
        let withServer = fake.processes.filter { $0.arguments.contains("--mcp-config") }
        #expect(withServer.isEmpty,
                "\(withServer.count) process(es) started with the MCP server read before stop(); the question's has it: \(withServer.contains { $0.messages == ["q"] })")
    }

    #if os(macOS)
    @Test func settingsAndStopDontWaitForASlowProviderSettingsRead() async throws {
        let server = try AuditSlowServer(#"{"env":{"AWS_REGION":"us-west-2"}}"#)
        defer { server.answer() }
        let platform = AuditQuietPlatform()
        let program = URL(fileURLWithPath: "/opt/agents/claude")
        let launcher = ProcessClaudeSessionLauncher(processes: platform, executable: { program }, environment: { [:] })
        let session = ClaudeSessionManager(launcher: launcher, store: ClaudeSessionStore(directory: folder),
                                           answerClock: ManualClock(), userSettings: { server.url })
        defer { Thread.detachNewThread { session.stop() } }
        let warming = AuditCall { session.prewarm() }
        try #require(await Timing.eventually(within: 10) { server.asked }, "the process's start never read the provider settings")
        let reading = AuditCall { _ = session.availability }
        #expect(await reading.returned(within: 3), "reading availability waits for the provider settings to be read")
        let stop = AuditCall { session.stop() }
        #expect(await stop.returned(within: 3), "stop() waits for the provider settings to be read")
        server.answer()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await Timing.eventually(within: 10) { !session.isRunning && platform.allEnded },
                "the process stopped while it started is left running")
    }
    #endif

    @Test func aClaudeCodeAnswerWhoseAgentWritesOnlyLinesThatArentStreamJSONTimesOut() async throws {
        let agent = AuditFakeAgent()
        let clock = ManualClock()
        let session = ClaudeSessionManager(launcher: agent, store: ClaudeSessionStore(directory: folder), answerClock: clock,
                                           userSettings: { nil })
        defer { session.stop() }
        let got = Locked<(answers: [String], error: Error?)?>(initialState: nil)
        let stream = session.ask("one", in: nil)
        let reading = Task { [self] in
            let answer = await collect(stream)
            got.withLock { $0 = answer }
        }
        defer { reading.cancel() }
        let process = try #require(agent.last, "no process was started for the question")
        process.write(#"{"type":"system","subtype":"init","session_id":"x"}"#)
        process.write(#"{"type":"stream_event","parent_tool_use_id":null,"event":{"type":"message_start"}}"#)
        process.write(#"{"type":"stream_event","parent_tool_use_id":null,"event":{"type":"content_block_delta","index":0,"#
                      + #""delta":{"type":"text_delta","text":"Half"}}}"#)
        for _ in 0..<8 where got.withLock({ $0 }) == nil {
            _ = await clock.sleepers(1, within: 5)
            clock.advance(by: .seconds(50))
            process.write("claude: waiting for the model")
            process.write(#"{"level":"info","msg":"waiting"}"#)
        }
        let ended = await Timing.eventually(within: 10) { got.withLock { $0 } != nil }
        #expect(ended, "still answering 400 s after its last stream-json line (the idle time is \(ClaudeSessionManager.answerIdleTimeout))")
        let answer = got.withLock { $0 }
        #expect(answer?.answers == ["Half"] && answer?.error as? ClaudeSessionError == .noResponse, "\(String(describing: answer))")
        #expect(await Timing.eventually { process.terminated }, "the stuck process wasn't ended")
    }

    #if os(macOS)
    @Test(arguments: [AuditEnding.terminate, .kill])
    func anEndedProcessesInputIsLetGoThoughAChildOutsideItsGroupBlocksAWriteToIt(_ ending: AuditEnding) async throws {
        let children = folder.appendingPathComponent("children")
        let program = try AuditChild.script(in: folder, "claude", """
            set -m
            /bin/sleep 120 &
            echo $! >> '\(children.path)'
            echo $$ >> '\(pids.path)'
            exec /bin/sleep 120
            """)
        defer {
            AuditChild.endAll(listedIn: children)
            AuditChild.endAll(listedIn: pids)
        }
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { AuditChild.environment })
        let told = Locked<Int32?>(initialState: nil)
        let process = try launcher.start([], in: folder, output: { _ in },
                                         exited: { status, _ in told.withLock { $0 = status } })
        let child = try #require(await AuditChild.firstPID(in: children), "the child never started")
        let pid = try #require(await AuditChild.firstPID(in: pids), "the program never started")
        try #require(getpgid(child) != getpgid(pid), "the child didn't leave the program's process group")
        let ours = try #require(AuditPipes.peers(of: child, descriptors: [0]), "the child's standard input isn't a pipe")
        try #require(!AuditPipes.held(ours).isEmpty, "this process doesn't hold the write end of the child's standard input")
        try process.send(Data(repeating: UInt8(ascii: "a"), count: 1 << 20) + Data([0x0A]))
        try await Task.sleep(for: .seconds(1))
        if ending == .kill { process.kill() } else { process.terminate() }
        #expect(await Timing.eventually(within: 15) { told.withLock { $0 } != nil }, "its end was never told")
        #expect(AuditChild.running(child), "the child outside the group was ended with the program")
        #expect(await Timing.eventually(within: 10) { AuditPipes.held(ours).isEmpty },
                "its standard input is still held open here after it ended: the write to it waits for the child, the close behind it")
        #expect(AuditChild.running(child), "the child ended: it wasn't the input let go that ended the wait")
    }
    #endif

    #if !os(Windows)
    @Test func anAgentThatNeverReadsTheRepliesToItsRequestsIsEnded() async throws {
        let program = try AuditChild.script(in: folder, "claude", """
            echo $$ >> '\(pids.path)'
            echo '{"type":"system","subtype":"init","session_id":"x"}'
            i=0
            while [ $i -lt 100000 ]; do
                i=$((i + 1))
                echo '{"type":"control_request","request_id":"r'$i'","request":{"subtype":"can_use_tool","tool_name":"Bash","input":{}}}'
            done
            exec /bin/sleep 120
            """)
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { AuditChild.environment })
        let session = ClaudeSessionManager(launcher: launcher, store: ClaudeSessionStore(directory: folder.appendingPathComponent("session")),
                                           answerClock: ManualClock(), userSettings: { nil })
        let got = Locked<(answers: [String], error: Error?)?>(initialState: nil)
        let stream = session.ask("one", in: nil)
        let reading = Task { [self] in
            let answer = await collect(stream)
            got.withLock { $0 = answer }
        }
        defer {
            AuditChild.endAll(listedIn: pids)
            reading.cancel()
            Thread.detachNewThread { session.stop() }
        }
        let pid = try #require(await AuditChild.firstPID(in: pids), "the session's process never started")
        #expect(await Timing.eventually(within: 10) { !AuditChild.running(pid) },
                "the process that never reads the replies to its requests still runs: they pile up unread")
        #expect(await Timing.eventually(within: 5) { got.withLock { $0 } != nil }, "the question never ended")
        #expect(got.withLock { $0 }.map { $0.error != nil } ?? true, "the question ended as answered: \(String(describing: got.withLock { $0 }))")
    }
    #endif

    @Test(arguments: AuditClosedWeb.allCases)
    func aProcessWhoseWebIsntOpenDoesntReadTheMCPConfig(_ closed: AuditClosedWeb) async throws {
        let fake = FakeClaude()
        let reads = Locked(initialState: 0)
        let session = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), answerClock: ManualClock(),
                                           userSettings: { nil }, mcp: {
            reads.withLock { $0 += 1 }
            return Self.server
        })
        defer { session.stop() }
        let stream = session.ask("q", in: QuestionConversation(web: closed.web))
        try #require(await Timing.eventually(within: 10) { fake.last != nil }, "no process was started for the question")
        #expect(fake.last?.arguments.contains("--mcp-config") == false)
        #expect(reads.withLock { $0 } == 0, "the MCP config was read \(reads.withLock { $0 }) time(s) for a process whose web is \(closed)")
        withExtendedLifetime(stream) {}
    }
}

enum AuditClosedWeb: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case restricted
    case offline

    var web: SessionWeb {
        self == .restricted ? .only(SessionWeb.addresses(in: "https://example.com/page")) : .only([])
    }

    var testDescription: String { rawValue }
}

#if os(macOS)
final class AuditSlowServer: @unchecked Sendable {
    let url: URL
    private let listener: Int32
    private let state = Locked(initialState: (asked: false, answer: false))

    var asked: Bool { state.withLock { $0.asked } }

    init(_ content: String) throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw POSIXError(.EMFILE) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let listening = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, length) == 0 && getsockname(listener, $0, &length) == 0
            }
        } && listen(listener, 1) == 0
        guard listening, let url = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))/settings.json") else {
            Darwin.close(listener)
            throw POSIXError(.EADDRNOTAVAIL)
        }
        (self.listener, self.url) = (listener, url)
        Thread.detachNewThread { [self] in serve(content) }
    }

    func answer() { state.withLock { $0.answer = true } }

    private func serve(_ content: String) {
        defer { Darwin.close(listener) }
        var waiting = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        guard poll(&waiting, 1, 15_000) > 0 else { return }
        let connection = accept(listener, nil, nil)
        guard connection >= 0 else { return }
        defer { Darwin.close(connection) }
        var request = [UInt8](repeating: 0, count: 8192)
        _ = read(connection, &request, request.count)
        state.withLock { $0.asked = true }
        let deadline = Date().addingTimeInterval(15)
        while !state.withLock({ $0.answer }), Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
        let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(content.utf8.count)\r\n"
            + "Connection: close\r\n\r\n" + content
        _ = Array(response.utf8).withUnsafeBytes { write(connection, $0.baseAddress, $0.count) }
    }
}
#endif
