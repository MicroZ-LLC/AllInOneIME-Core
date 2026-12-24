import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct AutocompleteRepairPhraseAcceptanceTests {
    typealias Message = ChatTranscript.Message
    static let falcon = ["Project Falcon"]
    static let answer = " about [ITEM_1] today."

    struct Split: Sendable, CustomTestStringConvertible {
        let texts: [String]
        let draft: String
        var testDescription: String { (texts + [draft]).joined(separator: " | ") }
    }

    static let splits = [
        Split(texts: ["Is Project", "Falcon ready?"], draft: "I will ask"),
        Split(texts: ["Is Project", " ", "Falcon ready?"], draft: "I will ask"),
        Split(texts: ["Morning", "Is this Project"], draft: "Falcon is late so I will ask"),
    ]

    @Test(arguments: splits)
    func r4_aPhraseSplitOverTwoTextsComesBackOnOneLine(_ item: Split) async {
        let sent = await AutocompleteChatHiddenAcceptanceTests.sent(item.texts, draft: item.draft, words: Self.falcon, answer: Self.answer)
        #expect(sent.user.contains("[ITEM_1]") && !sent.body.contains("Falcon"))
        #expect(sent.shown == " about Project Falcon today.")
    }

    @Test(arguments: splits)
    func r4_whatIsShownAndPutInHasNoLineBreak(_ item: Split) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteChatRig(answer: Self.answer, words: Self.falcon, messages: item.texts.map { Message(speaker: .them, text: $0) })
            rig.write(item.draft)
            rig.pauseEndsAndAnswerComes()
            #expect(rig.host.ghost == " about Project Falcon today.")
            rig.es.clock.advance(1)
            rig.host.press(FakeHost.tab)
            #expect(rig.host.document == item.draft + " about Project Falcon today.")
        }
    }

    @Test(arguments: ["Project Falcon", "project falcon", "PROJECT FALCON"])
    func r4_aPhraseInsideOneLineComesBackAsItWas(_ phrase: String) async {
        let inMessage = await AutocompleteChatHiddenAcceptanceTests.sent(["Is \(phrase) ready?"], draft: "I will ask", words: Self.falcon, answer: Self.answer)
        #expect(inMessage.shown == " about \(phrase) today.")
        let inDraft = await AutocompleteChatHiddenAcceptanceTests.sent(["Morning"], draft: "\(phrase) is late, I will ask", words: Self.falcon, answer: Self.answer)
        #expect(inDraft.shown == " about \(phrase) today.")
        let alone = await AutocompleteChatHiddenAcceptanceTests.sent([], draft: "\(phrase) is late, I will ask", words: Self.falcon, answer: Self.answer)
        #expect(alone.shown == " about \(phrase) today.")
    }
}
