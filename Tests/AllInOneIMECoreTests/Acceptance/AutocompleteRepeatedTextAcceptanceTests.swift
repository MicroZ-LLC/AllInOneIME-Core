import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteRepeatedTextAcceptanceTests {
    typealias Form = AutocompleteForm
    typealias Said = AutocompleteOwnTaskAcceptanceTests.Said

    static let repeated = [
        Said("Can we please push the deadline for the big design review to", " next Wednesday afternoon?"),
        Said("I will be late today. We can", " start without me."),
        Said("Are you there? I can come over at", " noon if you like."),
        Said("今天的会议改到下午三点了。我们明天上午再把剩下的几个问题一起", "讨论一下吧。"),
        Said("这个项目的进度比我们原来计划的要慢一些所以我想和大家商量一下能不能把", "截止日期往后推一周？"),
    ]

    static func expect(_ repeated: String, _ said: Said, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let answer = repeated + said.answer
        try await Form.expectWithTheMarksAndWithout(answer, said.answer, before: said.before, sourceLocation: sourceLocation)
        try await Form.expect(Form.opening + answer, said.answer, before: said.before, sourceLocation: sourceLocation)
    }

    @Test(arguments: repeated)
    func onlyWhatFollowsTheRepeatedTextIsShown(_ said: Said) async throws {
        for front in ["", " ", "\n"] { try await Self.expect(front + said.before, said) }
    }

    @Test(arguments: repeated)
    func theRepeatedTextAloneOffersNothing(_ said: Said) async throws {
        for end in ["", "\n"] { try await Form.expectWithTheMarksAndWithout(said.before + end, nil, before: said.before) }
    }

    @Test func theLastPartOfALongTextCountsAsRepeatedToo() async throws {
        let last = "Now I think that we can", before = String(repeating: "We talked about it for a while. ", count: 8) + last
        for repeated in [String(before.suffix(200)), last] { try await Self.expect(repeated, Said(before, " start.")) }
    }

    static let long = [
        (Said(repeated[1].before, " start with the agenda and then go through the open points one by one until noon"),
         " start with the agenda and then go through the open points one"),
        (Said(repeated[3].before, "继续讨论因为大家都很忙所以我们最好提前把资料准备好并且发给所有人"),
         "继续讨论因为大家都很忙所以我们最好提前把资料准备好"),
    ]

    @Test(arguments: long)
    func behindTheRepeatedTextTheLimitIsAsEver(_ said: Said, _ shown: String) async throws {
        try await Form.expectWithTheMarksAndWithout(said.before + said.answer, shown, before: said.before)
        let pieces = [Form.opening, said.before] + said.answer.map(String.init)
        #expect(try await Form.offered(pieces, before: said.before, stop: "refusal") == shown)
    }

    @Test(arguments: repeated[...2])
    func aSentenceBehindTheRepeatedTextEndsTheReading(_ said: Said) async throws {
        let pieces = [Form.opening, said.before, said.answer, " Let me know."]
        #expect(try await Form.offered(pieces, before: said.before, stop: "refusal") == said.answer)
    }

    @Test(arguments: repeated[...1])
    func inAFieldOnlyWhatFollowsGoesIn(_ said: Said) async {
        await withInterfaceLanguage("en") {
            let answer = said.before + said.answer
            for form in [answer, Form.marked(answer)] { Form.expectInAField(form, said.answer, before: said.before) }
        }
    }

    static let severalLines = [
        Said("Hi Bob,\nI will be late today. We can", " start without me."),
        Said("Hi Bob,\n\nThanks for the report. I think we can", " push it to Friday."),
        Said("大家好，\n今天的会议改到下午三点了。我们可以", "晚点再过来。"),
    ]

    @Test(arguments: severalLines)
    func aRepeatedTextOfSeveralLinesIsPassedOver(_ said: Said) async throws { try await Self.expect(said.before, said) }

    @Test(arguments: severalLines)
    func onALineOfItsOwnWhatFollowsTheRepeatedLinesIsShownWhole(_ said: Said) async throws {
        try await Self.expect(said.before + "\n", said)
        try await Form.expectWhereverAPieceEnds(said.before + "\n" + said.answer, said.answer, before: said.before)
    }

    @Test(arguments: [Said("嗯。", "这个方案可以。"), Said("好！", "就这么定了。"), Said("啊？", "你说什么？")])
    func aRepeatedSentenceOfOneCharacterIsPassedOver(_ said: Said) async throws { try await Self.expect(said.before, said) }

    static let otherwiseWritten = [
        (Said("Tomorrow morning works, let’s", "Tomorrow morning works, let's meet at nine."), " meet at nine."),
        (Said("Tomorrow morning works, let's", "Tomorrow morning works, let’s meet at nine."), " meet at nine."),
        (Said("i think we should", "I think we should wait until Friday."), " wait until Friday."),
    ]
    static let oneWord = [
        (Said("Thanks", "Thanks for your help!"), " for your help!"), (Said("See you then. Thanks", "thanks for your help!"), " for your help!"),
        (Said("Tomorrow morning works, let's", "let's 9:30 call."), " 9:30 call."),
        (Said("Tomorrow morning works, let’s", "let's 9:30 call."), " 9:30 call."),
        (Said("Please", "Please send me the file."), " send me the file."), (Said("Just", "Just checking in."), " checking in."),
        (Said("Many", "Many thanks for your help."), " thanks for your help."),
    ]

    @Test(arguments: otherwiseWritten + oneWord)
    func aRepeatedEndIsLeftOutAlsoWithAnotherApostropheOrCapitalOrAsOneWord(_ said: Said, _ rest: String) async throws {
        try await Form.expectHoweverItComes(said.answer, rest, before: said.before)
    }

    @Test(arguments: [Said("It is very", "very good."), Said("I think that", "that is fine."), Said("It was really", "really good.")])
    func aWordThatIsOftenSaidTwiceStays(_ said: Said) async throws {
        try await Form.expectHoweverItComes(said.answer, " " + said.answer, before: said.before)
    }

    @Test func aRepeatedTextInQuotesIsPassedOver() async throws {
        for (said, open, close) in [(Self.repeated[0], "\"", "\""), (Self.repeated[1], "“", "”"), (Self.repeated[3], "「", "」")] {
            for answer in [open + said.before + said.answer + close, open + said.before + close + said.answer] {
                try await Form.expectWithTheMarksAndWithout(answer, said.answer, before: said.before)
            }
        }
    }
}
