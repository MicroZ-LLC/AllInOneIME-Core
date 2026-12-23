import Foundation
import Testing
@testable import AllInOneIMECore

struct CardUnderADateAcceptanceTests {
    static let cards = [
        "4111 1111 1111 1111", "4111-1111-1111-1111", "5555 5555 5555 4444", "3782 822463 10005", "3782-822463-10005",
        "4000 0000 0000 0000 006", "6234 5678 9012 3456 780",
    ]
    static let linesAbove = [
        "Tue 2026-12-22", "2026/12/22", "12/22", "12月22日 14:32", "2:23", "14:32", "$12.99", "¥1,299", "Total 35", "Order 48213",
    ]
    static let sameLine = ["2:24", "14:32", "12/22", "2026-12-22", "12月22日 14:32", "Tue 2026-12-22 14:32"]
    static let noCards = ["4111 1111 1111 1112", "4111-1111-1111-1112", "3782 822463 10006", "6234 5678 9012 3456 781"]

    static func hidden(_ prompt: PromptText) throws -> (sent: String, redaction: Redaction) {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        let sent = redaction.hide(prompt)
        return (sent, redaction)
    }

    static func expectOnlyTheCardHidden(_ card: String, after before: String, then after: String = "") throws {
        let text = before + card + after
        let (sent, redaction) = try hidden(PromptText(text))
        #expect(sent == before + "[CARD_1]" + after, "\(text.debugDescription)")
        #expect(redaction.count == 1 && redaction.hidden.map(\.value) == [card], "\(redaction.hidden)")
        #expect(redaction.restore(sent) == text)
    }

    @Test(arguments: cards, linesAbove)
    func aCardDirectlyUnderALineThatEndsWithDigitsIsHidden(_ card: String, _ line: String) throws {
        try Self.expectOnlyTheCardHidden(card, after: line + "\n")
        try Self.expectOnlyTheCardHidden(card, after: "Ann: hello\n" + line + "\n", then: "\nBob: thanks")
    }

    @Test(arguments: cards, sameLine)
    func aCardAfterAClockOrADateOnItsLineIsHidden(_ card: String, _ before: String) throws {
        try Self.expectOnlyTheCardHidden(card, after: before + " ")
        try Self.expectOnlyTheCardHidden(card, after: "Ann: hello\n" + before + " ", then: "\nBob: thanks")
    }

    @Test(arguments: cards)
    func theMinutesOfAnyClockBeforeACardStayReadable(_ card: String) throws {
        for minute in 0..<60 {
            let clock = "14:" + String(format: "%02d", minute)
            for gap in ["\n", " "] { try Self.expectOnlyTheCardHidden(card, after: clock + gap) }
        }
    }

    @Test(arguments: cards)
    func theDayOfAnyDateBeforeACardStaysReadable(_ card: String) throws {
        for day in 1...31 { try Self.expectOnlyTheCardHidden(card, after: "12/\(day)\n") }
    }

    @Test(arguments: noCards, linesAbove)
    func aNumberWithAWrongCheckDigitStaysUnderALine(_ number: String, _ line: String) throws {
        let text = line + "\n" + number
        let (sent, redaction) = try Self.hidden(PromptText(text))
        #expect(sent == text && redaction.count == 0)
    }

    @Test func twoCardsUnderTheirDatesAreHiddenOnceEach() throws {
        let text = "12/22\n4111 1111 1111 1111\nBob: or\n14:32\n5555 5555 5555 4444\nAnn: no\n2:23\n4111 1111 1111 1111"
        let (sent, redaction) = try Self.hidden(PromptText(text))
        #expect(sent == "12/22\n[CARD_1]\nBob: or\n14:32\n[CARD_2]\nAnn: no\n2:23\n[CARD_1]")
        #expect(redaction.count == 2 && redaction.restore(sent) == text)
    }

    @Test(arguments: cards, ["\n14:32", "\n2:23 PM", "\n12/23", "\n2:24 thanks", "\n12 people", " 12/28"])
    func aCardUnderADateIsHiddenAlsoWhenDigitsFollowIt(_ card: String, _ after: String) throws {
        try Self.expectOnlyTheCardHidden(card, after: "12/22\n", then: after)
    }

    @Test func withCardsNotHiddenTheNumberUnderADateIsSent() throws {
        var redaction = try #require(Redaction(RedactionSettings(enabled: true, phones: false, cards: false)))
        let text = "12/22\n4111 1111 1111 1111"
        #expect(redaction.hide(PromptText(text)) == text)
    }
}

extension CardUnderADateAcceptanceTests {
    static let dateLines = ["Tue 2026-12-22", "12月22日", "12/22/2026", "Monday, December 21st", "12月22日 14:32"]

    static func cutFront(_ date: String, _ card: String) -> (front: FrontContext, limit: Int, kept: String) {
        let kept = [date, card, "Bob: got it"]
        let messages = [date, "Ann: the oldest message, which is cut away"] + kept.dropFirst()
        return (FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages)),
                kept.joined(separator: "\n").count, kept.joined(separator: "\n"))
    }

    @Test(arguments: cards, dateLines)
    func aCardThatACutPutsUnderItsDateIsHiddenInAQuestionAndComesBack(_ card: String, _ date: String) throws {
        let (front, limit, kept) = Self.cutFront(date, card)
        try #require(front.text(limit: limit) == kept)
        let prompt = Prompt.withFrontContextWithLayers("what is the number?", front, limit: limit)
        let (sent, redaction) = try Self.hidden(prompt)
        #expect(sent == prompt.text.replacingOccurrences(of: card, with: "[CARD_1]") && sent.contains(date + "\n[CARD_1]\nBob: got it"))
        #expect(redaction.count == 1 && redaction.restore(sent) == prompt.text)
        #expect(redaction.restore("It is [CARD_1].") == "It is \(card).")
    }

    @Test(arguments: cards, dateLines)
    func aCardThatACutPutsUnderItsDateIsHiddenInAReply(_ card: String, _ date: String) throws {
        let (front, limit, _) = Self.cutFront(date, card)
        var context = ReplyContext(intent: "say yes", window: front.text(limit: limit))
        context.windowIsConversation = true
        let (sent, redaction) = try Self.hidden(Prompt.replyMessageWithLayers(context))
        #expect(sent.contains(date + "\n[CARD_1]\nBob: got it"), "\(sent)")
        #expect(redaction.count == 1 && redaction.restore("Yes, [CARD_1]") == "Yes, \(card)")
    }

    @Test(arguments: cards, dateLines)
    func aCardThatACutPutsUnderItsDateIsHiddenInAHandOff(_ card: String, _ date: String) throws {
        let (front, limit, _) = Self.cutFront(date, card)
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        let rounds = [QuestionChat.Round(question: "what is the number?", answer: "A number.")]
        let sent = ChatHandoff.markdown(rounds, front: front, limit: limit, hiding: { redaction.hide(PromptText($0)) })
        #expect(sent.contains("> \(date)\n> [CARD_1]\n> Bob: got it") && !sent.contains(card), "\(sent)")
        #expect(redaction.restore(sent) == ChatHandoff.markdown(rounds, front: front, limit: limit))
    }
}
