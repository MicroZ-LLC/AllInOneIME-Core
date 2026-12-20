import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct AuditSessionFreezeTests {
    let folder = TestScratch.temporary("audit-session-freeze-\(UUID().uuidString)")
    var pids: URL { folder.appendingPathComponent("pids") }

    func collect<T: Sendable>(_ stream: AsyncThrowingStream<T, Error>) async -> (answers: [T], error: Error?) {
        var answers: [T] = []
        do {
            for try await answer in stream { answers.append(answer) }
            return (answers, nil)
        } catch {
            return (answers, error)
        }
    }

    #if !os(Windows)
    @Test(arguments: [AuditEnding.terminate, .kill])
    func aProcessThatDoesntReadALongLineCanStillBeEnded(_ ending: AuditEnding) async throws {
        let program = try AuditChild.script(in: folder, "claude", """
            echo $$ >> '\(pids.path)'
            exec /bin/sleep 30
            """)
        defer { AuditChild.endAll(listedIn: pids) }
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { AuditChild.environment })
        let told = Locked<Int32?>(initialState: nil)
        let process = try launcher.start([], in: folder, output: { _ in },
                                         exited: { status, _ in told.withLock { $0 = status } })
        let pid = try #require(await AuditChild.firstPID(in: pids), "the program never started")
        let line = Data(repeating: UInt8(ascii: "a"), count: 1 << 20) + Data([0x0A])
        let writing = AuditCall { _ = try? process.send(line) }
        try await Task.sleep(for: .seconds(1))
        let ended = AuditCall { if ending == .kill { process.kill() } else { process.terminate() } }
        #expect(await ended.returned(within: 5), "\(ending)() waits for a write to a process that doesn't read it")
        #expect(await Timing.eventually(within: 10) { !AuditChild.running(pid) }, "the stuck process was never ended")
        #expect(await Timing.eventually(within: 10) { told.withLock { $0 } != nil }, "its end was never told")
        #expect(await writing.returned(within: 10), "the write still waits after its process was ended")
    }

    @Test func escAndStopReturnWhileALongQuestionIsWrittenToAProcessThatDoesntReadIt() async throws {
        let program = try AuditChild.script(in: folder, "claude", """
            echo $$ >> '\(pids.path)'
            exec /bin/sleep 30
            """)
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { AuditChild.environment })
        let session = ClaudeSessionManager(launcher: launcher, store: ClaudeSessionStore(directory: folder.appendingPathComponent("session")),
                                           answerClock: ManualClock(), userSettings: { nil })
        defer {
            AuditChild.endAll(listedIn: pids)
            Thread.detachNewThread { session.stop() }
        }
        let question = String(repeating: "a", count: 1 << 20)
        let stream = Locked<AsyncThrowingStream<String, Error>?>(initialState: nil)
        let asking = AuditCall { stream.withLock { $0 = session.ask(question, in: nil) } }
        let pid = try #require(await AuditChild.firstPID(in: pids), "the session's process never started")
        try await Task.sleep(for: .seconds(1))
        let esc = AuditCall { session.interrupt() }
        #expect(await esc.returned(within: 5), "Esc waits for the question's write to a process that doesn't read it")
        let stop = AuditCall { session.stop() }
        #expect(await stop.returned(within: 5), "stop() waits for the question's write to a process that doesn't read it")
        #expect(await Timing.eventually(within: 10) { !AuditChild.running(pid) }, "the stuck process was never ended")
        #expect(await asking.returned(within: 10), "the question's write still waits after its process was stopped")
    }

    @Test func aQueuedLongQuestionIsAnsweredByAnAgentThatWritesALotFirst() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let commands = folder.appendingPathComponent("commands")
        let name = String(repeating: "x", count: 1000)
        let update = #"{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess_1","update":"#
            + #"{"sessionUpdate":"available_commands_update","availableCommands":[{"name":"\#(name)"}]}}}"#
        try Data((Array(repeating: update, count: 512).joined(separator: "\n") + "\n").utf8).write(to: commands)
        let program = try AuditChild.script(in: folder, "agent", """
            echo $$ >> '\(pids.path)'
            read -r line
            echo '{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":1,"agentCapabilities":{"loadSession":false}}}'
            read -r line
            echo '{"jsonrpc":"2.0","id":2,"result":{"sessionId":"sess_1"}}'
            cat '\(commands.path)'
            head -n 1 > /dev/null
            echo '{"jsonrpc":"2.0","method":"session/update","params":{"sessionId":"sess_1","update":{"sessionUpdate":"agent_message_chunk","content":{"type":"text","text":"OK"}}}}'
            echo '{"jsonrpc":"2.0","id":3,"result":{"stopReason":"end_turn"}}'
            exec /bin/sleep 30
            """)
        let backend = ACPBackend(agent: .kiro, folderName: "acp", launch: ["acp"], availability: ["whoami"],
                                 resume: ["chat", "--resume-id"], start: ["chat"], base: folder)
        let launcher = ProcessClaudeSessionLauncher(processes: FoundationProcessLauncher(), executable: { program },
                                                    environment: { AuditChild.environment })
        let session = ClaudeSessionManager(backend: backend, launcher: launcher, store: ClaudeSessionStore(backend),
                                           answerClock: ManualClock())
        let got = Locked<(answers: [String], error: Error?)?>(initialState: nil)
        let stream = session.ask(String(repeating: "a", count: 1 << 20), in: nil)
        let reading = Task { [self] in
            let answer = await collect(stream)
            got.withLock { $0 = answer }
        }
        defer {
            AuditChild.endAll(listedIn: pids)
            reading.cancel()
            Thread.detachNewThread { session.stop() }
        }
        let answered = await Timing.eventually(within: 20) { got.withLock { $0 } != nil }
        #expect(answered, "no answer: the question's write and the agent's output wait on each other")
        let answer = got.withLock { $0 }
        #expect(answer?.answers == ["OK"] && answer?.error == nil, "\(String(describing: answer))")
    }
    #endif

    @Test(arguments: AuditSlowRead.allCases)
    func settingsAndStopDontWaitForAProcessThatStartsSlowly(_ slow: AuditSlowRead) async throws {
        let hold = AuditHold()
        let platform = AuditQuietPlatform()
        let program = URL(fileURLWithPath: "/opt/agents/claude")
        let launcher = ProcessClaudeSessionLauncher(processes: platform,
                                                    executable: { hold.pass(if: slow == .executable); return program },
                                                    environment: { hold.pass(if: slow == .environment); return [:] })
        let session = ClaudeSessionManager(launcher: launcher, store: ClaudeSessionStore(directory: folder), answerClock: ManualClock(),
                                           userSettings: { hold.pass(if: slow == .userSettings); return nil },
                                           mcp: { hold.pass(if: slow == .mcp); return .none })
        defer {
            hold.open()
            Thread.detachNewThread { session.stop() }
        }
        let warming = AuditCall { session.prewarm() }
        try #require(await Timing.eventually(within: 10) { hold.entered }, "the process's start never read the \(slow)")
        let settings = AuditCall { _ = session.availability }
        #expect(await settings.returned(within: 3), "reading availability waits for the process's start to read the \(slow)")
        let stop = AuditCall { session.stop() }
        #expect(await stop.returned(within: 3), "stop() waits for the process's start to read the \(slow)")
        hold.open()
        #expect(await warming.returned(within: 10), "the prewarm never returned")
        #expect(await Timing.eventually(within: 10) { !session.isRunning && platform.allEnded },
                "the process stopped while it started is left running")
    }

    @Test func anAnswerWhoseAgentWritesOnlyLinesAboutNothingItAsksTimesOut() async throws {
        let agent = AuditFakeAgent()
        let clock = ManualClock()
        let session = ClaudeSessionManager(backend: ACPBackend.kiro, launcher: agent,
                                           store: ClaudeSessionStore(directory: folder, files: ACPBackend.kiro.files),
                                           answerClock: clock)
        defer { session.stop() }
        let got = Locked<(answers: [String], error: Error?)?>(initialState: nil)
        let stream = session.ask("one", in: nil)
        let reading = Task { [self] in
            let answer = await collect(stream)
            got.withLock { $0 = answer }
        }
        defer { reading.cancel() }
        let process = try #require(agent.last)
        try process.open()
        try #require(process.requests("session/prompt").count == 1, "the question was never sent")
        try process.update(["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": "Half"]])
        for _ in 0..<8 where got.withLock({ $0 }) == nil {
            _ = await clock.sleepers(1, within: 5)
            clock.advance(by: .seconds(50))
            process.write("kiro: waiting for the model")
            try process.update(["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": "x"]],
                               session: "sess_other")
        }
        let ended = await Timing.eventually(within: 10) { got.withLock { $0 } != nil }
        #expect(ended, "still answering 400 s after its last line about the turn (the idle time is \(ClaudeSessionManager.answerIdleTimeout))")
        let answer = got.withLock { $0 }
        #expect(answer?.answers == ["Half"] && answer?.error as? ClaudeSessionError == .noResponse, "\(String(describing: answer))")
        #expect(process.terminated, "the stuck process wasn't ended")
    }

    #if os(macOS)
    @Test(arguments: [AuditEnding.terminate, .kill])
    func anEndedProcessesPipesAreLetGoThoughAChildOutsideItsGroupHoldsThem(_ ending: AuditEnding) async throws {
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
        let ours = try #require(AuditPipes.peers(of: child, descriptors: [1, 2]), "the child's output isn't a pipe")
        try #require(AuditPipes.held(ours).count == 2, "this process doesn't hold the pipes' read ends")
        if ending == .kill { process.kill() } else { process.terminate() }
        #expect(await Timing.eventually(within: 15) { told.withLock { $0 } != nil }, "its end was never told")
        #expect(await Timing.eventually(within: 10) { AuditPipes.held(ours).isEmpty },
                "its pipes are still held open here (\(AuditPipes.held(ours).count) of 2) after it ended: their readers wait for the child")
        #expect(AuditChild.running(child), "the child ended: it wasn't the pipes let go that ended their readers' wait")
    }
    #endif
}

