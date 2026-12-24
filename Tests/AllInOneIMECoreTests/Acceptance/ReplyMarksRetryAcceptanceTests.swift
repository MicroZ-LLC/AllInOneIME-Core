import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyMarksRetryAcceptanceTests {
    typealias Marks = ReplyMarksAcceptanceTests

    static let effort = TagOnlyAnswerAcceptanceTests.ownersTags
    static let thinking = "<thinking>Let me look at the window first.</thinking>"

    static func old(_ count: Int) -> [String] { (0..<count).map { "Old \($0 + 1)." } }
    static func new(_ count: Int) -> [String] { (0..<count).map { "New \($0 + 1)." } }

    static func expectNothingShownIsTakenAway(_ outcome: AppleAcceptance.Outcome, first: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        var all = false
        for update in Marks.updates(outcome) where !update.isFinal {
            let rows = update.result.versions, texts = rows.map(\.text)
            let news = rows.filter { $0.text.hasPrefix("N") }
            if news.isEmpty {
                if all { #expect(texts == Array(old(first).prefix(3)), "the first's replies went: \(texts)", sourceLocation: sourceLocation) }
                all = all || texts == Array(old(first).prefix(3)) && rows.allSatisfy(\.isComplete)
            } else {
                #expect(news.count == rows.count && news.filter(\.isComplete).count > first,
                        "the second's rows shown too early: \(rows)", sourceLocation: sourceLocation)
            }
        }
        #expect(all, "the first's replies were never all shown", sourceLocation: sourceLocation)
    }

    static func shownNew(_ outcome: AppleAcceptance.Outcome) -> [String] {
        Marks.updates(outcome).flatMap(\.result.versions).map(\.text).filter { $0.hasPrefix("N") }
    }

    static func halfway(_ closed: Int) -> String { Marks.marked(new(closed)) + "\n<reply>New half" }

    @Test(arguments: [1, 2, 4])
    func aSecondAnswerThatDoesNotWinIsNeverShown(_ first: Int) async {
        let closed = min(first, 2)
        let losing: [ReplyMarksModel.Step] = (0...closed).flatMap { count -> [ReplyMarksModel.Step] in
            [.failure(Self.halfway(count)), .cutOff(Self.halfway(count)), .answer(Marks.marked(Self.new(count)))]
        } + [.failure(""), .answer(""), .answer(Marks.unmarked), .answer(Self.effort)]
        for second in losing {
            let model = ReplyMarksModel([.answer(Marks.marked(Self.old(first))), second])
            let outcome = await Marks.ask(Marks.converter(model))
            #expect(Marks.rows(outcome) == Array(Self.old(first).prefix(3)), "\(second): \(outcome)")
            #expect(Self.shownNew(outcome).isEmpty, "\(second): \(Self.shownNew(outcome))")
            #expect(model.requests.count == 2, "\(second): \(model.requests.count) requests")
            Self.expectNothingShownIsTakenAway(outcome, first: first)
        }
    }

    @Test(arguments: [1, 2, 4])
    func aWellFormedSecondAnswerWaitsUntilItHasMoreClosedReplies(_ first: Int) async {
        let model = ReplyMarksModel([.answer(Marks.marked(Self.old(first))), .answer(Marks.marked(Self.new(3)))])
        let outcome = await Marks.ask(Marks.converter(model))
        #expect(Marks.rows(outcome) == Self.new(3), "\(outcome)")
        Self.expectNothingShownIsTakenAway(outcome, first: first)
    }

    @Test func aSecondAnswerThatWasShownIsNotTakenAwayWhenItEndsEarly() async {
        for second in [ReplyMarksModel.Step.failure(Self.halfway(2)), .cutOff(Self.halfway(2))] {
            let model = ReplyMarksModel([.answer(Marks.marked(Self.old(1))), second])
            let outcome = await Marks.ask(Marks.converter(model))
            Self.expectNothingShownIsTakenAway(outcome, first: 1)
            let final = Marks.rows(outcome) ?? []
            #expect(final == Self.new(2) || (final == Self.old(1) && Self.shownNew(outcome).isEmpty),
                    "\(second): \(final) after \(Self.shownNew(outcome))")
        }
    }

    @Test func afterAnAnswerWithoutMarksTheSecondStreamsAsUsual() async {
        let model = ReplyMarksModel([.answer(Marks.unmarked), .answer(Marks.marked(Self.new(3)))])
        let outcome = await Marks.ask(Marks.converter(model))
        let streamed = Marks.updates(outcome).filter { !$0.isFinal }.map(\.result.versions)
        for count in 1...3 {
            #expect(streamed.contains { $0.count == count && $0.last?.isComplete == false }, "row \(count) didn't grow: \(streamed)")
        }
        #expect(Marks.rows(outcome) == Self.new(3))
    }

    @Test(arguments: [effort, thinking, "\n" + effort + "\n" + thinking + "\n"])
    func aReplyThatIsOnlyAControlTagIsNoReply(_ tags: String) async {
        let answer = Marks.marked([tags, "B", "C"])
        let model = ReplyMarksModel([.answer(answer), .answer(answer), .answer(answer), .answer(Marks.wellFormed)])
        let converter = Marks.converter(model)
        let first = await Marks.ask(converter), second = await Marks.ask(converter)
        #expect(Marks.rows(first) == ["B", "C"], "\(first)")
        #expect(second.final?.fromCache == false && Marks.rows(second) == Marks.good, "\(second)")
        #expect(model.requests.count == 4, "\(model.requests.count) requests")
        let shown = (Marks.updates(first) + Marks.updates(second)).flatMap(\.result.versions).map(\.text)
        #expect(!shown.contains { $0.contains("<") || $0.contains("Let me") }, "\(shown)")
    }

    @Test func withOnlyControlTagsInTheRepliesThereIsNoRow() async {
        let answer = Marks.marked([Self.effort, Self.thinking, Self.effort])
        for steps in [[ReplyMarksModel.Step.answer(answer), .answer(answer)], [.cutOff(answer)]] {
            let model = ReplyMarksModel(steps)
            Marks.expectNoReply(await Marks.ask(Marks.converter(model)))
            #expect(model.requests.count == steps.count, "\(model.requests.count) requests")
        }
    }

    @Test func aControlTagTheUserAskedForIsText() async {
        let intent = "tell them to send \(Self.effort)"
        let replies = [Self.effort, "B", "C"]
        let asked = Prompt.replyMessage(ReplyContext(intent: intent))
        let earlier = Refinement.Turn(answer: ConversionResult(versions: [CandidateLine("A"), CandidateLine("B"), CandidateLine("C")]),
                                      instruction: intent)
        for (input, turns) in [(asked, []), (Marks.input, [earlier])] {
            let model = ReplyMarksModel([.answer(Marks.marked(replies))])
            let stream = Marks.converter(model).generate(.reply, input: input, app: Marks.apps[0], turns: turns)
            let outcome = await AppleAcceptance.outcome(stream, limit: .seconds(60))
            #expect(Marks.rows(outcome) == replies && model.requests.count == 1, "\(input): \(outcome), \(model.requests.count) requests")
        }
    }

    @Test func aReplyWithWordsAndATagStaysAsWritten() async {
        let replies = ["Set \(Self.effort) please.", "Well. \(Self.thinking) Sure.", "<b>Yes</b>"]
        let model = ReplyMarksModel([.answer(Marks.marked(replies))])
        let outcome = await Marks.ask(Marks.converter(model))
        #expect(Marks.rows(outcome) == replies && model.requests.count == 1, "\(outcome), \(model.requests.count) requests")
    }
}
