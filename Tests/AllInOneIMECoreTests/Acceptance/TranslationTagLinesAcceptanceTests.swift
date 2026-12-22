import Testing
@testable import AllInOneIMECore

@Suite struct TranslationTagLinesAcceptanceTests {
    private func versions(_ text: String, isFinal: Bool = true) -> [CandidateLine] {
        CandidateParser.parse(text, isFinal: isFinal).versions
    }

    @Test(arguments: ["EN:\nHello", "EN:\r\nHello", "**EN:**\nHello", "EN：\n\nHello"])
    func aTagAloneOnItsLineTakesTheTextBelow(_ text: String) {
        #expect(versions(text) == [CandidateLine("Hello")])
    }

    @Test(arguments: ["NOTE: call me", "PS: see you", "注意：带钥匙"])
    func afterATagAloneTheNextLineIsItsTextEvenIfItLooksLikeATag(_ line: String) {
        #expect(versions("EN:\n" + line) == [CandidateLine(line)])
    }

    @Test func linesAfterATaggedOneBelongToIt() {
        let text = "EN: Dear Ann,\nthe meeting moved.\nEN: Hi Ann.\nPOLISH: 会议改期了，\n请知悉。"
        let result = CandidateParser.parse(text, isFinal: true)
        #expect(result.versions.map(\.text) == ["Dear Ann,\nthe meeting moved.", "Hi Ann."])
        #expect(result.rewrites.map(\.line.text) == ["会议改期了，\n请知悉。"])
    }

    @Test func aTranslationOfSeveralLinesStaysOneTranslation() {
        let result = CandidateParser.parse("JA:\nお疲れさまです。\nまた明日。", isFinal: true, output: nil,
                                           translations: [OutputLanguage("ja")])
        #expect(result.translations.map(\.line.text) == ["お疲れさまです。\nまた明日。"])
    }

    @Test func textAfterABlankLineStillBelongsToTheTaggedTextBeforeIt() {
        #expect(versions("EN: First paragraph.\n\nSecond paragraph.").map(\.text) == ["First paragraph.\nSecond paragraph."])
    }

    @Test func aNumberedListInATextKeepsItsNumbers() {
        #expect(versions("EN: Please:\n1. open it\n2. close it").map(\.text) == ["Please:\n1. open it\n2. close it"])
    }

    @Test func linesAfterAnIgnoredTagAreIgnored() {
        #expect(versions("EN: Hello.\nZH: 你好\n再见").map(\.text) == ["Hello."])
    }

    @Test func wordsBeforeTheFirstTagAreNotAVersion() {
        #expect(versions("Sure, here it is:\nEN: OK.").map(\.text) == ["OK."])
    }

    @Test(arguments: ["```", "```text"])
    func aFenceAroundTheLinesIsNoPartOfAText(_ fence: String) {
        #expect(versions(fence + "\nEN: One.\nEN: Two.\n```").map(\.text) == ["One.", "Two."])
    }

    @Test(arguments: [
        ("EN: Hello\n", "Hello"), ("EN: Hello\nwor", "Hello"), ("EN: Hello\nworld\n", "Hello\nworld"), ("EN: Hello\nEN", "Hello"),
    ])
    func whileStreamingATextIsUnfinishedUntilTheNextTagBegins(_ text: String, _ shown: String) {
        #expect(versions(text, isFinal: false) == [CandidateLine(shown, isComplete: false)])
    }

    @Test func aFinishedTextNeverChanges() {
        let answer = "EN: Dear Ann,\nthe meeting moved.\n\nSee you.\nEN:\nHi Ann.\nBye."
        let final = versions(answer).map(\.text)
        #expect(final == ["Dear Ann,\nthe meeting moved.\nSee you.", "Hi Ann.\nBye."])
        for end in answer.indices {
            let finished = versions(String(answer[..<end]), isFinal: false).filter(\.isComplete).map(\.text)
            #expect(finished == Array(final.prefix(finished.count)), "\(String(answer[..<end]).debugDescription)")
        }
    }

    @Test func aCutOffAnswerStillDropsTheUnfinishedText() {
        let result = Converter.finalResult("EN: Dear Ann,\nthe meeting moved.\nEN: Hi\nthe mee", stopReason: "max_tokens")
        #expect(result.versions == [CandidateLine("Dear Ann,\nthe meeting moved.")])
    }
}
