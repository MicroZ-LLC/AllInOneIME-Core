import Foundation
import Testing
@testable import AllInOneIMECore

struct CardsBeforeTheirExpiryDateAcceptanceTests {
    typealias Numbers = PhonesAndCardsBesideDatesAcceptanceTests

    static let cards = NumbersAroundClocksSweepAcceptanceTests.cards
    static let named = ["-12/28", "-12/2028", "-1/28", "-1/2028", "-01/28", "-01/2028"]
    static let everyDate: [String] = (1...12).flatMap { month in
        [String(month), String(format: "%02d", month)].flatMap { month in (25...40).flatMap { ["-\(month)/\($0)", "-\(month)/20\($0)"] } }
    }
    static let places: [(before: String, after: String)] = [
        ("", ""), ("card ", ""), ("", " thanks"), ("pay with ", ", please"), ("Ann: my card is ", "\nBob: ok"), ("卡号", "，谢谢"),
    ]

    @Test(arguments: cards, named)
    func theCardIsHiddenWholeAndItsDateStays(_ card: String, _ date: String) throws {
        for (before, after) in Self.places { try Numbers.expect(Numbers.card(card, after: before, then: date + after)) }
    }

    @Test(arguments: cards)
    func everyMonthAndYearStays(_ card: String) throws {
        let wrong = try Self.everyDate.compactMap { date -> String? in
            let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText("card " + card + date + " thanks"))
            let right = sent == "card [CARD_1]" + date + " thanks" && redaction.restore(sent) == "card " + card + date + " thanks"
            return right ? nil : "\(date): \(sent)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(Self.everyDate.count): \(wrong.prefix(8))")
    }

    @Test func twoCardsWithTheirDatesAreTwoValues() throws {
        let text = "4111 1111 1111 1111-12/28 or 3782-822463-10005-1/29"
        let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(text))
        #expect(sent == "[CARD_1]-12/28 or [CARD_2]-1/29", "\(sent)")
        #expect(redaction.restore(sent) == text)
    }

    @Test(arguments: [
        "4111-1111-1111-1111-2222", "4111 1111 1111 1111-12", "1.4111111111111111", "4111111111111111-12", "4111111111111111-2222",
        "4111-1111-1111-1111-2222-3333", "4111 1111 1111 1111-12.", "4111 1111 1111 1111-12 thanks",
        "3782-822463-10005-12", "6228480402564890018-12",
    ])
    func aLongerNumberIsStillNoCard(_ text: String) throws {
        for (before, after) in [("", ""), ("order ", ""), ("order ", "\nBob: ok")] {
            let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(before + text + after))
            #expect(!sent.contains("[CARD") && !redaction.hidden.contains { $0.kind == .card }, "\(sent)")
        }
    }
}