enum AuditEnding: String, Sendable, CustomTestStringConvertible {
    case terminate, kill
    var testDescription: String { rawValue }
}

enum AuditSlowRead: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case environment, executable, mcp, userSettings
    var testDescription: String { rawValue }
}

final class AuditCall: Sendable {
    private let done = Locked(initialState: false)

    init(_ body: @escaping @Sendable () -> Void) {
        Thread.detachNewThread { [done] in
            body()
            done.withLock { $0 = true }
        }
    }

    var returned: Bool { done.withLock { $0 } }

    func returned(within seconds: TimeInterval) async -> Bool {
        await Timing.eventually(within: seconds) { returned }
    }
}

final class AuditHold: Sendable {
    private let state = Locked(initialState: (entered: false, open: false))

    var entered: Bool { state.withLock { $0.entered } }

    func pass(if slow: Bool) {
        guard slow else { return }
        state.withLock { $0.entered = true }
        let deadline = Date().addingTimeInterval(15)
        while !state.withLock({ $0.open }), Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
    }

    func open() { state.withLock { $0.open = true } }
}

final class AuditQuietPlatform: ProcessLauncher, @unchecked Sendable {
    final class Launched: LaunchedProcess, @unchecked Sendable {
        private let ended = Locked(initialState: false)
        private let onExit: (@Sendable (any LaunchedProcess) -> Void)?

