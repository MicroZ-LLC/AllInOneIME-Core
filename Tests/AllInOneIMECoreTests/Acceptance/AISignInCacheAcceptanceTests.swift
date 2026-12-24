import AllInOneIMECore
import AllInOneIMETestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AISignInCacheAcceptanceTests {
    final class Checks: ClaudeSessionLauncher, @unchecked Sendable {
        final class Check: ClaudeSessionProcess, @unchecked Sendable {
            let arguments: [String]
            private let exited: @Sendable (Int32, String) -> Void
            private let lock = NSLock()
            private var ended = false

            init(arguments: [String], exited: @escaping @Sendable (Int32, String) -> Void) {
                self.arguments = arguments
                self.exited = exited
            }

            func send(_ line: Data) throws {}
            var isRunning: Bool { lock.withLock { !ended } }
            func terminate() { exit(143) }

            func exit(_ status: Int32) {
                let first = lock.withLock { () -> Bool in
                    defer { ended = true }
                    return !ended
                }
                if first { exited(status, "") }
            }
        }

        private let lock = NSLock()
        private var started: [Check] = []
        private var failure: ClaudeSessionError?

        var checks: [Check] { lock.withLock { started } }
        var count: Int { checks.count }
        var fails: ClaudeSessionError? {
            get { lock.withLock { failure } }
            set { lock.withLock { failure = newValue } }
        }
        private var asked = 0
        var starts: Int { lock.withLock { asked } }

        func start(_ arguments: [String], in directory: URL, output: @escaping @Sendable (Data) -> Void,
                   exited: @escaping @Sendable (Int32, String) -> Void) throws -> any ClaudeSessionProcess {
            let failure = lock.withLock { () -> ClaudeSessionError? in
                asked += 1
                return self.failure
            }
            if let failure { throw failure }
            let check = Check(arguments: arguments, exited: exited)
            lock.withLock { started.append(check) }
            return check
        }

        func installed() -> Bool { fails != .notInstalled }
        func startEnvironment() -> [String: String] { [:] }
    }

    final class Uptime: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: TimeInterval = 1000
        var now: TimeInterval { lock.withLock { seconds } }
        func pass(_ more: TimeInterval) { lock.withLock { seconds += more } }
    }

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ai-sign-in-cache-\(UUID().uuidString)")
    let checks = Checks()
    let uptime = Uptime()

    func manager() -> ClaudeSessionManager {
        let uptime = uptime
        return ClaudeSessionManager(backend: ACPBackend.kiro, launcher: checks, store: ClaudeSessionStore(directory: folder),
                                    userSettings: { nil }, uptime: { uptime.now })
    }

    func look(_ session: ClaudeSessionManager, starting number: Int, exit status: Int32) async throws -> ClaudeSession.Availability {
        let look = Task { await session.checkAvailability() }
        let started = await Timing.eventually { checks.count == number }
        #expect(started, "check \(number) wasn't started: \(checks.count) started")
        try #require(checks.checks.last).exit(status)
        return await look.value
    }

    func lookAgain(_ session: ClaudeSessionManager) async -> ClaudeSession.Availability {
        let before = checks.starts
        let found = await session.checkAvailability()
        #expect(checks.starts == before, "a look within the cache's time started a sign-in check")
        return found
    }

    @Test func theIntervalIsAMinute() {
        #expect(ClaudeSessionManager.recheckInterval == 60)
    }

    @Test func aSecondLookWithinAMinuteStartsNoCheckWhenNotSignedIn() async throws {
        let session = manager()
        #expect(try await look(session, starting: 1, exit: 1) == .signedOut)
        #expect(await lookAgain(session) == .signedOut)
        uptime.pass(30)
        #expect(await lookAgain(session) == .signedOut)
        uptime.pass(29)
        #expect(await lookAgain(session) == .signedOut)
        #expect(checks.count == 1 && checks.starts == 1)
        #expect(session.availability == .signedOut)
    }

    @Test func aSecondLookWithinAMinuteStartsNoCheckWhenSignedIn() async throws {
        let session = manager()
        #expect(try await look(session, starting: 1, exit: 0) == .ready)
        #expect(await lookAgain(session) == .ready)
        uptime.pass(59)
        #expect(await lookAgain(session) == .ready)
        #expect(checks.count == 1 && checks.starts == 1)
    }

    @Test(arguments: [ClaudeSessionError.notInstalled, .cannotLaunch("not executable")])
    func aSecondLookWithinAMinuteTriesNoStartWhenTheProgramDidNotStart(_ failure: ClaudeSessionError) async throws {
        checks.fails = failure
        let session = manager()
        let found = await session.checkAvailability()
        #expect(found == (failure == .notInstalled ? .notInstalled : .cannotStart))
        #expect(checks.starts == 1)
        uptime.pass(59)
        #expect(await lookAgain(session) == found)
        #expect(checks.starts == 1 && checks.count == 0)
    }

    @Test func twoLooksAtOnceRunOneCheck() async throws {
        let session = manager()
        let first = Task { await session.checkAvailability() }
        #expect(await Timing.eventually { checks.count == 1 })
        let second = Task { await session.checkAvailability() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(checks.starts == 1)
        try #require(checks.checks.first).exit(1)
        #expect(await first.value == .signedOut)
        #expect(await second.value == .signedOut)
        #expect(checks.starts == 1)
    }

    @Test func aSignedInResultIsKeptBeyondAMinute() async throws {
        let session = manager()
        #expect(try await look(session, starting: 1, exit: 0) == .ready)
        uptime.pass(61)
        #expect(await lookAgain(session) == .ready)
        uptime.pass(600)
        #expect(await lookAgain(session) == .ready)
        uptime.pass(8 * 3600)
        #expect(await lookAgain(session) == .ready)
        #expect(checks.count == 1 && checks.starts == 1)
        #expect(session.availability == .ready)
    }

    @Test func aNotSignedInResultIsLookedAtAgainAfterAMinute() async throws {
        let session = manager()
        #expect(try await look(session, starting: 1, exit: 1) == .signedOut)
        uptime.pass(59)
        #expect(await lookAgain(session) == .signedOut)
        uptime.pass(2)
        #expect(try await look(session, starting: 2, exit: 0) == .ready)
        #expect(checks.count == 2)
        uptime.pass(3600)
        #expect(await lookAgain(session) == .ready)
        #expect(checks.count == 2)
    }

    @Test func eachNotSignedInResultStandsForItsOwnMinute() async throws {
        let session = manager()
        #expect(try await look(session, starting: 1, exit: 1) == .signedOut)
        uptime.pass(61)
        #expect(try await look(session, starting: 2, exit: 1) == .signedOut)
        uptime.pass(59)
        #expect(await lookAgain(session) == .signedOut)
        uptime.pass(2)
        #expect(try await look(session, starting: 3, exit: 1) == .signedOut)
        #expect(checks.count == 3)
    }

    @Test func aNotInstalledResultIsLookedAtAgainAfterAMinute() async throws {
        checks.fails = .notInstalled
        let session = manager()
        #expect(await session.checkAvailability() == .notInstalled)
        #expect(checks.starts == 1)
        uptime.pass(61)
        checks.fails = nil
        #expect(try await look(session, starting: 1, exit: 0) == .ready)
        #expect(checks.starts == 2)
    }
}
