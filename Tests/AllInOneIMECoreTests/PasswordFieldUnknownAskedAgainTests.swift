import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct PasswordFieldUnknownAskedAgainTests {
    private static let editor = "com.example.editor"

    private final class Rig {
        let host: FakeHost
        let reads = Locked(initialState: 0)

        init(secure: Bool = false) {
            var services = SessionServices(loadSettings: { Config.default })
            services.frontContextAllowed = { true }
            services.secureInputActive = { secure }
            host = FakeHost(services: services)
            host.app = PasswordFieldUnknownAskedAgainTests.editor
            host.cannotTellPasswordField = true
            let counter = reads
            host.session.services.frontContext = { _ in
                { @Sendable in
                    counter.withLock { $0 += 1 }
                    return FrontContext(app: "Chat", source: .conversation(name: "me", messages: ["Alice: lunch at 12?"]))
                }
            }
            host.focus()
        }

        var session: InputSession { host.session }

        func answer(_ told: Bool?, focus: Int? = nil) {
            host.send(.passwordField(told, focus: focus ?? session.fieldSession))
        }

        func settle() async {
            try? await Task.sleep(nanoseconds: 300_000_000)
        }

        var readCount: Int { reads.withLock { $0 } }
    }

    @Test func unknownFirstAnswerIsAskedAgainAndTheConversationIsRead() async throws {
        let rig = Rig()
        rig.answer(nil)
        try #require(rig.session.passwordField == .unknown && rig.host.passwordFieldReads == 1)
        rig.session.readFront(1)
        #expect(rig.host.passwordFieldReads == 2, "asked \(rig.host.passwordFieldReads) times")
        rig.answer(false)
        rig.session.readFront(1)
        await rig.settle()
        #expect(rig.session.passwordField == .no)
        #expect(rig.readCount == 1, "read \(rig.readCount) times")
    }

    @Test func unknownThenPasswordIsStillRefused() async throws {
        let rig = Rig()
        rig.answer(nil)
        try #require(rig.session.passwordField == .unknown)
        rig.session.readFront(1)
        #expect(rig.host.passwordFieldReads == 2, "asked \(rig.host.passwordFieldReads) times")
        rig.answer(true)
        rig.session.readFront(1)
        await rig.settle()
        #expect(rig.session.passwordField == .yes)
        #expect(rig.readCount == 0, "a password field was read")
    }

    @Test func unknownTwiceIsRefusedWithoutALoop() async throws {
        let rig = Rig()
        rig.answer(nil)
        try #require(rig.session.passwordField == .unknown)
        rig.session.readFront(1)
        #expect(rig.host.passwordFieldReads == 2, "asked \(rig.host.passwordFieldReads) times")
        rig.answer(nil)
        rig.session.readFront(2)
        await rig.settle()
        #expect(rig.session.passwordField == .unknown)
        #expect(rig.readCount == 0)
        #expect(rig.host.passwordFieldReads <= 3, "asked \(rig.host.passwordFieldReads) times")
    }

    @Test func secureInputStillRefusesWithoutAsking() async throws {
        let rig = Rig(secure: true)
        rig.answer(nil)
        let before = rig.host.passwordFieldReads
        rig.session.readFront(1)
        await rig.settle()
        #expect(rig.host.passwordFieldReads == before)
        #expect(rig.readCount == 0)
    }

    @Test func lateAnswerForAnOldFieldChangesNothing() async throws {
        let rig = Rig()
        rig.answer(nil)
        try #require(rig.session.passwordField == .unknown)
        let old = rig.session.fieldSession
        rig.host.focus()
        rig.answer(nil)
        rig.answer(false, focus: old)
        #expect(rig.session.passwordField == .unknown)
        rig.session.readFront(1)
        rig.answer(false, focus: old)
        await rig.settle()
        #expect(rig.session.passwordField == .unknown)
        #expect(rig.readCount == 0)
    }
}
