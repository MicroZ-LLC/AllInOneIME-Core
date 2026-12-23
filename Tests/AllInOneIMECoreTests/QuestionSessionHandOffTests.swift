import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct QuestionSessionHandOffTests {
    static func takeOnceFree(_ file: URL) async -> ConversationLock? {
        let held = Locked<ConversationLock?>(initialState: nil)
        _ = await Timing.eventually(within: 2) { held.withLock { $0 = ConversationLock.take(file); return $0 != nil } }
        return held.withLock { $0 }
    }
    let folder = TestScratch.temporary("hand-off-\(UUID().uuidString)")
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: folder) }

    func claude(_ launcher: any ClaudeSessionLauncher) -> ClaudeSessionManager {
        ClaudeSessionManager(launcher: launcher, store: store, userSettings: { nil })
    }

    func collect(_ stream: AsyncThrowingStream<String, Error>) async -> (answers: [String], error: Error?) {
        var answers: [String] = []
        do {
            for try await answer in stream { answers.append(answer) }
            return (answers, nil)
        } catch {
            return (answers, error)
        }
    }

    func answer(_ process: FakeClaude.Process, _ text: String) {
        process.started()
        process.text(text)
        process.done(text)
    }

    final class Dying: ClaudeSessionLauncher, @unchecked Sendable {
        final class Process: ClaudeSessionProcess, @unchecked Sendable {
            let inner: FakeClaude.Process
            let dying: TimeInterval?
            let killable: Bool
            let conversation: (@Sendable () -> String?)?
            private let ends = Locked<Date?>(initialState: .distantFuture)
            private let killed = Locked(initialState: false)
            private let asked = Locked<[String?]>(initialState: [])
            private let times = Locked<(askedToEnd: Date?, killed: Date?)>(initialState: (nil, nil))

            init(_ inner: FakeClaude.Process, dying: TimeInterval?, killable: Bool, conversation: (@Sendable () -> String?)?) {
                self.inner = inner
                self.dying = dying
                self.killable = killable
                self.conversation = conversation
            }

            func send(_ line: Data) throws { try inner.send(line) }
            func terminate() {
                times.withLock { if $0.askedToEnd == nil { $0.askedToEnd = Date() } }
                if let conversation {
                    let now = conversation()
                    asked.withLock { $0.append(now) }
                }
                inner.terminate()
                ends.withLock { ends in if ends == .distantFuture { ends = dying.map { Date().addingTimeInterval($0) } ?? .distantFuture } }
            }
            func kill() {
                times.withLock { if $0.killed == nil { $0.killed = Date() } }
                killed.withLock { $0 = true }
                if killable { ends.withLock { $0 = Date() } }
            }
            var wasKilled: Bool { killed.withLock { $0 } }
            var askedToEndAt: Date? { times.withLock { $0.askedToEnd } }
            var killedAt: Date? { times.withLock { $0.killed } }
            var isRunning: Bool { ends.withLock { $0.map { Date() < $0 } ?? false } }
            var askedIn: [String?] { asked.withLock { $0 } }
        }

        let fake = FakeClaude()
        let dying: TimeInterval?
        let killable: Bool
        let conversation: (@Sendable () -> String?)?
        private let started = Locked<[Process]>(initialState: [])
        var processes: [Process] { started.withLock { $0 } }

        init(dying: TimeInterval?, killable: Bool = true, conversation: (@Sendable () -> String?)? = nil) {
            self.dying = dying
            self.killable = killable
            self.conversation = conversation
        }

        func start(_ arguments: [String], in directory: URL, output: @escaping @Sendable (Data) -> Void,
                   exited: @escaping @Sendable (Int32, String) -> Void) throws -> any ClaudeSessionProcess {
            let inner = try fake.start(arguments, in: directory, output: output, exited: exited)
            let process = Process(try #require(inner as? FakeClaude.Process), dying: dying, killable: killable,
                                  conversation: conversation)
            started.withLock { $0.append(process) }
            return process
        }
    }

    @Test func theHandOffEndsOurProcessAndWaitsForItBeforeTerminalStarts() async throws {
        let launcher = Dying(dying: 0.3)
        let session = claude(launcher)
        defer { session.stop() }
        let stream = session.ask("one", in: nil)
        let process = try #require(launcher.processes.last)
        answer(process.inner, "1")
        _ = await collect(stream)
        let id = try store.sessionID()
        let before = Date()
        let (arguments, _, lock) = try await session.handOffOnceEnded(program: "/u/claude")
        #expect(Date().timeIntervalSince(before) >= 0.25 && !process.isRunning && !process.wasKilled)
        #expect(arguments == ["/u/claude", "--resume", id] && lock == store.lockFile(id))
        let terminal = try #require(await Self.takeOnceFree(lock))
        terminal.release()
    }

    @Test func theHandOffMovesOnAtOnceWhileItWaits() async throws {
        let launcher = Dying(dying: 0.3, conversation: { [folder] in try? ClaudeSessionStore(directory: folder).sessionID() })
        let session = claude(launcher)
        defer { session.stop() }
        session.prewarm()
        let process = try #require(launcher.processes.last)
        let id = try store.sessionID()
        let handing = Task { try await session.handOffOnceEnded(program: "/u/claude") }
        #expect(await Timing.eventually { process.inner.terminated }, "our process not asked to end")
        let next = try store.sessionID()
        #expect(next != id && process.askedIn.first == next, "not moved on as our process was asked to end: \(process.askedIn)")
        let (arguments, _, _) = try await handing.value
        #expect(arguments == ["/u/claude", "--session-id", id] && !process.isRunning)
    }

    @Test func oneThatDoesNotEndIsKilledBeforeTerminalStarts() async throws {
        let launcher = Dying(dying: nil)
        let session = claude(launcher)
        defer { session.stop() }
        session.prewarm()
        let process = try #require(launcher.processes.last)
        let before = Date()
        _ = try await session.handOffOnceEnded(program: "/u/claude")
        #expect(process.wasKilled && !process.isRunning)
        let asked = try #require(process.askedToEndAt), killed = try #require(process.killedAt)
        #expect(killed.timeIntervalSince(asked) >= ClaudeSessionManager.handOffGrace - 0.01)
        #expect(Date().timeIntervalSince(before) < 60)
    }

    @Test func aProcessThatOutlivesItsKillKeepsTheConversationHere() async throws {
        let launcher = Dying(dying: nil, killable: false)
        let session = claude(launcher)
        defer { session.stop() }
        let panel = QuestionConversation()
        let stream = session.ask("one", in: panel)
        let process = try #require(launcher.processes.last)
        answer(process.inner, "1")
        _ = await collect(stream)
        let id = try store.sessionID()
        var failure: SessionHandOffError?
        do {
            _ = try await session.handOffOnceEnded(program: "/u/claude") { _, _, _ in Issue.record("Terminal opened") }
        } catch {
            failure = error as? SessionHandOffError
        }
        let error = try #require(failure, "not the hand-off's error")
        #expect(error == SessionHandOffError(reason: .stillRunning, kept: true) && process.wasKilled)
        #expect(try store.sessionID() == id && store.resumable, "the conversation now is a new one")
        #expect(session.request(panel).continues, "its follow-up goes on in it")
        let english = await withInterfaceLanguage("en") { error.localizedDescription }
        let chinese = await withInterfaceLanguage("zh-Hans") { error.localizedDescription }
        #expect(english == "Couldn't open the conversation in Terminal (the session's process didn't end)")
        #expect(chinese == "没能在终端打开这个对话（会话的进程没有结束）")
    }

    @Test func aTerminalThatWontOpenKeepsTheConversationHere() async throws {
        struct NoTerminal: LocalizedError { var errorDescription: String? { "no Terminal" } }
        let fake = FakeClaude()
        let session = claude(fake)
        defer { session.stop() }
        let panel = QuestionConversation()
        let stream = session.ask("one", in: panel)
        let process = try #require(fake.last)
        answer(process, "1")
        _ = await collect(stream)
        let id = try store.sessionID()
        var failure: Error?
        do {
            _ = try await session.handOffOnceEnded(program: "/u/claude") { _, _, _ in throw NoTerminal() }
        } catch {
            failure = error
        }
        #expect(failure as? SessionHandOffError == SessionHandOffError(reason: .terminal("no Terminal"), kept: true))
        #expect(try store.sessionID() == id && process.terminated)
        let followUp = session.request(panel)
        #expect(followUp.continues)
        let next = followUp.ask("two")
        let resumed = try #require(fake.last)
        #expect(fake.processes.count == 2 && resumed.arguments.contains("--resume") && resumed.arguments.contains(id))
        withExtendedLifetime(next) {}
    }

    @Test func aHandOffThatFailsAfterAQuestionMeanwhileLeavesTheNewConversation() async throws {
        let handing = Locked<ClaudeSessionManager?>(initialState: nil)
        let meanwhile = Locked<ClaudeSessionManager.Request?>(initialState: nil)
        let launcher = Dying(dying: nil, killable: false, conversation: {
            guard let session = handing.withLock({ session in session.take() }) else { return nil }
            let request = session.request(QuestionConversation())
            meanwhile.withLock { $0 = request }
            return nil
        })
        let session = claude(launcher)
        defer { session.stop() }
        session.prewarm()
        let id = try store.sessionID()
        handing.withLock { $0 = session }
        var failure: Error?
        do { _ = try await session.handOffOnceEnded(program: "/u/claude") } catch { failure = error }
        #expect(meanwhile.withLock { $0 != nil }, "nothing was asked while the hand-off waited")
        let error = try #require(failure as? SessionHandOffError)
        #expect(error == SessionHandOffError(reason: .stillRunning, kept: false))
        #expect(try store.sessionID() != id)
        let english = await withInterfaceLanguage("en") { error.localizedDescription }
        let chinese = await withInterfaceLanguage("zh-Hans") { error.localizedDescription }
        #expect(english == "Couldn't open the conversation in Terminal (the session's process didn't end)")
        #expect(chinese == "没能在终端打开这个对话（会话的进程没有结束）")
        withExtendedLifetime(meanwhile) {}
    }

    @Test func aLateExitDoesNotFailTheHandOff() async throws {
        let launcher = Dying(dying: 0.1)
        let session = claude(launcher)
        defer { session.stop() }
        session.prewarm()
        let process = try #require(launcher.processes.last)
        process.inner.autoExitOnTerminate = false
        let (_, _, lock) = try await session.handOffOnceEnded(program: "/u/claude")
        #expect(!process.isRunning && !process.wasKilled)
        let terminal = try #require(await Self.takeOnceFree(lock), "our lock is still held")
        terminal.release()
        session.prewarm()
        #expect(launcher.processes.count == 1)
        process.inner.exit(143)
        #expect(launcher.processes.count == 2)
    }

    @Test func aQuestionAnsweredWhenHandedOffStopsAndWhatComesAfterGoesIntoANewConversation() async throws {
        let fake = FakeClaude()
        let session = claude(fake)
        defer { session.stop() }
        let enteredConversation1: QuestionConversation? = QuestionConversation()
        let answering = session.ask("one", in: enteredConversation1)
        let process = try #require(fake.last)
        process.started()
        process.text("Part")
        let id = try store.sessionID()
        let (arguments, _, _) = try await session.handOffOnceEnded(program: "/u/claude", followUp: true)
        #expect(arguments == ["/u/claude", "--resume", id, "--"])
        #expect(await collect(answering).error is CancellationError && process.terminated)
        process.text(" more")
        session.prewarm()
        let next = try #require(fake.last)
        #expect(fake.processes.count == 2 && !next.arguments.contains(id) && next.arguments.contains("--session-id"))
        let newID = try store.sessionID()
        #expect(newID != id && next.arguments.contains(newID))
        let enteredConversation2: QuestionConversation? = QuestionConversation()
        let later = session.ask("two", in: enteredConversation2)
        #expect(fake.processes.count == 2 && next.messages == ["two"])
        withExtendedLifetime(later) {}
    }

    @Test func ourProcessHoldsItsConversationsLockWhileItRuns() async throws {
        let fake = FakeClaude()
        let session = claude(fake)
        defer { session.stop() }
        session.prewarm()
        let process = try #require(fake.last)
        let file = store.lockFile(try store.sessionID())
        #expect(ConversationLock.take(file) == nil, "held while our process runs")
        process.exit(0)
        let lock = try #require(await Self.takeOnceFree(file))
        lock.release()
    }

    @Test func codexsHandOffGivesItsThreadAndTheNextConversationOpensANewOne() async throws {
        let fake = FakeClaude()
        let backend = CodexBackend(base: folder)
        let session = ClaudeSessionManager(backend: backend, launcher: fake)
        defer { session.stop() }
        session.prewarm()
        let process = try #require(fake.last)
        func respond(_ process: FakeClaude.Process, _ method: String, _ result: [String: Any]) throws {
            let id = try #require(process.lines.last { $0["method"] as? String == method }?["id"])
            process.say(["id": id, "result": result])
        }
        try respond(process, "initialize", ["userAgent": "test"])
        try respond(process, "config/read", ["config": ["model": "gpt"]])
        try respond(process, "thread/start", ["thread": ["id": "t1", "name": NSNull()]])
        let (arguments, directory, _) = try await session.handOffOnceEnded(program: "/u/codex")
        #expect(arguments == ["/u/codex", "resume", "t1"] && directory == backend.directory && process.terminated)
        #expect(ClaudeSessionStore(backend).agentSessionID() == nil)
        session.prewarm()
        let next = try #require(fake.last)
        try respond(next, "initialize", ["userAgent": "test"])
        try respond(next, "config/read", ["config": ["model": "gpt"]])
        #expect(next.lines.contains { $0["method"] as? String == "thread/start" })
        #expect(!next.lines.contains { $0["method"] as? String == "thread/resume" })
    }

    @Test func aRelaunchWhileAnsweringNeverResumesThatConversation() async throws {
        let fake = FakeClaude()
        let session = claude(fake)
        let enteredConversation3: QuestionConversation? = QuestionConversation()
        let answering = session.ask("one", in: enteredConversation3)
        let process = try #require(fake.last)
        process.started()
        process.text("Part")
        let id = try store.sessionID()
        ClaudeSessionManager.stop([session], grace: 0.5)
        #expect(await collect(answering).error is CancellationError && process.terminated)
        let relaunched = claude(fake)
        defer { relaunched.stop() }
        let relaunchedConversation = QuestionConversation()
        let next = relaunched.ask("two", in: relaunchedConversation)
        let started = try #require(fake.last)
        #expect(fake.processes.count == 2 && !started.arguments.contains(id) && started.arguments.contains("--session-id"))
        withExtendedLifetime(next) {}
    }

    #if os(macOS)
    @Test func terminalHoldsTheConversationsLockWhileItsCLIRuns() async throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/lockf") else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("conversation.lock")
        let ran = folder.appendingPathComponent("ran"), finish = folder.appendingPathComponent("finish")
        let ours = try #require(ConversationLock.take(file))
        let cli = #"touch "$0"; i=0; while [ ! -e "$1" ] && [ $i -lt 1200 ]; do sleep 0.05; i=$((i+1)); done"#
        let command = ClaudeSessionManager.terminalCommand(["/bin/sh", "-c", cli, ran.path, finish.path], lock: file)
        let terminal = Process()
        terminal.executableURL = URL(fileURLWithPath: command[0])
        terminal.arguments = Array(command.dropFirst())
        try terminal.run()
        defer { if terminal.isRunning { terminal.terminate() } }
        try await Task.sleep(for: .milliseconds(500))
        #expect(!FileManager.default.fileExists(atPath: ran.path))
        ours.release()
        #expect(await Timing.eventually { FileManager.default.fileExists(atPath: ran.path) })
        #expect(ConversationLock.take(file) == nil, "held while Terminal's CLI runs")
        try Data().write(to: finish)
        #expect(await Timing.eventually { !terminal.isRunning })
        let after = try #require(await Self.takeOnceFree(file))
        after.release()
    }
    #endif
}
