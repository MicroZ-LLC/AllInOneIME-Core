import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct CardsInFoursAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Marks = NumbersAfterAMarkAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    static let cards = [
        "6222 7150 0202 6963 5", "6222 2182 3956 7115 42", "3782 8224 6310 005", "3037 6226 0256 15", "4111 1111 1111 1111",
    ]
    static let patterns = [
        "36## #### #### ##", "30## #### #### ##", "37## #### #### ###", "34## #### #### ###", "4### #### #### ####", "55## #### #### ####",
        "6222 #### #### #### #", "6222 #### #### #### ##", "6222 #### #### #### ###",
    ]
    static let dates = ["12/28", "12-28", "12月28日", "1/29", "12/2028"]

    static func card(_ pattern: String, by writer: inout Writer) -> String {
        let open = writer.base.filled(pattern)
        return (0...9).map { open.dropLast() + String($0) }.first { Redaction.isCard($0.compactMap(\.wholeNumberValue)) } ?? open
    }

    @Test(arguments: cards)
    func theWholeCardIsHidden(_ card: String) throws {
        for (before, after) in [("", ""), ("Ann: ", ""), ("卡号：", "\nBob: ok"), ("12/22\n", " thanks")] {
            try Pairs.expectSent(before + card + after, before + "[CARD_1]" + after)
        }
    }

    @Test(arguments: cards, dates)
    func theDateBehindItStays(_ card: String, _ date: String) throws { try Pairs.expectSent(card + " " + date, "[CARD_1] " + date) }

    static func checkSum(of number: String) -> Int {
        number.compactMap(\.wholeNumberValue).reversed().enumerated()
            .reduce(0) { $0 + ($1.offset % 2 == 0 ? $1.element : [0, 2, 4, 6, 8, 1, 3, 5, 7, 9][$1.element]) } % 10
    }

    static func beginsWithACard(_ text: String) -> Bool {
        let digits = text.compactMap(\.wholeNumberValue)
        return (13...19).contains { Redaction.isCard(Array(digits.prefix($0))) }
    }

    @Test func twelveDigitsAndADateAreNoCard() throws {
        try Pairs.expectSent("4111 1111 1111 12/28", "4111 1111 1111 12/28")
        var writer = Writer(seed: 20_261_223), count = 0
        for pattern in ["4### #### ###", "55## #### ###", "37## #### ###", "6222 #### ###"] {
            for _ in 0..<50 {
                let open = writer.base.filled(pattern)
                let number = (0...9).map { open + String($0) }.first { Self.checkSum(of: $0) == 0 } ?? open
                for text in Self.dates.map({ number + " " + $0 }) where !Self.beginsWithACard(text) {
                    count += 1
                    try Pairs.expectSent(text, text)
                }
            }
        }
        #expect(count > 500, "\(count)")
    }

    @Test(arguments: patterns)
    func aRandomCardIsHiddenWholeAndTheDateBehindItStays(_ pattern: String) throws {
        var writer = Writer(seed: 20_261_223)
        for _ in 0..<200 {
            let card = Self.card(pattern, by: &writer)
            try Pairs.expectSent(card, "[CARD_1]")
            for date in Self.dates { try Pairs.expectSent(card + " " + date, "[CARD_1] " + date) }
        }
    }

    @Test(arguments: patterns)
    func noDigitOfTwoRandomCardsBesideEachOtherIsLeft(_ pattern: String) throws {
        var writer = Writer(seed: 20_261_223)
        for _ in 0..<40 {
            for other in Self.patterns { try Marks.expectNoDigit(Self.card(pattern, by: &writer) + " " + Self.card(other, by: &writer)) }
        }
    }
}

extension CardsInFoursAcceptanceTests {
    @Test func aCardBehindTheNumberOfARoomIsHiddenToItsLastDigit() throws {
        for after in ["", " ok", "\nBob: thanks"] {
            let room = "room 4045 ", card = "2221 4516 7945 0159", sent = try Pairs.Sent(room + card + after)
            #expect(sent.shownDigits(of: card, at: room.count).isEmpty && sent.text.hasPrefix("room ") && sent.text.hasSuffix("]" + after), "\(sent.text)")
            #expect(sent.redaction.restore(sent.text) == room + card + after)
        }
    }

    @Test(arguments: [UInt64(20_261_223), 7, 415, 86])
    func ofTwoThousandCardsBehindAFourDigitNumberNoneShowsADigit(_ seed: UInt64) throws {
        var writer = Writer(seed: seed), leaks: [String] = [], numbersGone = 0
        for _ in 0..<2000 {
            let room = String(Int.random(in: 1000...9999, using: &writer.base.random)), card = writer.base.card()
            let text = "room \(room) \(card)"
            let sent = try Pairs.Sent(text)
            if !sent.shownDigits(of: card, at: "room 0000 ".count).isEmpty || sent.redaction.restore(sent.text) != text {
                leaks.append("\(text.debugDescription) went out as \(sent.text.debugDescription)")
            }
            numbersGone += sent.shownDigits(of: room, at: "room ".count).count < 4 ? 1 : 0
        }
        print("CardsInFours, seed \(seed): \(leaks.count) of 2000 cards show a digit, \(numbersGone) numbers before them are gone")
        #expect(leaks.isEmpty, "\(leaks.count) of 2000:\n\(leaks.prefix(12).joined(separator: "\n"))")
        #expect(numbersGone <= 100, "\(numbersGone) of 2000")
    }
}