        init(onExit: (@Sendable (any LaunchedProcess) -> Void)?) {
            self.onExit = onExit
        }

        var hasEnded: Bool { ended.withLock { $0 } }
        var processIdentifier: Int32 { 0 }
        var isRunning: Bool { !hasEnded }
        var treeIsRunning: Bool { !hasEnded }
        var terminationStatus: Int32 { 143 }
        func waitUntilExit() {}
        func terminate() -> Bool { end() }
        func kill() -> Bool { end() }

        private func end() -> Bool {
            let first = ended.withLock { ended -> Bool in
                defer { ended = true }
                return !ended
            }
            if first { onExit?(self) }
            return first
        }
    }

    private let launched = Locked<[Launched]>(initialState: [])
    var allEnded: Bool { launched.withLock { $0.allSatisfy(\.hasEnded) } }
    var canLaunch: Bool { true }
    var environment: [String: String] { [:] }
    var loginEnvironment: [String: String] { [:] }
    func isRunnable(_ program: URL) -> Bool { true }

    func launch(_ spec: LaunchSpec) throws -> any LaunchedProcess {
        for case let .pipe(pipe) in [spec.standardOutput, spec.standardError] { try pipe.fileHandleForWriting.close() }
        let process = Launched(onExit: spec.onExit)
        launched.withLock { $0.append(process) }
        return process
    }
}

final class AuditFakeAgent: ClaudeSessionLauncher, @unchecked Sendable {
    final class Process: ClaudeSessionProcess, @unchecked Sendable {
        private let output: @Sendable (Data) -> Void
        private let exited: @Sendable (Int32, String) -> Void
        private let state = Locked(initialState: (sent: [Data](), terminated: false, ended: false))

        init(output: @escaping @Sendable (Data) -> Void, exited: @escaping @Sendable (Int32, String) -> Void) {
            self.output = output
            self.exited = exited
        }

        var terminated: Bool { state.withLock { $0.terminated } }
        var isRunning: Bool { state.withLock { !$0.ended } }

