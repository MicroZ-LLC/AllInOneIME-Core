import Foundation
import Testing
@testable import AllInOneIMECore

struct CardsBeforeAClockOrADateAcceptanceTests {
    static let cards = [
        "4111111111111111", "4111 1111 1111 1111", "4111-1111-1111-1111", "5555555555554444", "5555 5555 5555 4444", "5105-1051-0510-5100",
        "6011 1111 1111 1117", "3530-1113-3330-0000", "378282246310005", "3782 822463 10005", "3782-822463-10005", "3714 496353 98431",
        "30569309025904", "3056 930902 5904", "4222222222222",
    ]
    static let joins = ["-", "."]
    static let named = [
        "9:05", "09:05", "12:30", "0:00", "23:59", "2026-12-22", "2026/12/22", "2026.12.22", "22.12.2026", "22-12-2026", "2.1.2026",
        "12月22日", "1月2日", "12月22號", "2026年12月22日", "12월 22일",
    ]
    static let places: [(before: String, after: String)] = [
        ("", ""), ("card ", ""), ("", " thanks"), ("pay with ", ", please"), ("Ann: my card is ", "\nBob: ok"), ("卡号", "，谢谢"),
    ]
    static let clocks: [String] = (0..<24).flatMap { hour in
        [String(hour), String(format: "%02d", hour)].flatMap { hour in ["00", "05", "17", "30", "48", "59"].map { hour + ":" + $0 } }
    }
    static let dates: [String] = (1...12).flatMap { month in
        [1, 9, 10, 22, 28].flatMap { day -> [String] in
            let two = String(format: "%02d", month), twoDay = String(format: "%02d", day)
            return ["2026-\(two)-\(twoDay)", "2026-\(month)-\(day)", "\(twoDay).\(two).2026", "\(day).\(month).2027", "\(month)月\(day)日"]
        }
    }

    static func hidden(_ text: String) throws -> (sent: String, back: Bool, cards: Int) {
        let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(text))
        return (sent, redaction.restore(sent) == text, redaction.hidden.filter { $0.kind == .card }.count)
    }

    static let otherNumbers = [
        "4111111111111112", "4111 1111 1111 1112", "3782 822463 10006", "3782-822463-10006", "41 1111 1111 1111 11", "4111 11111111 1111",
        "411111 1111111111",
    ]
    static let otherTails = [
        "1", "9", "12", "123", "1234", "2026", "12345", "123456", "9:7", "9:60", "25:10", "99:05", "9.05", "9-05", "12-22", "2026-12",
        "2026-13-40", "2026-12-40", "2026-12/22", "1899-12-22", "32.12.2026", "22.12.26", "12月", "22日", "13月22日", "12月32日",
    ]
    static let onRelease079 = [
        "3056 930902 5904-12-22": "[CARD_1]",
        "3056 930902 5904-9": "[CARD_1]",
        "3056 930902 5904-9:60": "[CARD_1]:60",
        "3056 930902 5904-9:7": "[CARD_1]:7",
        "30569309025904-12-22": "[CARD_1]",
        "30569309025904-9": "[CARD_1]",
        "30569309025904-9:60": "[CARD_1]:60",
        "30569309025904-9:7": "[CARD_1]:7",
        "3530-1113-3330-0000-1": "[CARD_1]",
        "3714 496353 98431-12-22": "[CARD_1]",
        "3714 496353 98431-2026-13-40": "3714 [CARD_1]",
        "3714 496353 98431-9-05": "[CARD_1]",
        "3782 822463 10005-12-22": "[CARD_1]",
        "3782 822463 10006-25:10": "[CARD_1]:10",
        "3782-822463-10005-12-22": "[CARD_1]",
        "3782-822463-10006-25:10": "[CARD_1]:10",
        "378282246310005-12-22": "[CARD_1]",
        "41 1111 1111 1111 11.22.12.26": "41 1111 1111 1111 [IP_1]",
        "4111 1111 1111 1112-1": "[CARD_1]",
        "4111 1111 1111 1112-25:10": "[CARD_1]:10",
        "4111111111111112-1": "[CARD_1]",
        "4111111111111112-25:10": "[CARD_1]:10",
        "4222222222222-12-22": "[CARD_1]",
    ]

    static func expectHidden(_ card: String, _ rest: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        for (before, after) in places {
            let text = before + card + rest + after, (sent, back, count) = try hidden(text)
            #expect(sent == before + "[CARD_1]" + rest + after, "\(text.debugDescription): \(sent.debugDescription)", sourceLocation: sourceLocation)
            #expect(back && count == 1, "\(text.debugDescription): \(sent.debugDescription)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: cards, joins)
    func aCardJoinedToAClockTimeOrADateIsHiddenWhole(_ card: String, _ join: String) throws {
        for moment in Self.named { try Self.expectHidden(card, join + moment) }
        for moment in ["9:05 PM", "9:05:30", "9:05-10:30", "2026-12-22T09:05:00Z"] { try Self.expectHidden(card, join + moment) }
    }

    @Test(arguments: cards, joins)
    func everyClockTimeAndDateStaysReadable(_ card: String, _ join: String) throws {
        let moments = Self.clocks + Self.dates
        let wrong = try moments.compactMap { moment -> String? in
            let (sent, back, count) = try Self.hidden("card " + card + join + moment + " ok")
            return sent == "card [CARD_1]" + join + moment + " ok" && back && count == 1 ? nil : "\(moment): \(sent)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(moments.count): \(wrong.prefix(8))")
    }

    @Test func twoCardsWithATimeAndADateAreTwoValues() throws {
        let text = "4111 1111 1111 1111-9:05 or 3782-822463-10005-2026-12-22"
        let (sent, back, count) = try Self.hidden(text)
        #expect(sent == "[CARD_1]-9:05 or [CARD_2]-2026-12-22" && back && count == 2, "\(sent)")
    }

    @Test(arguments: cards, joins)
    func anExpiryDateStaysReadableAsBefore(_ card: String, _ join: String) throws {
        for date in ["12/28", "1/2028"] { try Self.expectHidden(card, join + date) }
    }

    @Test(arguments: cards + otherNumbers, joins)
    func otherDigitsBehindACardAreJudgedAsOnRelease079(_ number: String, _ join: String) throws {
        for tail in Self.otherTails + (Self.cards.contains(number) ? [] : Self.named) {
            let text = number + join + tail, wanted = Self.onRelease079[text] ?? text
            for (before, after) in [("", ""), ("card ", " thanks")] {
                let (sent, back, _) = try Self.hidden(before + text + after)
                #expect(sent == before + wanted + after && back, "\(text): \(sent), wanted \(wanted)")
            }
        }
    }

    @Test(arguments: [
        "2026-12-22T09:05:00Z", "2026-12-22 09:05", "2026-12-22 9:05-10:30", "20261222-9:05", "2026-12-22 09:05:30.123",
        "2026-12-22T09:05:00.000+08:00",
    ])
    func aDateAndATimeAloneAreNotTouched(_ text: String) throws {
        for (before, after) in Self.places {
            let (sent, _, count) = try Self.hidden(before + text + after)
            #expect(sent == before + text + after && count == 0, "\(sent)")
        }
    }
}
