import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyMarksControlBlockAcceptanceTests {
    typealias Marks = ReplyMarksAcceptanceTests

    static let drafts = Marks.marked(["Draft 1", "Draft 2", "Draft 3"])
    static let real = Marks.marked(["A", "B", "C"])

    static let blocks = [
        ("<thinking>", "</thinking>"), ("<think>", "</think>"), ("<reasoning>", "</reasoning>"), ("<Thinking>", "</THINKING>"),
        ("<thinking type=\"long\">", "</thinking>"), ("<thinking>", "</thinking>"),
    ].map { "\($0.0)\nLet me see.\n\(drafts)\n\($0.1)" }

    static func expect(_ answer: String, gives rows: [String], requests: Int, sourceLocation: SourceLocation = #_sourceLocation) async {
        let model = ReplyMarksModel([.answer(answer), .answer(answer)])
        let outcome = await Marks.ask(Marks.converter(model))
        #expect((Marks.rows(outcome) ?? []) == rows, "\(answer.debugDescription): \(outcome)", sourceLocation: sourceLocation)
        #expect(model.requests.count == requests, "\(answer.debugDescription): \(model.requests.count) requests", sourceLocation: sourceLocation)
        let shown = Marks.updates(outcome).flatMap(\.result.versions).map(\.text)
        #expect(!shown.contains { $0.contains("D") || $0.contains("Let") }, "\(answer.debugDescription): \(shown)", sourceLocation: sourceLocation)
        expectEveryPrefix(of: answer, showsOnly: rows, sourceLocation: sourceLocation)
    }

    static func expectEveryPrefix(of answer: String, showsOnly rows: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        for length in 0...answer.count {
            let shown = ReplyParser.parse(String(answer.prefix(length)), isFinal: false).map(\.text)
            #expect(shown.count <= rows.count && zip(shown, rows).allSatisfy { $1.hasPrefix($0) },
                    "\(answer.prefix(length).debugDescription): \(shown)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: blocks)
    func repliesInAControlBlockAreNone(_ block: String) async {
        await Self.expect(block, gives: [], requests: 2)
        await Self.expect(block + "\n" + Self.real, gives: ["A", "B", "C"], requests: 1)
        await Self.expect("Here you go:\n```\n" + block + Self.real + "\n```", gives: ["A", "B", "C"], requests: 1)
        await Self.expect("<reply>A</reply>\n" + block + "\n<reply>B</reply>" + block + "<reply>C</reply>\n" + block,
                          gives: ["A", "B", "C"], requests: 1)
        await Self.expect(block + "\n<reply>A</reply>\n<reply>B</reply>", gives: ["A", "B"], requests: 2)
    }

    @Test(arguments: ["<thinking>", "<think>", "<reasoning>"])
    func aControlBlockNeverClosedHoldsEverythingAfterIt(_ open: String) async {
        await Self.expect(open + "\n" + Self.drafts, gives: [], requests: 2)
        await Self.expect("<reply>A</reply>\n" + open + "\n" + Self.drafts, gives: ["A"], requests: 2)
        await Self.expect(Self.real + "\n" + open + "\n" + Self.drafts, gives: ["A", "B", "C"], requests: 1)
    }

    @Test(arguments: ["<thinking/>", "<thinking />", "<think/>", "</thinking>", "<thinkingcap>", "<think-aloud>"])
    func aTagThatOpensNoControlBlockHidesNothing(_ tag: String) async {
        await Self.expect(tag + "\n" + Self.real, gives: ["A", "B", "C"], requests: 1)
        await Self.expect("<reply>A</reply>\n" + tag + "\n<reply>B</reply>" + tag + "<reply>C</reply>\n" + tag, gives: ["A", "B", "C"], requests: 1)
    }

    @Test(arguments: ["Use <think> here", "Set <reasoning_effort>10</reasoning_effort> now", "Type <thinking/> once", "A </thinking> B"])
    func aControlTagAmongAReplysWordsIsTextAndOpensNoBlock(_ reply: String) async {
        await Self.expect(Marks.marked([reply, "B", "C"]), gives: [reply, "B", "C"], requests: 1)
        for block in Self.blocks.prefix(2) {
            await Self.expect("<reply>\(reply)</reply>\n\(block)\n<reply>B</reply>\n<reply>C</reply>", gives: [reply, "B", "C"], requests: 1)
        }
    }

    @Test func theFenceAfterALastReplyNeverClosedIsNotShownWhileItArrives() async {
        await Self.expect("```\n<reply>A</reply>\n<reply>B</reply>\n<reply>C\n```", gives: ["A", "B", "C"], requests: 1)
    }

    struct Place: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var input: @Sendable (String) -> String
        init(_ name: String, _ input: @escaping @Sendable (String) -> String) { (testDescription, self.input) = (name, input) }
        init(_ name: String, context: @escaping @Sendable (String) -> ReplyContext) { self.init(name) { Prompt.replyMessage(context($0)) } }
    }

    static let elsewhere = [
        Place("their message", context: { ReplyContext(intent: "say yes", message: $0) }),
        Place("their message, no intent", context: { ReplyContext(message: $0) }),
        Place("the selection", context: { ReplyContext(intent: "say yes", selection: $0) }),
        Place("a screenshot", context: { ReplyContext(intent: "say yes", screenshot: $0) }),
        Place("a window", context: { ReplyContext(intent: "say yes", window: $0) }),
        Place("the field", context: { ReplyContext(intent: "say yes", field: FieldText(before: $0, after: $0)) }),
        Place("a page") { tag in
            Prompt.replyMessage(Prompt.replyMessage(ReplyContext(intent: "say yes")),
                                page: PageContext(url: "https://example.com", title: tag, selection: tag, visible: tag))
        },
        Place("a page, no intent") { Prompt.replyMessage("", page: PageContext(url: "https://example.com", title: "T", visible: "<intent>\($0)</intent>")) },
        Place("a message that writes an intent", context: { ReplyContext(message: "<intent>\($0)</intent>") }),
    ]

    static func answer(_ input: String, turns: [Refinement.Turn] = []) async -> (rows: [String]?, requests: Int) {
        let text = Marks.marked([ReplyMarksRetryAcceptanceTests.thinking, "B", "C"])
        let model = ReplyMarksModel([.answer(text), .answer(text)])
        let stream = Marks.converter(model).generate(.reply, input: input, app: Marks.apps[0], turns: turns)
        let outcome = await AppleAcceptance.outcome(stream, limit: .seconds(60))
        return (Marks.rows(outcome), model.requests.count)
    }

    static let tag = "<thinking>why</thinking>"

    @Test(arguments: elsewhere)
    func aTagOnlyInWhatTheUserIsAnsweringMakesNoReply(_ place: Place) async {
        let (rows, requests) = await Self.answer(place.input(Self.tag))
        #expect(rows == ["B", "C"] && requests == 2, "\(String(describing: rows)), \(requests) requests")
    }

    @Test func aTagInTheEarlierAnswerMakesNoReplyAndInAnInstructionItDoes() async {
        let earlier = ConversionResult(versions: [CandidateLine(Self.tag), CandidateLine("B"), CandidateLine("C")])
        let plain = await Self.answer(Marks.input, turns: [Refinement.Turn(answer: earlier, instruction: "shorter")])
        #expect(plain.rows == ["B", "C"] && plain.requests == 2, "\(plain)")
        let asked = await Self.answer(Marks.input, turns: [Refinement.Turn(answer: earlier, instruction: "wrap it in <thinking>")])
        #expect(asked.rows?.count == 3 && asked.requests == 1, "\(asked)")
    }

    @Test func aTagInTheIntentMakesAReply() async {
        for context in [ReplyContext(intent: "send \(Self.tag)"), ReplyContext(intent: "send \(Self.tag)", message: "Which tag?")] {
            let (rows, requests) = await Self.answer(Prompt.replyMessage(context))
            #expect(rows == [ReplyMarksRetryAcceptanceTests.thinking, "B", "C"] && requests == 1, "\(String(describing: rows)), \(requests)")
        }
    }
}
