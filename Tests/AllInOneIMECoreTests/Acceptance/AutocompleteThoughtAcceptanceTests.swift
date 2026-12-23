import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteThoughtAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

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

    static let aboutTheTags = [
        Said("To hide the plan,", " use <think> and </think> around it."), Said("Then write", " </think> at the end."),
        Said("You should", " wrap the plan in <think> and </think>"), Said("It opens", " either with <think> or </think>"),
        Said("请把思路", "放进 <think> 和 </think>"), Said("You can", " use the <think> tag in the prompt."),
    ]

    @Test(arguments: aboutTheTags)
    func anAnswerThatWritesAboutTheTagsStaysWhole(_ said: Said) async throws {
        try await Form.expect(Form.marked(said.answer), said.answer, before: said.before)
    }

    @Test(arguments: thoughts)
    func aThoughtBehindTheWordsInsideTheMarksIsLeftOut(_ thought: String) async throws {
        for space in ["", " ", "\n"] {
            try await Form.expect(Form.marked(Form.words + space + thought), Form.words)
            try await Form.expect(Form.marked(Form.sentence + space + thought + "\n"), Form.sentence)
        }
    }

    @Test(arguments: thoughts, thoughts)
    func betweenTwoThoughtsTheAnswerIsShown(_ first: String, _ last: String) async throws {
        for space in ["", " ", "\n"] {
            let end = space + last
            try await Form.expect(first + Form.sentence + end, Form.sentence)
            for answer in [first + Form.words + end, first + Form.marked(Form.words) + end, Form.marked(first + Form.words + end)] {
                try await Form.expect(answer, Form.words)
            }
            let whole = Autocomplete.trimmed(first + Form.sentence + end, before: Form.before, onDevice: true)
            let read = try await Form.offeredOnDevice(first + Form.sentence + end, before: Form.before)
            #expect(whole == Form.sentence && read == Form.sentence, "on the device")
        }
        for answer in [first + last, Form.marked(first + last)] { try await Form.expect(answer, nil) }
    }

    @Test(arguments: thoughts, thoughts)
    func aThoughtWithoutItsBeginInFrontAndOneBehindArePassedOver(_ first: String, _ last: String) async throws {
        let first = String(first.drop { $0 != ">" }.dropFirst())
        for space in ["", " ", "\n"] { try await Form.expect(first + Form.sentence + space + last, Form.sentence) }
    }

    @Test(arguments: thoughts, thoughts)
    func aLeadInInFrontOfThoughtsOnBothSidesIsNotShown(_ first: String, _ last: String) async throws {
        for front in ["Let me see. ", "Here it is: "] {
            for space in ["", " ", "\n"] { try await Form.expect(front + first + Form.marked(Form.words) + space + last, Form.words) }
        }
    }

    @Test(arguments: thoughts, thoughts)
    func aThoughtInFrontOfTheMarksAndOneBehindTheWordsInsideArePassedOver(_ first: String, _ last: String) async throws {
        for space in ["", " ", "\n"] {
            for words in [Form.words, Form.sentence] { try await Form.expect(first + Form.marked(words + space + last), words) }
        }
    }

    @Test(arguments: thoughts, thoughts)
    func twoThoughtsBehindTheWordsInsideTheMarksAreLeftOut(_ first: String, _ last: String) async throws {
        for space in ["", " ", "\n"] { try await Form.expect(Form.marked(Form.words + space + first + space + last), Form.words) }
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
            let (behind, inside) = (Form.sentence + "\n" + thought, Form.marked(thought + Form.sentence))
            for answer in [thought + Form.sentence, behind, inside, Form.marked(behind), thought + behind] {
                Form.expectInAField(answer, Form.sentence)
            }
        }
    }
}
