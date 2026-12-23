import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyNamedContextTagAcceptanceTests {
    typealias Marks = ReplyMarksAcceptanceTests

    static let contextTags = ["intent", "reply_language", "selected_text", "their_message", "screenshot", "window",
                              "field_before_caret", "field_after_caret", "page", "you_are_here", "surrounding", "thread"]
    static let intent = "got it, thank you"
    static let needsContext = "I need more context: your message has only <intent>, with no <their_message> to reply to."

    static func rows(_ replies: [String], asked: [String] = [intent], final: Bool = true) -> [String] {
        ReplyParser.parse(Marks.marked(replies), isFinal: final, request: asked).map(\.text)
    }

    static func ask(_ model: ReplyMarksModel, intent: String = intent, turns: [Refinement.Turn] = []) async -> AppleAcceptance.Outcome {
        let input = Prompt.replyMessage(ReplyContext(intent: intent))
        return await AppleAcceptance.outcome(
            Marks.converter(model).generate(.reply, input: input, app: Marks.apps[0], turns: turns), limit: .seconds(60))
    }

    static func shown(_ outcome: AppleAcceptance.Outcome) -> [String] {
        Marks.updates(outcome).flatMap(\.result.versions).map(\.text)
    }

    @Test(arguments: contextTags)
    func aReplyThatNamesAContextTagIsNoRow(_ tag: String) {
        for named in ["<\(tag)>", "</\(tag)>", "<\(tag)/>", "<\(tag.uppercased())>"] {
            for reply in ["Please send the \(named) first.", "\(named) is empty, so I can't reply.", "What is in \(named)"] {
                #expect(Self.rows([reply, "B", "C"]) == ["B", "C"], "\(reply)")
            }
        }
    }

    @Test(arguments: contextTags)
    func aContextTagWithTextInsideItIsNoRow(_ tag: String) {
        #expect(Self.rows(["<\(tag)>got it, thank you</\(tag)>", "B", "C"]) == ["B", "C"])
        let severalLines = Self.rows(["Hi Ann,\n\nThe <\(tag)> is missing.\n\nBest", "B", "C"])
        #expect(severalLines.suffix(2) == ["B", "C"] && !severalLines.contains { $0.contains(tag) }, "\(severalLines)")
    }

    @Test func aReplyStillArrivingThatNamesAContextTagIsNotShown() {
        #expect(ReplyParser.parse("<reply>\(Self.needsContext)", isFinal: false, request: [Self.intent]).isEmpty)
    }

    @Test(arguments: contextTags)
    func aContextTagTheUserNamedShows(_ tag: String) {
        let reply = "Put it in <\(tag)>, please."
        for asked in [["tell them to use <\(tag)>"], [Self.intent, "mention the <\(tag)> tag"]] {
            #expect(Self.rows([reply, "B", "C"], asked: asked) == [reply, "B", "C"], "\(asked)")
        }
    }

    @Test func namingOneTagDoesNotLetTheOthersIn() {
        #expect(Self.rows(["Use <thread> here", "Use <page> here", "C"], asked: ["explain <page>"]) == ["Use <page> here", "C"])
    }

    @Test(arguments: [
        "a < b", "if page < 3 and thread > 2", "I <3 you", "The page and the window are fine", "Use <b>bold</b>",
        "<windows> or <pages>", "Open <page-break>", "List<String> window",
    ])
    func ordinaryTextShows(_ reply: String) {
        #expect(Self.rows([reply, "B", "C"]) == [reply, "B", "C"])
    }

    @Test func aReplyAboutTheHTMLTheUserAskedForShows() {
        let reply = "Write <div class=\"note\"><p>Hi</p></div> there."
        #expect(Self.rows([reply, "B", "C"], asked: ["show how to write a <div> with a <p> in it"]) == [reply, "B", "C"])
    }

    @Test func anAnswerThatNamesContextTagsIsAskedForAgainAndNeverShown() async {
        let model = ReplyMarksModel([.answer(Marks.marked([Self.needsContext, "What does <their_message> say?", "Send <page>."])),
                                     .answer(Marks.wellFormed)])
        let outcome = await Self.ask(model)
        #expect(Marks.rows(outcome) == Marks.good && model.requests.count == 2, "\(outcome), \(model.requests.count) requests")
        let named = Self.shown(outcome).filter { text in Self.contextTags.contains { text.contains("<\($0)>") } }
        #expect(named.isEmpty, "\(named)")
    }

    @Test func theOtherRepliesStayWhenOneNamesAContextTag() async {
        let answer = Marks.marked([Self.needsContext, "Got it, thanks!", "Understood, thank you."])
        let outcome = await Self.ask(ReplyMarksModel([.answer(answer), .answer(answer)]))
        #expect(Marks.rows(outcome) == ["Got it, thanks!", "Understood, thank you."], "\(outcome)")
    }

    @Test func aTagNamedInTheIntentOrAnInstructionShowsInTheAnswer() async {
        let replies = ["Put it in <window>.", "B", "C"]
        let earlier = Refinement.Turn(answer: ConversionResult(versions: ["A", "B", "C"].map { CandidateLine($0) }),
                                      instruction: "say <window>")
        for (intent, turns) in [("say <window>", []), (Self.intent, [earlier])] {
            let model = ReplyMarksModel([.answer(Marks.marked(replies))])
            let outcome = await Self.ask(model, intent: intent, turns: turns)
            #expect(Marks.rows(outcome) == replies && model.requests.count == 1, "\(intent): \(outcome)")
        }
    }
}
