import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FollowUpFront078ReplyPauseAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Rig = AskRowsRig

    static let chip = "Slack: conversation, 3 messages"
    static let pasted = "Are we still on for lunch tomorrow?"
    static let soon: TimeInterval = Suite.patience

    static func windowOnDraft(_ field: Field) -> Bool {
        if case .front(.ready)? = field.host.composer.attachment { return true }
        return false
    }

    @Test func bareReplyReadsTheWindowOnAPauseAndOneReturnSendsIt() async throws {
        let field = Field(Shell(Suite.conversation), app: Suite.slackApp)
        field.pick("reply")
        try #require(field.host.composer.draft == "@reply ", "\(field.host.composer.draft)")
        let read = await field.settle(Self.soon) { field.shell.reads == 1 && !field.host.composer.readingFrontContext }
        #expect(read, "the window wasn't read on the pause: read \(field.shell.reads), header \(field.header)")
        await field.wait(0.3)
        #expect(Self.windowOnDraft(field) && field.header.contains(Self.chip), "no chip naming the window: \(field.header)")
        #expect(field.model.requests.isEmpty, "sent on the pause, before a key: \(Rig.prompts(field))")
        let sent = await field.returnSends(timeout: Self.soon)?.prompt
        #expect(sent?.contains(Suite.marker) == true,
                "one ⏎ didn't send the window's text: \(sent ?? "nothing sent"); notices \(field.noticesSaid)")
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests: \(Rig.prompts(field))")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(!field.noticesSaid.contains { $0.localizedCaseInsensitiveContains("again") },
                "a second ⏎ asked for: \(field.noticesSaid)")
    }

    @Test func theReadWaitsForTheSessionsTypingPause() async {
        let field = Field(Shell(Suite.conversation), app: Suite.slackApp) { $0.session.services.frontPause = 1.2 }
        field.pick("reply")
        #expect(field.host.composer.draft == "@reply ", "\(field.host.composer.draft)")
        await field.wait(0.6)
        #expect(field.shell.asks == 0 && field.shell.reads == 0,
                "read before the pause went by: asked \(field.shell.asks), read \(field.shell.reads)")
        let read = await field.settle(Self.soon) { field.shell.reads == 1 }
        #expect(read, "the window wasn't read after the pause: read \(field.shell.reads), header \(field.header)")
        #expect(field.model.requests.isEmpty, "sent without a key: \(Rig.prompts(field))")
    }

    enum When: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case rightAfterPicking = "pasted right after picking @reply"
        case whileTheReadIsInFlight = "pasted while the window's read is in flight"
        var testDescription: String { rawValue }
    }

    @Test(arguments: When.allCases)
    func pastedTextStillReplacesTheWindow(when: When) async throws {
        let inFlight = when == .whileTheReadIsInFlight
        let field = Field(Shell(Suite.conversation, held: inFlight), app: Suite.slackApp)
        defer { field.shell.letGo(2) }
        field.host.clipboard = .text(Self.pasted)
        field.pick("reply")
        if inFlight {
            try #require(await field.settle(Self.soon) { field.shell.reads == 1 },
                         "the window's read never started on the pause: asked \(field.shell.asks)")
        }
        field.press(FakeHost.controlV)
        #expect(await field.settle(Self.soon) { field.header.contains { $0.contains("Copied message") } }, "not attached: \(field.header)")
        if inFlight { field.shell.letGo() }
        await field.wait(Rig.quiet)
        #expect(field.header.contains { $0.contains("Copied message") }, "the pasted message was replaced: \(field.header)")
        #expect(!field.header.contains(Self.chip), "the window's chip beside the pasted message: \(field.header)")
        let sent = await field.returnSends(timeout: Self.soon)?.prompt
        #expect(sent?.contains("lunch tomorrow") == true, "the pasted message didn't go: \(sent ?? "nothing sent")")
        #expect(sent?.contains(Suite.marker) == false, "the window went along with the pasted message: \(sent ?? "nothing sent")")
        #expect(field.shell.asks == (inFlight ? 1 : 0), "asked \(field.shell.asks) times")
    }
}
