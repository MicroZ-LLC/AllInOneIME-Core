import Testing
@testable import AllInOneIMECore

struct GluedDraftFenceTests {
    static let said = "票價會根據時間而有所變動。建議參考官方網站。"
    static let body = "1. 票價大約在1200元左右\n2. 實際價格依班次而異\n3. 可於官方網站查詢最新資訊"
    static let glued = said + "```drafts\n" + body + "```"
    static let written = said + "\n```drafts\n" + body + "\n```"

    @Test func aBlockWhoseFencesEndALineIsReadAsOneOnItsOwnLines() {
        let glued = QuestionChat.Drafts.parse(Self.glued), written = QuestionChat.Drafts.parse(Self.written)
        #expect(glued.answer == Self.said && !glued.versions.isEmpty)
        #expect(glued.answer == written.answer && glued.versions == written.versions)
        #expect(Converter.lines(Self.glued, drafts: true) == Converter.lines(Self.written, drafts: true))
    }

    @Test func noPrefixOfItShowsItsTag() {
        for end in Self.glued.indices {
            let sent = String(Self.glued[..<end])
            let shown = Converter.lines(sent, drafts: true, complete: false)
            let parsed = QuestionChat.Drafts.parse(shown, complete: false)
            #expect(!parsed.answer.contains("```d"), "\(sent.suffix(12)): \(parsed.answer)")
        }
    }

    @Test func otherTextWithBackticksStaysAsItIs() {
        for text in ["Run ```ls``` there.", "End with ```", "```swift\nlet a = \"```drafts\"\n```", "Say ```drafts``` to it.\nDone."] {
            #expect(QuestionChat.Drafts.parse(text).answer == text, "\(text)")
        }
    }
}
