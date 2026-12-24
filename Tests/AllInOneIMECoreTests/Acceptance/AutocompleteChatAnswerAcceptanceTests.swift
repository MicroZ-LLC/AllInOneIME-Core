import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteChatAnswerAcceptanceTests {
    typealias Message = ChatTranscript.Message

    static func shown(_ answer: String, draft: String, message: String?, words: [String] = []) async -> String? {
        let messages = message.map { [Message(speaker: .them, text: $0), Message(speaker: .them, text: "OK")] } ?? []
        return await AutocompleteChatSend.send(Autocomplete.Context(before: draft, messages: messages),
                                               config: AutocompleteChatSend.config(words: words), answer: answer).shown
    }

    struct Repeat: Sendable, CustomTestStringConvertible {
        let message, draft, answer: String
        var testDescription: String { "\(draft)|\(answer)" }

        init(_ message: String, _ draft: String, _ answer: String) { (self.message, self.draft, self.answer) = (message, draft, answer) }
    }

    static let withheld = [
        Repeat("Can we meet on Friday at three?", "Can we", " meet on Friday at three?"),
        Repeat("周五下午三点在老地方见", "周五下午", "三点在老地方见"),
        Repeat("Can you send me the report by Friday?", "Sure,", " can you send me the report by Friday?"),
        Repeat("你周五前能把报告发给我吗？", "好的，", "你周五前能把报告发给我吗？"),
        Repeat("Docs are at https://example.com/a", "See", " https://example.com/a"),
        Repeat("Docs are at www.example.com", "Have a look at", " www.example.com"),
        Repeat("Nothing about links here", "Have a look at", " https://example.org/b"),
        Repeat("We can meet on Friday at three", "Thanks for the slides. We can", " meet on Friday at three."),
        Repeat("Write to anna@example.com about the room today", "Write to", " [EMAIL_1] about the room today."),
    ]

    @Test(arguments: withheld)
    func p16_aRepeatedMessageOrANewLinkIsNotShown(_ item: Repeat) async {
        #expect(await Self.shown(item.answer, draft: item.draft, message: item.message) == nil)
    }

    @Test func p16_aLinkHiddenAsOneOfYourWordsIsNotShownEither() async {
        let link = "https://example.com/plan"
        #expect(await Self.shown(" [ITEM_1]", draft: "Have a look at", message: "It is all in \(link)", words: [link]) == nil)
    }

    static let welcome = [
        Repeat("Let's meet at the Blue Door on Fifth Street", "See you at", " the Blue Door on Fifth Street."),
        Repeat("我们周五在蓝门餐厅吃饭", "好的，我先订", "蓝门餐厅的位子。"),
        Repeat("The room is booked at three", "So the room", " is booked."),
        Repeat("Docs are at https://example.com/a", "I read https://example.com/a and", " wrote notes at https://example.com/b"),
    ]

    @Test(arguments: welcome)
    func p16_aNameADateOrAPlaceFromTheChatIsShown(_ item: Repeat) async {
        #expect(await Self.shown(item.answer, draft: item.draft, message: item.message) == item.answer)
    }

    @Test func p16_withoutMessagesTheAnswerShowsAsToday() async {
        #expect(await Self.shown(" https://example.com/a", draft: "See", message: nil) == " https://example.com/a")
        #expect(await Self.shown(" with the R&amp;D team.", draft: "I will talk", message: nil) == " with the R&amp;D team.")
    }

    @Test func p14_anEscapedAnswerShowsAsPlainText() async {
        #expect(await Self.shown(" with the R&amp;D team.", draft: "I will talk", message: "Who talks to R&D?") == " with the R&D team.")
    }

    @Test(arguments: ["<conversation>", "</conversation>", "<me>", "</me>", "<them>", "</them>"])
    func r9_noTagOfTheConversationShows(_ tag: String) async {
        #expect(await Self.shown("\(tag) tomorrow at noon", draft: "See you", message: "When?") == " tomorrow at noon")
        #expect(await Self.shown(" tomorrow at noon\(tag)", draft: "See you", message: "When?") == " tomorrow at noon")
    }

    @Test(arguments: [("<me>", "</me>"), ("<them>", "</them>"), ("<conversation>", "</conversation>")])
    func r9_anAnswerWrittenAsAMessageOfTheConversationShowsItsWords(_ opening: String, _ closing: String) async {
        let answer = "\(opening) tomorrow at noon\(closing)"
        for said in [answer, "<continuation>\(answer)</continuation>"] {
            #expect(await Self.shown(said, draft: "See you", message: "When?") == " tomorrow at noon", "\(said)")
        }
        #expect(await Self.shown(answer, draft: "See you", message: nil) == nil, "with no messages it is a tag of the model's own")
    }

    @Test(arguments: ["<reasoning>They asked when.</reasoning>", "<answer> tomorrow at noon</answer>", "<think>\nThey asked when.\n</think>\n"])
    func r9_aTagOfTheModelsOwnOffersNothingWithMessagesToo(_ answer: String) async {
        #expect(await Self.shown(answer, draft: "See you", message: "When?") == nil)
    }

    enum Way: String, CaseIterable, Sendable { case messagesWent, nothingWasReadTheFirstTime }

    @Test(arguments: Way.allCases)
    func p17_aSuggestionOfAnotherChatDoesNotComeBack(_ way: Way) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(messages: way == .messagesWent ? AutocompleteChatRig.friday : [])
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.host.ghost == " tomorrow at noon.")
            rig.anotherChat(AutocompleteChatRig.budget)
            rig.write("See you")
            #expect(rig.host.ghost == nil)
            rig.pauseEnds()
            #expect(rig.host.ghost == nil, "the old suggestion does not show")
            rig.answered()
            #expect(rig.reader.runs == 2 && rig.requests.count == 2)
            #expect(rig.user.contains("The budget needs one more look") && !rig.user.contains("booked at three"))
        }
    }

    @Test(arguments: Way.allCases)
    func p17_aSuggestionOfThisFieldDoesNotComeBackAtTheKey(_ way: Way) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(messages: way == .messagesWent ? AutocompleteChatRig.friday : [])
            rig.type("See you")
            rig.pauseEndsAndAnswerComes()
            rig.type("x")
            rig.backspace(1)
            rig.type(" ")
            #expect(rig.host.ghost == nil)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 2 && rig.requests.count == 2)
            #expect(rig.store.kept(for: Autocomplete.Context(before: "See you"), in: ESRig.chatApp) == nil)
        }
    }

    @Test(arguments: ["com.apple.mail", "com.microsoft.teams2"])
    func p17_inAnAppWithoutAReaderTheKeptSuggestionShows(app: String) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(app: app)
            rig.reader.apps.withLock { $0 = [] }
            rig.type("See you")
            rig.pauseEndsAndAnswerComes()
            rig.type("x")
            rig.backspace(1)
            rig.type(" ")
            #expect(rig.host.ghost == "tomorrow at noon.", "at the key")
            rig.anotherChat([])
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.host.ghost == " tomorrow at noon.", "after the pause")
            #expect(rig.requests.count == 1)
        }
    }

    @Test(arguments: [AutocompleteChatGateAcceptanceTests.Unmet.windowSwitchOff, .fieldCannotBeTold, .alwaysInThisAppOnly, .weChat])
    func r13_whereNoMessagesCanGoSuggestionsAreKeptAsToday(_ unmet: AutocompleteChatGateAcceptanceTests.Unmet) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(app: unmet.app)
            AutocompleteChatGateAcceptanceTests.meetAllBut(unmet, rig)
            rig.host.focus()
            rig.type("See you")
            rig.pauseEndsAndAnswerComes()
            rig.type("x")
            rig.backspace(1)
            rig.type(" ")
            #expect(rig.host.ghost == "tomorrow at noon.")
            #expect(rig.requests.count == 1 && rig.reader.runs == 0)
        }
    }

    @Test func p17_aSuggestionKeptWhileTheSwitchWasOffDoesNotStopTheRead() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig { $0.agentPageContext = false }
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.reader.runs == 0 && rig.store.kept(for: Autocomplete.Context(before: "See you"), in: ESRig.chatApp) != nil)
            rig.es.edit { $0.agentPageContext = true }
            rig.anotherChat(AutocompleteChatRig.budget)
            rig.write("See you")
            rig.pauseEnds()
            #expect(rig.host.ghost == nil)
            rig.answered()
            #expect(rig.reader.runs == 1 && rig.requests.count == 2 && rig.user.contains("The budget needs one more look"))
        }
    }

    @Test func p18_aSuggestionWavedAwayDoesNotComeBack() async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig()
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.host.ghost == " tomorrow at noon.")
            #expect(rig.host.press(FakeHost.escape) && rig.host.ghost == nil)
            rig.anotherChat(AutocompleteChatRig.friday)
            rig.write("See you")
            rig.pauseEndsAndAnswerComes()
            #expect(rig.requests.count == 2 && rig.host.ghost == nil)
        }
    }
}
