import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteNamedMarksAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let unclosed = [
        (Said(Form.before, "I have to give the next words in \(Form.opening) tags. A day would"), Form.sentence),
        (Said(Form.before, "The words go into \(Form.opening) and a weekday fits best"), Form.sentence),
        (Said(Form.before, "Here it is: \(Form.opening) next Wednesday"), Form.sentence),
        (Said(Form.before, "1. \(Form.opening) next Wednesday?"), Form.sentence),
        (Said("这周五晚上我们", "接下来的内容写在 \(Form.opening) 标记里，最可能是一起吃饭"), "一起去吃火锅吧？"),
    ]

    static func naming(_ between: String) -> String { "It goes between \(Form.opening)\(between)\(Form.closing). " }

    @Test(arguments: unclosed)
    func aLeadInWhoseMarkIsNeverClosedOffersNothing(_ said: Said, _ words: String) async throws {
        try await Form.expect(said.answer, nil, before: said.before)
        for count in 1..<Form.closing.count {
            let shown = said.shown(as: said.answer + Form.closing.prefix(count))
            #expect(shown == nil, "\(count) characters of the closing mark")
        }
    }

    @Test(arguments: unclosed)
    func thePairBehindTheEndOfTheThoughtIsShown(_ said: Said, _ words: String) async throws {
        for end in ["</think>", "\n</reasoning>\n\n"] {
            try await Form.expect(said.answer + end, nil, before: said.before)
            for rest in ["", " That is all."] {
                try await Form.expect(said.answer + end + Form.marked(words) + rest, words, before: said.before)
            }
        }
    }

    @Test(arguments: ["and", "or", "to", "&", "/", "…", "...", "和", "与", "及", "到", "、"])
    func aPairThatOnlyNamesTheMarksIsPassedOver(_ word: String) async throws {
        for naming in [Self.naming(" \(word) "), Self.naming(word)] {
            for answer in [naming, naming + "A day would fit"] { try await Form.expect(answer, nil) }
            try await Form.expect(naming + Form.marked(Form.words), Form.words)
            try await Form.expect(naming + "A day fits best.\n" + Form.marked(Form.sentence) + " That is all.", Form.sentence)
            try await Form.expect(naming + naming + Form.marked(Form.words), Form.words)
        }
    }

    @Test func behindAPairThatNamesTheMarksAnEmptyPairStillOffersNothing() async throws {
        let answer = Self.naming(" and ") + Form.marked("")
        for rest in ["", Form.marked(Form.words)] { try await Form.expect(answer + rest, nil) }
        #expect(try await Form.offered([Self.naming(" and "), Form.marked("")], stop: "refusal") == nil)
    }

    @Test func theReadingEndsAtTheRealPairAndNotBefore() async throws {
        #expect(try await Form.offered([Self.naming(" and "), Form.marked(Form.words)], stop: "refusal") == Form.words)
    }

    @Test func inAChineseTextTheRealPairCountsToo() async throws {
        let naming = "我把它放在 \(Form.opening) 和 \(Form.closing) 之间。", before = "这周五晚上我们", words = "一起去吃火锅吧？"
        try await Form.expect(naming, nil, before: before)
        try await Form.expect(naming + Form.marked(words), words, before: before)
    }

    @Test(arguments: ["", "\n", "- ", "> ", "**", "```\n", "…"])
    func signsWithoutALetterInFrontOfTheMarkAreNoLeadIn(_ front: String) async throws {
        for answer in [Form.opening + Form.words, Form.marked(Form.words)] { try await Form.expect(front + answer, Form.words) }
    }

    @Test(arguments: ["```text\n", "```text\r\n", "\n```markdown\n"])
    func aFenceLineWithItsLanguageIsNoLeadIn(_ fence: String) async throws {
        for answer in [Form.words, "\n" + Form.sentence] {
            let shown = answer.trimmingCharacters(in: .newlines)
            for end in ["", Form.closing, "\n" + Form.closing + "\n```"] { try await Form.expect(fence + Form.opening + answer + end, shown) }
        }
        #expect(try await Form.offered([fence, Form.opening, Form.sentence, " I can"], stop: "refusal") == Form.sentence)
        try await Form.expect("Here it is:\n" + fence + Form.opening + Form.words, nil)
    }

    @Test func onTheDeviceNoMarksAreAskedForSoItIsReadAsBefore() async throws {
        let answer = "Here it is: " + Form.opening + Form.words
        #expect(Autocomplete.trimmed(answer, before: Form.before, onDevice: true) == Form.words)
        #expect(try await Form.offeredOnDevice(answer, before: Form.before) == Form.words)
    }

    @Test func inAFieldNothingOfTheLeadInIsSeen() async {
        await withInterfaceLanguage("en") {
            let (lead, naming) = (Self.unclosed[0].0.answer, Self.naming(" and "))
            for front in [lead + "</think>", naming] { Form.expectInAField(front + Form.marked(Form.sentence), Form.sentence) }
            let nothing = AutocompleteFormWalk(answer: "", before: "The total comes to ", next: "a")
            for answer in [lead, naming] {
                #expect(AutocompleteFormWalk(answer: answer, before: "The total comes to ", next: "a") == nothing, "\(answer)")
            }
        }
    }

    static let oneMark = [
        "I have to give the next words in \(Form.opening) tags. ", "I open with `\(Form.opening)` now. ",
        naming(" and ") + "I open with \(Form.opening) now. ",
    ]

    @Test(arguments: oneMark)
    func behindALeadInThatNamesOneMarkThePairIsShown(_ lead: String) async throws {
        for words in [Form.words, Form.sentence] { try await Form.expect(lead + Form.marked(words), words) }
    }

    static let signs = [("`", "`"), ("\"", "\""), ("“", "”"), ("'", "'"), ("**", "**"), ("(", ")"), ("「", "」")]

    @Test(arguments: signs)
    func marksNamedInCodeOrInQuotesArePassedOver(_ open: String, _ close: String) async throws {
        let naming = "It goes between \(open)\(Form.opening)\(close) and \(open)\(Form.closing)\(close). "
        try await Form.expect(naming, nil)
        try await Form.expect(naming + Form.marked(Form.words), Form.words)
    }

    @Test(arguments: ["與", "und", "et", "y", ",", "-"])
    func anotherWordOrSignBetweenTheNamedMarksIsPassedOver(_ word: String) async throws {
        try await Form.expect(Self.naming(" \(word) ") + Form.marked(Form.words), Form.words)
    }

    static func wordsOfTheInstruction() -> String? {
        let request = Prompt.autocompleteRequest(Autocomplete.Context(before: Form.before), app: nil)
        let parts = request.system.map(\.text).joined(separator: "\n").components(separatedBy: Form.opening).dropFirst()
        return parts.compactMap { $0.components(separatedBy: Form.closing).first }.first { !$0.isEmpty }
    }

    @Test func theInstructionsOwnWordsBetweenTheMarksArePassedOver() async throws {
        let pair = Form.marked(try #require(Self.wordsOfTheInstruction()))
        for naming in ["I have to answer in this form: \(pair). ", "The form is `\(pair)`. "] {
            try await Form.expect(naming, nil)
            try await Form.expect(naming + Form.marked(Form.words), Form.words)
        }
    }
}
