import Testing
@testable import AllInOneIMECore

private final class Field {
    private var caretText = CaretText()

    var before: String? { caretText.before }

    @discardableResult
    func saw(text: String?, caret: Int?) -> Bool { caretText.saw(text: text, caret: caret) }
    func put(_ text: String) { caretText.put(text) }
    func deletedBack() { caretText.deletedBack() }
    func lineStarted() { caretText.lineStarted() }
    func lost() { caretText.lost() }
    func ourInsertCame() { caretText.ourInsertCame() }
    func wasClicked() { caretText.wasClicked() }
    func wordEnded() { caretText.wordEnded() }
}

@Suite struct CaretTextTests {
    @Test func whatTheFieldTellsDecidesOverWhatWasTyped() {
        let text = Field()
        text.put("我们")
        #expect(!text.saw(text: "我们https://a.com/文档", caret: 18))
        #expect(text.before == "我们https://a.com/文档")
        text.put("用")
        #expect(text.before == "我们https://a.com/文档用")
    }

    @Test func aFieldThatShowsLessThanWasTypedStillFollows() {
        let text = Field()
        text.put("我们用")
        #expect(text.saw(text: "们用", caret: 3))
        #expect(!text.saw(text: "", caret: 0), "the app emptied it")
        #expect(text.before == "")
    }

    @Test func noTextBeforeACaretFurtherInIsTextNotTold() {
        let text = Field()
        #expect(!text.saw(text: "", caret: 5))
        #expect(text.before == nil)
    }

    @Test func aCaretWhereTheLastInsertLeftItKeepsWhatIsKnown() {
        let text = Field()
        #expect(text.saw(text: nil, caret: 0))
        text.put("我😀")
        #expect(text.saw(text: nil, caret: 3) && text.before == "我😀")
        text.deletedBack()
        #expect(text.saw(text: nil, caret: 1) && text.before == "我")
        #expect(!text.saw(text: nil, caret: 9) && text.before == nil)
        text.put("们")
        #expect(text.saw(text: nil, caret: 10) && text.before == nil, "what stands before the fragment is unknown")
    }

    @Test func aFragmentIsKnownOnceItsRunBeginsInIt() {
        let text = Field()
        text.lost()
        text.put("文档")
        #expect(text.before == nil)
        text.put(" ")
        #expect(text.before == nil, "the run before the space is what an edge there is judged by")
        text.put("我们")
        #expect(text.before == "文档 我们")
        text.deletedBack()
        text.deletedBack()
        text.deletedBack()
        #expect(text.before == nil)
    }

    @Test func aNewLineStartsKnownWhetherTheFieldEmptiedOrNot() {
        for caret in [0, 3] {
            let text = Field()
            text.saw(text: nil, caret: 0)
            text.put("我们")
            text.lineStarted()
            #expect(text.saw(text: nil, caret: caret) && text.before == "", "\(caret)")
        }
    }

    @Test func nothingIsKnownAfterAClickUntilTheNextInsert() {
        let text = Field()
        text.put("我们")
        text.wasClicked()
        text.saw(text: "我们", caret: 2)
        #expect(text.before == nil)
        text.put("用")
        #expect(text.before == "我们用")
    }

    @Test func onlyAWordRightAfterOurInsertIsJudgedAlone() {
        let text = Field()
        text.ourInsertCame()
        text.saw(text: "https://a.com/", caret: 14)
        #expect(text.before == "https://a.com/")
        text.put("Bedrock")
        #expect(text.before == "Bedrock")
        text.put("的")
        #expect(text.before == "https://a.com/Bedrock的")
    }

    @Test func noMoreThanTheScannedCharactersAreKept() {
        let text = Field()
        text.saw(text: String(repeating: "我", count: 900), caret: 900)
        #expect(text.before?.count == AutoLanguage.scanned)
        text.wordEnded()
        text.put(String(repeating: "们", count: 300))
        #expect(text.before?.count == AutoLanguage.scanned)
    }
}
