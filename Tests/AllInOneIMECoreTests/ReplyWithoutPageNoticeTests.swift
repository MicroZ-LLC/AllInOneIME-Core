import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct ReplyWithoutPageNoticeTests {
    typealias Off = FrontContextOffAcceptanceTests
    typealias Notice = ReplyWithoutContextNoticeAcceptanceTests

    @Test func aPageWithNothingToReadSaysNoConversationWasRead() async throws {
        try await Features.$frontContextInTests.withValue(false) {
            let field = Off.ChromeField(page: PageContext(url: "https://example.com", title: "Blank"))
            _ = try #require(await field.replyRequest(), "nothing was sent")
            try Notice.expectNotice(in: Notice.notices(field.host), told: true, "a page with nothing to read")
        }
    }
}
