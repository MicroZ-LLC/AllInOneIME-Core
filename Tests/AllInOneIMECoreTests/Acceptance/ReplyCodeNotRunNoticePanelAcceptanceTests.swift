import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ReplyCodeNotRunNoticePanelAcceptanceTests {
    typealias Rig = ReplyCodeNotRunNoticeRig
    typealias Off = FrontContextOffAcceptanceTests

    static func noWindowRead(pasting text: String) async throws -> FakeHost {
        let field = ReplyFixRig.Field(ReplyFixRig.Shell(nil), config: Rig.config(), english: true)
        try Rig.paste(text, into: field.host)
        try #require(await ReplyFixRig.returnAndAgain(field), "nothing was sent")
        try #require(await field.settle { Rig.isAnswered(field.host) }, "no answer")
        return field.host
    }

    static func pageRead(_ page: PageContext, pasting text: String, commands: [Command]? = nil) async throws -> FakeHost {
        let field = Off.ChromeField(page: page, config: Rig.config())
        if let commands { field.host.composer.commands = commands }
        try Rig.paste(text, into: field.host)
        field.host.press(FakeHost.enter)
        try #require(await field.settle { Rig.isAnswered(field.host) }, "no answer")
        try #require(field.pageReads.withLock { $0 } == 1, "the premise: the page wasn't read")
        return field.host
    }

    static let blank = PageContext(url: "https://example.com", title: "Blank")

    @Test(arguments: Rig.pastedCode)
    func withNoWindowReadCodeLeftAsTextIsTheNoticeSeen(_ pasted: String) async throws {
        try await Features.$frontContextInTests.withValue(true) {
            try Rig.expectOnlyCodeNotRun(try await Self.noWindowRead(pasting: pasted))
        }
    }

    @Test(arguments: Rig.pastedCode)
    func withNothingOnThePageCodeLeftAsTextIsTheNoticeSeen(_ pasted: String) async throws {
        try await Features.$frontContextInTests.withValue(false) {
            try Rig.expectOnlyCodeNotRun(try await Self.pageRead(Self.blank, pasting: pasted))
        }
    }

    @Test func withNothingOnThePageCodeLeftBesideACommandThatRunsIsTheNoticeSeen() async throws {
        let commands = Command.catalog([CommandExamples.python], plugins: [ComposerTests().calculatorPlugin])
        try await Features.$frontContextInTests.withValue(false) {
            let host = try await Self.pageRead(Self.blank, pasting: "it is @calculator 1200*12 and @py 1", commands: commands)
            try Rig.expectOnlyCodeNotRun(host)
        }
    }

    @Test func aPageReadLeavesTheNoticeOfCodeLeftAsText() async throws {
        try await Features.$frontContextInTests.withValue(false) {
            try Rig.expectOnlyCodeNotRun(try await Self.pageRead(Off.article, pasting: Rig.pastedCode[0]))
        }
    }

    @Test func withNoWindowReadPastedWordsSayNoConversationWasRead() async throws {
        try await Features.$frontContextInTests.withValue(true) {
            try Rig.expectOnlyNoConversation(try await Self.noWindowRead(pasting: Rig.pastedWords))
        }
    }

    @Test func withNothingOnThePagePastedWordsSayNoConversationWasRead() async throws {
        try await Features.$frontContextInTests.withValue(false) {
            try Rig.expectOnlyNoConversation(try await Self.pageRead(Self.blank, pasting: Rig.pastedWords))
        }
    }
}
