import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersInRequestsAcceptanceTests {
    typealias Beside = PhonesAndCardsBesideDatesAcceptanceTests
    typealias Marks = NumbersAfterAMarkAcceptanceTests

    static let texts = [
        "4111 1111 1111\n1111年", "+44 20 7946\n0958 / +44 20 7946 0959", "+33 1 23 45 67\n89: Marie", "电话（139 4356 6461 0571 8888 7454）",
        "+63 2 1724 4573 0571 3343 6435", "6222 7150 0202 6963 5", "3782 8224 6310 005", "5555 7403 2399 3872 3037 6226 0256 15",
    ]

    static func expectNoDigit(in prompt: PromptText, _ way: String) throws {
        let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(prompt)
        #expect(try Marks.digitsLeft(in: sent).isEmpty, "\(way): \(sent)")
        #expect(redaction.restore(sent) == prompt.text, "\(way)")
    }

    @Test(arguments: texts)
    func noDigitOfThemLeavesInAQuestionAReplyOrAHandOff(_ text: String) throws {
        let front = Beside.window(Beside.Sent(text: text, sent: "", values: []))
        try Self.expectNoDigit(in: Prompt.withFrontContextWithLayers("what is the number?", front, limit: 4000), "question")
        var context = ReplyContext(intent: "say yes", window: front.text(limit: 4000))
        context.windowIsConversation = true
        try Self.expectNoDigit(in: Prompt.replyMessageWithLayers(context), "reply")
        try Self.expectNoDigit(in: PromptText("note this: " + text), "typed")
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        let rounds = [QuestionChat.Round(question: "what is the number?", answer: "It is above.")]
        let handedOff = ChatHandoff.markdown(rounds, front: front, limit: 4000, hiding: { redaction.hide(PromptText($0)) })
        #expect(try Marks.digitsLeft(in: handedOff).isEmpty, "hand-off: \(handedOff)")
    }
}
