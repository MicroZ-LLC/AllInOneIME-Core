import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyOpeningBlockAcceptanceTests {
    typealias Marks = ReplyMarksAcceptanceTests
    typealias Blocks = ReplyMarksControlBlockAcceptanceTests

    static let tags = [
        ("<think>", "</think>"), ("<reasoning>", "</reasoning>"), ("<reasoning_effort>", "</reasoning_effort>"), ("<scratchpad>", "</scratchpad>"),
        ("<THINKING>", "</Thinking>"), ("< Think >", "< / THINK >"), ("<thinking type=\"long\">", "</thinking>"),
        ("<ai:thinking>", "</ai:thinking>"), ("<x:AI:think type=\"long\">", "</X:ai:think >"),
    ]

    static func rows(_ text: String, final: Bool = true, request: [String] = []) -> [String] {
        ReplyParser.parse(text, isFinal: final, request: request).map(\.text)
    }

    @Test(arguments: tags)
    func aReplyThatOpensWithAControlBlockShowsOnlyTheWordsAfterIt(_ open: String, _ close: String) async {
        for inside in ["x", "", "10", "\nLet me see.\n\n2 < 3\n", Blocks.draft, "\n\(Blocks.drafts)\n"] {
            for (before, gap) in [("", ""), ("", " "), ("\n  ", "\n"), (" ", "\n\n")] {
                let answer = Marks.marked([before + open + inside + close + gap + "Hello Li,\n\nYes.\n", "B", "C"])
                #expect(Self.rows(answer) == ["Hello Li,\n\nYes.", "B", "C"], "\(answer.debugDescription): \(Self.rows(answer))")
            }
            Blocks.expectEveryPrefix(of: "<reply>" + open + inside + close + "\nHi</reply>\n<reply>B", showsOnly: ["Hi", "B"])
        }
        await Blocks.expect("<reply>\(open)Let me see.\(close)Hi", gives: ["Hi"], requests: 2)
    }

    @Test(arguments: [
        "<think>x</think><think>y</think>", "<think>x</think> \n<ai:thinking>y</ai:thinking>\n\n<reasoning_effort>10</reasoning_effort> ",
        "<THINK>x</think><reflection></reflection>", "<think>x<think>y</think>z</think>", "<thinking>x<think>y</think>z</thinking>\n<think>\(Blocks.draft)</think>",
    ])
    func severalControlBlocksThatOpenAReplyAreAllLeftOut(_ blocks: String) async {
        await Blocks.expect(Marks.marked([blocks + "Hi", "B", "C"]), gives: ["Hi", "B", "C"], requests: 1)
    }

    @Test(arguments: ["<think/>", "<thinking />\n", "<think/><AI:Thinking/> < reasoning_effort/>"])
    func selfClosingControlTagsBeforeTheOpeningBlockAreLeftOutWithIt(_ tags: String) async {
        for blocks in [tags + "<think>x</think>", "<think>x</think>" + tags + "<reasoning>y</reasoning>\n"] {
            #expect(Self.rows("<reply>\(blocks)Hi</reply>") == ["Hi"], "\(blocks): \(Self.rows("<reply>\(blocks)Hi</reply>"))")
            await Blocks.expect(Marks.marked([blocks + "Hi", "B", "C"]), gives: ["Hi", "B", "C"], requests: 1)
        }
    }

    static let selfClosing = [
        "<think/>", "<thinking />", "< THINK />", "<ai:thinking/>", "<x:AI:think type=\"long\" />", "<reasoning_effort value=\"10\"/>",
        "<think/><thinking/>", "<think/> \n<AI:Thinking />\n\n< reasoning_effort/>",
    ]

    @Test(arguments: selfClosing)
    func selfClosingControlTagsBeforeAReplysWordsAreLeftOut(_ tags: String) async {
        for start in ["", " \n", "<think>x</think>", "<think/><reasoning>x</reasoning>\n"] {
            for gap in ["", " ", "\n\n"] {
                let reply = start + tags + gap + "Hi"
                #expect(Self.rows("<reply>\(reply)</reply>") == ["Hi"], "\(reply.debugDescription): \(Self.rows("<reply>\(reply)</reply>"))")
                Blocks.expectEveryPrefix(of: "<reply>\(reply)</reply>", showsOnly: ["Hi"])
            }
            await Blocks.expect(Marks.marked(["Hi", "Hello", "Hey"].map { start + tags + $0 }), gives: ["Hi", "Hello", "Hey"], requests: 1)
        }
        await Blocks.expect(Marks.marked([tags, "B", "C"]), gives: ["B", "C"], requests: 2)
    }

    @Test func aSelfClosingTagTheRequestNamesOrAmongTheWordsOrOfAnotherNameStays() {
        for (request, reply, row) in [
            ("start with <think/>", "<think/>Hi", "<think/>Hi"), ("start with <THINK/> please", "<think />Hi", "<think />Hi"),
            ("start with <think/>", "<reasoning/><think/>Hi", "<think/>Hi"), ("start with <think/>", "<think/><reasoning/>Hi", "<think/><reasoning/>Hi"),
            ("start with <think/>", "<reasoning>x</reasoning><think/>Hi", "<think/>Hi"),
            ("start with <thinking/>", "<think/>Hi", "Hi"), ("start with <think/>", "<ai:think/>Hi", "Hi"),
            ("say yes", "Type <thinking/> once", "Type <thinking/> once"), ("say yes", "<think/>Type <thinking/> once", "Type <thinking/> once"),
            ("say yes", "Hi <think/>", "Hi <think/>"), ("say yes", "<br/>Hi", "<br/>Hi"), ("say yes", "<think/><br/>Hi", "<br/>Hi"),
            ("say yes", "<foo/>Hi", "<foo/>Hi"), ("say yes", "<think/><foo/>Hi", "<foo/>Hi"), ("say yes", "<thinkingcap/>Hi", "<thinkingcap/>Hi"),
        ] {
            let answer = Marks.marked([reply, "B", "C"]), shown = Self.rows(answer, request: [request])
            #expect(shown == [row, "B", "C"], "\(request), \(reply): \(shown)")
            for length in 0...answer.count {
                let first = Self.rows(String(answer.prefix(length)), final: false, request: [request]).first ?? ""
                #expect(row.hasPrefix(first), "\(request), \(answer.prefix(length)): \(first)")
            }
        }
    }

    @Test func threeRepliesThatOpenWithControlBlocksAreWellFormedAndKept() async {
        let answer = Marks.marked(["<think>x</think>Hi", "<ai:thinking>\nx\n</ai:thinking>\nHello", "<Reasoning>x</Reasoning> <think>y</think> Hey"])
        let model = ReplyMarksModel([.answer(answer)]), converter = Marks.converter(model)
        let first = await Marks.ask(converter), again = await Marks.ask(converter)
        for outcome in [first, again] {
            #expect(Marks.rows(outcome) == ["Hi", "Hello", "Hey"], "\(outcome)")
        }
        #expect(again.final?.fromCache == true && model.requests.count == 1, "\(model.requests.count) requests")
        let shown = Marks.updates(first).flatMap(\.result.versions).map(\.text)
        #expect(shown.allSatisfy { text in ["Hi", "Hello", "Hey"].contains { $0.hasPrefix(text) } }, "\(shown)")
    }

    @Test func aRowGrowsWithTheWordsAfterItsControlBlock() {
        let start = "<reply><think>x</think>"
        #expect(ReplyParser.parse(start, isFinal: false).isEmpty)
        #expect(ReplyParser.parse(start + "\nH", isFinal: false) == [CandidateLine("H", isComplete: false)])
        #expect(ReplyParser.parse(start + "\nHi </rep", isFinal: false) == [CandidateLine("Hi", isComplete: false)])
        #expect(ReplyParser.parse(start + "\nHi</reply>", isFinal: false) == [CandidateLine("Hi")])
        #expect(ReplyParser.parse(start + "Hi</reply><reply><think>y", isFinal: false) == [CandidateLine("Hi")])
    }

    @Test(arguments: [
        "Two things:\n<thinking>hm</thinking> Sure.", "Set <reasoning_effort>10</reasoning_effort> now", "Use <think> here", "OK <think>x</think>",
    ])
    func aControlTagOrBlockAfterAReplysFirstWordsStays(_ reply: String) async {
        await Blocks.expect(Marks.marked([reply, "B", "C"]), gives: [reply, "B", "C"], requests: 1)
        await Blocks.expect(Marks.marked(["<reasoning>x</reasoning>\n" + reply, "B", "C"]), gives: [reply, "B", "C"], requests: 1)
    }

    @Test(arguments: ["<think>x</think>", "<think>x</think>\n<ai:think>y</ai:think> ", "<think>x</think><think>y"])
    func aReplyOfOnlyControlBlocksHasNoRow(_ blocks: String) async {
        await Blocks.expect(Marks.marked([blocks, "B", "C"]), gives: ["B", "C"], requests: 2)
    }

    @Test func aBlockTheRequestNamesStaysAtTheStartOfAReply() async {
        let block = "<think>x</think>Hi"
        for (request, reply, row) in [
            ("wrap it in <think>", block, block), ("wrap it in <THINK> please", block, block), ("wrap it in <thinking>", block, "Hi"),
            ("wrap it in <think>", "<reasoning>y</reasoning>\n" + block, block), ("wrap it in <think>", "<ai:think>y</ai:think>Hi", "Hi"),
            ("wrap it in <think>", "<think>x</think><reasoning>y</reasoning>Hi", "<think>x</think><reasoning>y</reasoning>Hi"),
        ] {
            let shown = Self.rows(Marks.marked([reply, "B", "C"]), request: [request])
            #expect(shown == [row, "B", "C"], "\(request), \(reply): \(shown)")
            let model = ReplyMarksModel([.answer(Marks.marked([reply, "B", "C"]))])
            let outcome = await Marks.ask(Marks.converter(model), Prompt.replyMessage(ReplyContext(intent: request, message: "Lunch?")))
            #expect(Marks.rows(outcome) == [row, "B", "C"] && model.requests.count == 1, "\(request), \(reply): \(outcome)")
        }
    }

    @Test func anAnswerCutOffInALaterBlockGivesTheWordsOfItsClosedReplies() async {
        let model = ReplyMarksModel([.cutOff("<reply><think>x</think>Hi</reply>\n<reply><think>y</think>Hel")])
        let outcome = await Marks.ask(Marks.converter(model))
        #expect(Marks.rows(outcome) == ["Hi"] && model.requests.count == 1, "\(outcome)")
    }

    @Test func theWordsAfterAControlBlockGetTheirHiddenPartsBack() async {
        let model = ReplyMarksModel([.answer(Marks.marked(["<think>to [EMAIL_1]</think>Mail [EMAIL_1].", "B", "C"]))])
        let converter = Marks.converter(model, redaction: RedactionSettings(enabled: true))
        let outcome = await Marks.ask(converter, "<their_message>\nIs it ann@example.com?\n</their_message>")
        #expect(Marks.rows(outcome) == ["Mail ann@example.com.", "B", "C"] && model.requests.count == 1, "\(outcome)")
    }

    @Test func theRowPutInTheFieldHoldsOnlyTheWordsAfterTheBlock() async throws {
        try await withInterfaceLanguage("en") {
            let rig = TagOnlyAnswerAcceptanceTests.Rig(.provider)
            rig.script(Marks.marked(["<think>secret plan</think>Yes, at noon.", "B", "C"]))
            try #require(rig.reply(to: "Lunch?"), "the premise: the message attached: \(rig.panelText)")
            #expect(rig.settle { !rig.answering && rig.panelText.contains("Yes, at noon.") }, "\(rig.panelText)")
            rig.host.press(k("1"))
            #expect(rig.inserted == ["Yes, at noon."], "\(rig.inserted)")
            TagOnlyAnswerAcceptanceTests.expectNeverShownOrInserted(rig, ["secret", "<think", "</think"])
        }
    }
}
