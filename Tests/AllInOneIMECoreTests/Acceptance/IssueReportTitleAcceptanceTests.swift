import Testing
@testable import AllInOneIMECore

@Suite struct IssueReportTitleAcceptanceTests {
    static let title = "Panel stays open after Shift Return"
    static let body = "### What happened\n\nThe panel stayed on screen.\n\n### What you expected\n\nIt closes."
    static let wellFormed = "Title: \(title)\n\n\(body)"

    static let marked: [String] = ["Title：\(title)", "**Title:** \(title)", "Title : \(title)", "Title:\n\(title)"]
        .map { "\($0)\n\n\(body)" }
    static let surrounded: [String] = [
        "```\n\(wellFormed)\n```",
        "```markdown\n\(wellFormed)\n```",
        "```\n\(wellFormed)",
        "Here is the bug report.\n\(wellFormed)",
        "Here is the bug report:\n\n\(wellFormed)",
        "Sure.\n\n```\n\(wellFormed)\n```",
    ]

    @Test(arguments: marked + surrounded)
    func everyWayOfWritingTheTitleGivesTheSameReport(_ answer: String) {
        let parsed = IssueDraft.parse(answer)
        #expect(parsed.title == Self.title)
        #expect(parsed.body == Self.body)
    }

    @Test func withNoTitleLineTheFirstSentenceStaysTheTitle() {
        let parsed = IssueDraft.parse("Here is the bug report.\n\n" + Self.body)
        #expect(parsed == ("Here is the bug report.", Self.body))
    }

    @Test func aTitleLineBelowAHeadingIsBody() {
        let answer = Self.body + "\nTitle: not this one"
        #expect(IssueDraft.parse(answer) == ("", answer))
    }
}
