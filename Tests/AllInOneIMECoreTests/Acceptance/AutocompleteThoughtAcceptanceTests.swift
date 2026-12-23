import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteThoughtAcceptanceTests {
    typealias Form = AutocompleteForm

    static let thoughts = [
        "<think>\nA day fits.\n</think>", "<reasoning>The user wants a later day.</reasoning>", "<thinking>A day fits. Or a month?</thinking>",
    ]
    static let unended = ["<think>", "<think>A day fits. Or", "\n<reasoning>\nThe user wants a later day.\nA weekday?"]
    static let naming = "<reasoning>I put it between \(AutocompleteForm.opening) and \(AutocompleteForm.closing).</reasoning>"

    @Test(arguments: thoughts)
    func aThoughtInFrontOfTheAnswerIsPassedOver(_ thought: String) async throws {
        for front in ["", "\n ", "Let me see. "] {
            try await Form.expect(front + thought + Form.sentence, Form.sentence)
            try await Form.expect(front + thought + "\n\n" + Form.sentence, Form.sentence)
            try await Form.expect(front + thought + Form.marked(Form.words), Form.words)
        }
    }

    @Test(arguments: thoughts)
    func aThoughtBehindTheAnswerIsPassedOver(_ thought: String) async throws {
        for space in ["\n", " "] { try await Form.expect(Form.sentence + space + thought, Form.sentence) }
        for answer in [Form.words + Form.closing, Form.marked(Form.words)] { try await Form.expect(answer + "\n" + thought, Form.words) }
    }

    @Test(arguments: thoughts)
    func aThoughtBetweenTheMarksIsPassedOver(_ thought: String) async throws {
        try await Form.expect(Form.marked(thought + Form.words), Form.words)
        try await Form.expect(Form.marked("\n" + thought + "\n" + Form.words + "\n"), Form.words)
        try await Form.expect(Form.marked(thought), nil)
    }

    @Test(arguments: unended)
    func aThoughtWithoutAnEndOffersNothing(_ thought: String) async throws {
        for answer in [thought, Form.opening + thought, Form.marked(thought)] { try await Form.expect(answer, nil) }
        for closed in Self.thoughts { try await Form.expect(closed + "\n" + thought, nil) }
    }

    @Test(arguments: unended)
    func theWordsInFrontOfAThoughtWithoutAnEndAreOffered(_ thought: String) async throws {
        try await Form.expect(Form.words + " " + thought, Form.words)
    }

    @Test(arguments: unended)
    func theReadingGoesOnWhileAThoughtIsOpen(_ thought: String) {
        for start in ["", Form.opening] + Self.thoughts.map({ $0 + "\n" }) {
            let answer = start + thought
            for end in answer.indices {
                let read = String(answer[...end])
                #expect(!Autocomplete.isEnough(read), "\(read.debugDescription)")
            }
        }
    }

    @Test(arguments: ["", "A day fits. ", "```\n"])
    func aThoughtThatNamesTheMarksIsPassedOver(_ front: String) async throws {
        try await Form.expect(front + Self.naming + Form.marked(Form.words), Form.words)
        try await Form.expect(front + Self.naming + Form.sentence, Form.sentence)
    }

    @Test func aThoughtThatNamesTheMarksBehindTheAnswerIsPassedOver() async throws {
        try await Form.expect(Form.sentence + "\n" + Self.naming, Form.sentence)
        try await Form.expect(Form.marked(Form.words) + "\n" + Self.naming, Form.words)
    }

    @Test func anAnswerThatWritesAboutTheTagsStaysWhole() async throws {
        let (both, end) = (" use <think> and </think> around it.", " </think> at the end.")
        try await Form.expect(Form.marked(both), both, before: "To hide the plan,")
        try await Form.expect(Form.marked(end), end, before: "Then write")
    }

    static let less = "Remember that 2 < 3 and", more = " 5 is more than 4"

    @Test(arguments: thoughts)
    func aLessThanSignBeforeTheCaretLetsNoThoughtThrough(_ thought: String) async throws {
        try await Form.expect(thought + Self.more + ".", Self.more + ".", before: Self.less)
        try await Form.expect(Self.more + ".\n" + thought, Self.more + ".", before: Self.less)
        try await Form.expect(String(thought.prefix(20)), nil, before: Self.less)
    }

    @Test func aLessThanSignBeforeTheCaretLetsNoMarkThrough() async throws {
        try await Form.expect(Form.marked(Self.more), Self.more, before: Self.less)
        try await Form.expect("Numbers fit. " + Form.marked(Self.more) + " That is all.", Self.more, before: Self.less)
        for count in 2..<Form.opening.count {
            let shown = Autocomplete.trimmed("Numbers fit. " + Form.opening.prefix(count), before: Self.less)
            #expect(shown == nil, "\(count) characters of the first mark")
        }
        for count in 1..<Form.closing.count {
            let shown = Autocomplete.trimmed(Form.opening + Self.more + Form.closing.prefix(count), before: Self.less)
            #expect(shown == Self.more, "\(count) characters of the closing mark")
        }
    }

    @Test(arguments: thoughts)
    func inAFieldAThoughtIsNeverSeen(_ thought: String) async {
        await withInterfaceLanguage("en") {
            for answer in [thought + Form.sentence, Form.sentence + "\n" + thought, Form.marked(thought + Form.sentence)] {
                Form.expectInAField(answer, Form.sentence)
            }
        }
    }
}
