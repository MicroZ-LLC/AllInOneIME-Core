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
        ("<ai:thinking>", "</ai:thinking>"), ("<x:ai:think>", "</x:ai:think>"), ("<AI:Thinking >", "< / ai:THINKING >"),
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

    @Test(arguments: ["<thinking>", "<think>", "<reasoning>", "<THINKING>", "< Think >", "<ai:thinking>", "<X:AI:Think >"])
    func aControlBlockNeverClosedHoldsEverythingAfterIt(_ open: String) async {
        await Self.expect(open + "\n" + Self.drafts, gives: [], requests: 2)
        await Self.expect("<reply>A</reply>\n" + open + "\n" + Self.drafts, gives: ["A"], requests: 2)
        await Self.expect(Self.real + "\n" + open + "\n" + Self.drafts, gives: ["A", "B", "C"], requests: 1)
        await Self.expect(open + " is a tag</reply>\n" + Self.drafts, gives: [], requests: 2)
    }

    @Test(arguments: ["<thinking/>", "<thinking />", "<think/>", "</thinking>", "<thinkingcap>", "<think-aloud>", "<ai:thinking/>", "</ai:thinking>",
                      "<ai:thinkingcap>", "<thinking:cap>"])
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

    static let draft = "<reply>Draft</reply>"

    static func expectNoRow(fromAReplyOf contents: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        let reply = "<reply>\(contents)</reply>"
        for (answer, rows) in [(reply, []), (reply + "\n" + real, ["A", "B", "C"]), ("<reply>" + contents + real, ["A", "B", "C"]),
                               ("<reply>A</reply>\n" + reply + "\n<reply>B</reply>\n<reply>C</reply>", ["A", "B", "C"])] {
            await expect(answer, gives: rows, requests: 2, sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: [
        ("<thinking>", "</thinking>"), ("<think>", "</think>"), ("\n  <reasoning>", "</reasoning>\n "), ("<THINKING>", "</Thinking>"),
        ("<thinking >", "</thinking >"), ("< Thinking >", "< / THINKING >"), ("<thinking type=\"long\">", "</thinking>"),
        ("<ai:thinking>", "</ai:thinking>"), ("<x:ai:think>", "</x:ai:think>"), ("<AI:Thinking >", "</ai:THINKING>"),
        ("< x:AI:think type=\"long\">", "< / X:ai:Think >"),
    ])
    func aControlBlockThatOpensAReplyHidesTheMarksItHolds(_ open: String, _ close: String) async {
        for inside in [Self.draft, "\nLet me see.\n\(Self.drafts)\n", "<reply>Draft", "Draft</reply>", "<Reply >Draft</ REPLY>"] {
            await Self.expectNoRow(fromAReplyOf: open + inside + close)
        }
    }

    @Test(arguments: [
        "<thinking>\(draft)</thinking><think>\(draft)</think>", "<thinking>\(draft)</thinking>\n<thinking>\(draft)</thinking>",
        "<reasoning_effort>10</reasoning_effort>\n<thinking>\(draft)</thinking>",
        "<thinking>\(draft)<think>\(draft)</think>\(draft)</thinking>", "<think>\(draft)<thinking>\(draft)</thinking>\(draft)</think>",
        "<Reasoning ><reasoning_effort>10</reasoning_effort>\(draft)</REASONING >",
        "<thinking><reflection>\(draft)</reflection>\(draft)</thinking>",
        "<ai:thinking>\(draft)<thinking>\(draft)</thinking>\(draft)</ai:thinking>", "<thinking>\(draft)<ai:thinking>\(draft)</ai:thinking>\(draft)</thinking>",
        "<ai:think>\(draft)</ai:think>\n<x:ai:think>\(draft)</x:ai:think>",
    ])
    func twoControlBlocksThatOpenAReplyHideTheMarksTheyHold(_ blocks: String) async {
        await Self.expectNoRow(fromAReplyOf: blocks)
    }

    @Test(arguments: [("ai:thinking", "thinking"), ("thinking", "ai:thinking"), ("ai:thinking", "x:ai:thinking"), ("x:ai:think", "ai:think"), ("AI:Think", "x:think")])
    func aClosingTagWithAnotherPrefixClosesNoControlBlock(_ name: String, _ other: String) async {
        let open = "<\(name)>\(Self.draft)</\(other)>"
        await Self.expect(open + "\n" + Self.real, gives: [], requests: 2)
        await Self.expect(open + Self.draft + "</\(name)>\n" + Self.real, gives: ["A", "B", "C"], requests: 1)
        await Self.expectNoRow(fromAReplyOf: open + Self.draft + "</\(name)>")
        await Self.expectOnlyItsReply("<reply><\(name)>Let me see.</\(other)></reply>")
        await Self.expectOnlyItsReply("<reply>\(open)</reply>")
    }

    @Test(arguments: [
        "<think/>", "<thinking/>", "<think/><thinking />\n<reasoning_effort/>", "< THINK />", "<ai:thinking/>", "<x:ai:think />\n< AI:Thinking/>", "<think type=\"long\"/>",
    ])
    func selfClosingControlTagsBeforeTheBlockThatOpensAReplyChangeNothing(_ tags: String) async {
        for (open, close) in [("<thinking>", "</thinking>"), ("\n<AI:Think >", "< / ai:think >")] {
            await Self.expectNoRow(fromAReplyOf: tags + open + Self.draft + close)
            await Self.expectNoRow(fromAReplyOf: tags + open + Self.draft + close + tags + open + Self.draft + close)
            await Self.expectOnlyItsReply("<reply>\(tags)\(open)Let me see.\n<reply>Draft</reply>")
        }
        await Self.expect("<reply>\(tags)</reply>\n" + Self.real, gives: ["A", "B", "C"], requests: 2)
    }

    @Test(arguments: [
        ("thinking", "</thinking here "), ("thinking", "</thinking "), ("think", "</think</THINK "), ("think", "< / think\n"), ("ai:think", "</AI:Think here\n"),
    ])
    func aClosingTagWithoutItsBracketClosesNoControlBlock(_ name: String, _ broken: String) async {
        let block = "<\(name)>Use \(broken)\(Self.draft)</\(name)>"
        await Self.expect(block + "\n" + Self.real, gives: ["A", "B", "C"], requests: 1)
        await Self.expectNoRow(fromAReplyOf: block)
        await Self.expectNoRow(fromAReplyOf: "<\(name)>\(Self.draft)\(broken)\(Self.drafts)\(broken)</\(name)>")
        await Self.expectOnlyItsReply("<reply><\(name)>Use \(broken)<reply>Draft</reply>")
        #expect(AnswerTags.isTagsOnly(block, request: ["what is rust"]), "\(block)")
    }

    @Test func aControlBlockInOneOfTheSameNameHidesTheMarksOfBoth() async {
        await Self.expectNoRow(fromAReplyOf: "<thinking><thinking>\(Self.draft)</thinking>\(Self.draft)</thinking>")
    }

    @Test func aControlBlockWhoseWordsNameItsOwnTagEndsWhereItCloses() async {
        await Self.expect("<thinking>I use <thinking> here.</thinking>\n" + Self.real, gives: ["A", "B", "C"], requests: 1)
        #expect(!AnswerTags.isTagsOnly("<thinking>I use <thinking> here.</thinking> It is 4.", request: ["what is 2 + 2"]))
    }

    static func expectOnlyItsReply(_ reply: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        for (before, after) in [([], ["B", "C"]), (["A"], ["B", "C"]), (["A"], ["B"]), (["A", "B"], []), ([], [])] {
            let answer = [Marks.marked(before), reply, Marks.marked(after)].joined(separator: "\n")
            await expect(answer, gives: before + after, requests: 2, sourceLocation: sourceLocation)
            expectEveryPrefix(of: answer, showsOnly: before, sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: ["<think>", "<THINKING>", "<Reasoning >", "< Thinking >", "<thinking type=\"long\">", "<ai:thinking>", "<X:AI:Think >"])
    func aControlTagNeverClosedThatOpensAReplyTakesOnlyThatReply(_ open: String) async {
        for inside in ["", " is a tag", "\nLet me see.\n", "<reply>Draft", "\nLet me see.\n<REPLY >Draft"] {
            await Self.expectOnlyItsReply("<reply>\(open)\(inside)</reply>")
            await Self.expectOnlyItsReply("<Reply >\n\(open)\(inside)</ REPLY>")
        }
        await Self.expectOnlyItsReply("<reply>\(open) is a tag</reply>\n<reply>\(open) is one too</reply>")
        await Self.expectOnlyItsReply("<reply><reflection>\(Self.draft)</reflection>\n\(open) is a tag</reply>")
        await Self.expect("<reply>\(open)\(Self.draft)<reply>B</reply>", gives: ["B"], requests: 2)
        await Self.expect(Marks.marked(["A", "B"]) + "\n<reply>\(open) is a tag", gives: ["A", "B"], requests: 2)
    }

    @Test func aLaterBlockInAReplyClosesNoTagOfAnEarlierReply() {
        let answer = "<reply>A</reply><reply><think>unfinished</reply><reply>B</reply><reply><think>x</think>D</reply><reply>C</reply>"
        let rows = ReplyParser.parse(answer, isFinal: true).map(\.text)
        #expect(rows == ["A", "B", "D"], "\(rows)")
        Self.expectEveryPrefix(of: answer, showsOnly: ["A"])
    }

    static let pairs = [
        ("<think>", "</think>"), ("< Think >", "< / THINK >"), ("<ai:thinking>", "</ai:thinking>"), ("<x:AI:think type=\"long\">", "</X:ai:think >"),
    ]

    @Test(arguments: pairs)
    func aControlTagNeverClosedInAReplyIsNotClosedByLaterBlocksOfItsName(_ open: String, _ close: String) async {
        let unfinished = "<reply>\(open)unfinished</reply>", later = "<reply>\(open)x\(close)</reply>", drafts = "\(open)\(Self.draft)\(close)"
        let (a, b, c) = ("<reply>A</reply>", "<reply>B</reply>", "<reply>C</reply>")
        for (before, rest, after) in [
            ([], [unfinished, b, later, c], ["B", "C"]), ([], [unfinished, later, b, later, c, later], ["B", "C"]),
            (["A"], [a, unfinished, b, later, later, c], ["A", "B", "C"]), ([], [unfinished, b, unfinished, later, c], ["B", "C"]),
            ([], [unfinished, b, drafts, c], ["B", "C"]), ([], [unfinished, b, "<reply>\(drafts)</reply>", c], ["B", "C"]),
            (["A"], [a, unfinished, b, "<reply>\(open)x\(close)Hi</reply>"], ["A", "B", "Hi"]),
        ] {
            for separator in ["", "\n"] {
                let answer = rest.joined(separator: separator)
                await Self.expect(answer, gives: after, requests: 2)
                Self.expectEveryPrefix(of: answer, showsOnly: before)
            }
        }
    }

    @Test(arguments: [("<thoughts>", "<thoughts type=\"long\">", "< / thoughts >"), ("<AI:Thought >", "<ai:thought>", "</ai:thought>")])
    func aControlTagNeverClosedInAReplyNeverClosedShowsNoDraftWhenALaterBlockHasItsName(_ unclosed: String, _ open: String, _ close: String) async {
        let replies = "<reply></reply>\n<reply>\(unclosed)\n<Reply >Draft half </Reply>\n<reply>See you at noon.</Reply>"
        let answer = "\(replies)\(open)<ai:reflection>\(Self.draft)\n</ai:reflection>\nhm\n\(close)\n"
        for text in [answer, "```\n" + answer + "```\n```\n"] {
            let model = ReplyMarksModel([.answer(text), .answer(text)])
            let outcome = await Marks.ask(Marks.converter(model))
            #expect(model.requests.count == 2, "\(text.debugDescription): \(model.requests.count) requests")
            let arriving = (0...text.count).flatMap { ReplyParser.parse(String(text.prefix($0)), isFinal: false) }
            let rows = (Marks.updates(outcome).flatMap(\.result.versions) + arriving).map(\.text)
            #expect(!rows.contains { $0.contains("Draft") || $0.lowercased().contains("reply") }, "\(text.debugDescription): \(rows)")
        }
    }

    @Test(arguments: pairs)
    func aControlBlockThatMentionsItsOwnTagInAReplyEndsWhereItCloses(_ open: String, _ close: String) async {
        let block = "\(open)I use \(open) here.\(close)"
        await Self.expect("<reply>\(block)Hi</reply>\n<reply>B</reply>\n<reply>C</reply>", gives: ["Hi", "B", "C"], requests: 1)
        for drafts in [Self.draft, Self.draft + Self.draft, "\n\(Self.draft)\n\(Self.draft)\n"] {
            for inside in [drafts, "I use \(open) here. " + drafts, drafts + " I use \(open) here."] {
                await Self.expectNoRow(fromAReplyOf: open + inside + close)
            }
        }
    }

    @Test func aControlTagNeverClosedThatTheRequestNamesIsText() {
        let answer = Marks.marked(["<think> is a tag", "B", "C"])
        let named = ReplyParser.parse(answer, isFinal: true, request: ["what is <think>"]).map(\.text)
        #expect(named == ["<think> is a tag", "B", "C"], "\(named)")
        let other = ReplyParser.parse(answer, isFinal: true, request: ["what is <thinking>"]).map(\.text)
        #expect(other == ["B", "C"], "\(other)")
    }

    static let overlapping = [
        ("thinking", "think"), ("thoughts", "thought"), ("reasoning_effort", "reasoning"), ("thinking_budget", "thinking"), ("thinking_budget", "think"),
        ("ai:thinking", "thinking"), ("x:ai:think", "ai:think"), ("x:ai:think", "think"), ("ai:thinking", "ai:think"), ("ai:thinking", "x:thinking"),
    ].flatMap { [$0, ($0.1, $0.0)] }

    static func requests(naming tag: String) -> [String] {
        ["wrap it in <\(tag)>", "wrap it in <\(tag)> please", "use <\(tag) > here", "start with <\(tag)/> now", "what is <\(tag)", "<\(tag.uppercased())>why</\(tag)>"]
    }

    @Test(arguments: overlapping)
    func aRequestThatNamesATagAllowsNoOtherThatOverlapsIt(_ named: String, _ other: String) {
        for request in Self.requests(naming: named) {
            func rows(_ text: String, final: Bool = true) -> [String] { ReplyParser.parse(text, isFinal: final, request: [request]).map(\.text) }
            for block in ["<\(other)>\(Self.draft)</\(other)>", "<reply><\(other)>x</\(other)></reply>", "<reply><\(other)>\(Self.draft)</\(other)></reply>"] {
                for length in 0...block.count {
                    let cut = String(block.prefix(length)), shown = rows(cut, final: false)
                    #expect(shown.isEmpty, "\(request): \(cut) shows \(shown)")
                }
                #expect(rows(block).isEmpty, "\(request): \(block) gives \(rows(block))")
                #expect(rows(block + Self.real) == ["A", "B", "C"], "\(request): \(block) before three gives \(rows(block + Self.real))")
            }
            let half = rows("<reply><\(other)>\(Self.draft)</\(other)><th", final: false)
            #expect(half.isEmpty, "\(request): a tag half arrived after <\(other)> shows \(half)")
            let asked = "<\(named)>x</\(named)>"
            #expect(rows("<reply>\(asked)</reply>") == [asked], "\(request): \(rows("<reply>\(asked)</reply>"))")
            #expect(rows("<\(named)>\(Self.draft)</\(named)>") == ["Draft"], "\(request): \(rows("<\(named)>\(Self.draft)</\(named)>"))")
        }
        let both = ["compare <\(named)> and <\(other)>"]
        for tag in [named, other] {
            let text = "<\(tag)>x</\(tag)>"
            #expect(ReplyParser.parse("<reply>\(text)</reply>", isFinal: true, request: both).map(\.text) == [text])
            #expect(!AnswerTags.isTagsOnly(text, request: both))
        }
    }

    @Test(arguments: overlapping)
    func inEveryCommandARequestThatNamesATagAllowsNoOtherThatOverlapsIt(_ named: String, _ other: String) {
        for request in Self.requests(naming: named) {
            for text in ["<\(other)>Let me see.</\(other)>", "<\(other)/>", "<\(other)>Let me see."] {
                #expect(AnswerTags.isTagsOnly(text, request: [request]), "\(request): \(text)")
            }
            for text in ["<\(named)>Let me see.</\(named)>", "<\(named)/>", "<\(named)>Let me see."] {
                #expect(!AnswerTags.isTagsOnly(text, request: [request]), "\(request): \(text)")
            }
        }
    }

    @Test(arguments: overlapping)
    func aControlBlockThatHoldsATagThatOverlapsItsNameIsOnlyTags(_ outer: String, _ inner: String) {
        let text = "<\(outer)>Let me see. <\(inner)>Hm.</\(inner)> OK.</\(outer)>"
        #expect(AnswerTags.isTagsOnly(text, request: ["what is rust"]), "\(text)")
    }

    @Test func aTagThatOverlapsTheOneInTheIntentMakesNoReply() async {
        for (named, other) in Self.overlapping {
            let answer = Marks.marked(["<\(other)>why</\(other)>", "B", "C"]), model = ReplyMarksModel([.answer(answer), .answer(answer)])
            let outcome = await Marks.ask(Marks.converter(model), Prompt.replyMessage(ReplyContext(intent: "wrap it in <\(named)>", message: "Lunch?")))
            #expect(Marks.rows(outcome) == ["B", "C"] && model.requests.count == 2, "\(named), \(other): \(outcome)")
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