        func requests(_ method: String) -> [[String: Any]] {
            state.withLock { $0.sent }.compactMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                .filter { $0["method"] as? String == method }
        }

        func send(_ line: Data) throws { state.withLock { $0.sent.append(line) } }

        func terminate() {
            state.withLock { $0.terminated = true }
            end(143)
        }

        func kill() { end(137) }

        private func end(_ status: Int32) {
            let first = state.withLock { state -> Bool in
                defer { state.ended = true }
                return !state.ended
            }
            if first { exited(status, "") }
        }

        func write(_ line: String) { output(Data(line.utf8)) }

        func write(_ object: [String: Any]) throws { output(try JSONSerialization.data(withJSONObject: object)) }

        func respond(_ method: String, result: [String: Any] = [:]) throws {
            let request = try #require(requests(method).last, "no \(method) was sent")
            try write(["jsonrpc": "2.0", "id": try #require(request["id"]), "result": result])
        }

        func open() throws {
            try respond("initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
            let modes: [String: Any] = ["currentModeId": "vibe", "availableModes": [["id": "vibe"], ["id": ACPBackend.kiroMode]]]
            try respond("session/new", result: ["sessionId": "sess_1", "modes": modes])
            try respond("session/set_mode")
        }

        func update(_ update: [String: Any], session: String = "sess_1") throws {
            try write(["jsonrpc": "2.0", "method": "session/update", "params": ["sessionId": session, "update": update]])
        }
    }

    private let started = Locked<[Process]>(initialState: [])
    var last: Process? { started.withLock { $0.last } }

    func start(_ arguments: [String], in directory: URL, output: @escaping @Sendable (Data) -> Void,
               exited: @escaping @Sendable (Int32, String) -> Void) throws -> any ClaudeSessionProcess {
        let process = Process(output: output, exited: exited)
        started.withLock { $0.append(process) }
        return process
    }
}

#if !os(Windows)
enum AuditChild {
    static let environment = ["PATH": "/usr/bin:/bin"]

    static func script(in folder: URL, _ name: String, _ body: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    static func pids(in file: URL) -> [Int32] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).compactMap { Int32($0) }
    }

    static func firstPID(in file: URL) async -> Int32? {
        _ = await Timing.eventually(within: 10) { !pids(in: file).isEmpty }
        return pids(in: file).first
    }

    static func endAll(listedIn file: URL) {
        for pid in pids(in: file) where pid > 0 {
            _ = kill(-pid, SIGKILL)
            _ = kill(pid, SIGKILL)
        }
    }

    static func running(_ pid: Int32) -> Bool {
        guard pid > 0, kill(pid, 0) == 0 else { return false }
        #if canImport(Darwin)
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return true }
        return info.pbi_status != UInt32(SZOMB)
        #else
        guard let stat = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8),
              let name = stat.lastIndex(of: ")") else { return true }
        let state = stat[stat.index(after: name)...].split(separator: " ").first
        return state != "Z" && state != "X"
        #endif
    }
}
#endif

#if os(macOS)
enum AuditPipes {
    static func peers(of pid: Int32, descriptors: [Int32]) -> [UInt64]? {
        var peers: [UInt64] = []
        for descriptor in descriptors {
            var info = pipe_fdinfo()
            guard proc_pidfdinfo(pid, descriptor, PROC_PIDFDPIPEINFO, &info, Int32(MemoryLayout<pipe_fdinfo>.size)) > 0 else {
                return nil
            }
            peers.append(info.pipeinfo.pipe_peerhandle)
        }
        return peers
    }

    static func held(_ handles: [UInt64]) -> [UInt64] {
        let me = getpid()
        let stride = MemoryLayout<proc_fdinfo>.stride
        let size = proc_pidinfo(me, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return [] }
        var descriptors = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride + 64)
        let listed = proc_pidinfo(me, PROC_PIDLISTFDS, 0, &descriptors, Int32(descriptors.count * stride))
        return descriptors.prefix(max(0, Int(listed)) / stride).compactMap { descriptor in
            guard descriptor.proc_fdtype == UInt32(PROX_FDTYPE_PIPE) else { return nil }
            var info = pipe_fdinfo()
            guard proc_pidfdinfo(me, descriptor.proc_fd, PROC_PIDFDPIPEINFO, &info, Int32(MemoryLayout<pipe_fdinfo>.size)) > 0,
                  handles.contains(info.pipeinfo.pipe_handle) else { return nil }
            return info.pipeinfo.pipe_handle
        }
    }
}
#endif
