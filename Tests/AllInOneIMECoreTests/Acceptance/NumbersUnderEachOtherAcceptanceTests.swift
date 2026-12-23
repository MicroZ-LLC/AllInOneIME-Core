import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersUnderEachOtherAcceptanceTests {
    static let phones = [
        "+1 415 555 2671", "+65 6123 4567", "+86 138 0013 8000", "+44 20 7946 0958", "+81 90-6699-3819", "+33 1 23 45 67 89",
        "+49 30 901820", "415-555-1234", "010-6552-3704", "0571 8888 0896", "139 5095 2833",
    ]
    static let cards = ["4111 1111 1111 1111", "4111-1111-1111-1111", "3782 822463 10005", "6222 5286 1773 0515 457"]
    static let numbers = phones + cards
    static let breaks = ["\n", "\r\n"]
    static let labels = ["", "Tel: ", "- ", "Ann: "]
    static let completeNumbers = ["+1 415 555 2671", "+86 138 0013 8000", "+44 20 7946 0958", "+852 2123 4567"]

    struct Sent {
        let text: String
        let redaction: Redaction
        let isHidden: [Bool]

        init(_ original: String, words: [String] = []) throws {
            var redaction = try #require(Redaction(RedactionSettings(enabled: true, customWords: words)))
            text = redaction.hide(original)
            self.redaction = redaction
            let values = Dictionary(uniqueKeysWithValues: redaction.hidden.map { ($0.placeholder, $0.value) })
            isHidden = try Self.placeholders(in: text).reduce(into: (hidden: [Bool](), end: 0)) { read, range in
                let value = try #require(values[(redaction.texts[0].sent as NSString).substring(with: range)])
                read.hidden += Array(repeating: false, count: range.location - read.end) + Array(repeating: true, count: value.utf16.count)
                read.end = NSMaxRange(range)
            }.hidden
        }

        static func placeholders(in text: String) throws -> [NSRange] {
            try NSRegularExpression(pattern: #"\[(EMAIL|PHONE|CARD|KEY|IP|ITEM)_\d+\]"#)
                .matches(in: text, range: NSRange(location: 0, length: text.utf16.count)).map(\.range)
        }

        func shownDigits(of number: String, at offset: Int) -> [Int] {
            number.utf16.enumerated().filter { index, unit in
                (0x30...0x39).contains(unit) && !(isHidden.indices.contains(offset + index) && isHidden[offset + index])
            }.map(\.offset)
        }
    }

    static func expectSent(_ text: String, _ wanted: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let sent = try Sent(text)
        #expect(sent.text == wanted, "\(text.debugDescription)", sourceLocation: sourceLocation)
        #expect(sent.redaction.restore(sent.text) == text, sourceLocation: sourceLocation)
    }

    static func expectEveryDigitHidden(_ lines: [(label: String, number: String)], by separator: String,
                                       sourceLocation: SourceLocation = #_sourceLocation) throws {
        let text = lines.map { $0.label + $0.number }.joined(separator: separator)
        let sent = try Sent(text)
        var offset = 0
        for line in lines {
            let shown = sent.shownDigits(of: line.number, at: offset + line.label.utf16.count)
            #expect(shown.isEmpty, "\(text.debugDescription) went out as \(sent.text.debugDescription)", sourceLocation: sourceLocation)
            offset += (line.label + line.number + separator).utf16.count
        }
        #expect(sent.redaction.restore(sent.text) == text, sourceLocation: sourceLocation)
    }

    @Test(arguments: numbers)
    func eachOfTheseNumbersIsHiddenWhole(_ number: String) throws {
        try Self.expectSent(number, Self.cards.contains(number) ? "[CARD_1]" : "[PHONE_1]")
    }

    @Test(arguments: numbers, numbers)
    func noDigitOfANumberUnderAnotherGoesOut(_ above: String, _ below: String) throws {
        for separator in Self.breaks { try Self.expectEveryDigitHidden([("", above), ("", below)], by: separator) }
    }

    @Test(arguments: numbers, numbers)
    func noDigitGoesOutWhenALineHasALabel(_ above: String, _ below: String) throws {
        for separator in Self.breaks {
            for first in Self.labels {
                for second in Self.labels where first + second != "" {
                    try Self.expectEveryDigitHidden([(first, above), (second, below)], by: separator)
                }
            }
        }
    }

    @Test(arguments: [
        ("+1 415 555 2671\n415-555-1234", "[PHONE_1]\n[PHONE_2]"),
        ("+1 415 555 2671\r\n4111-1111-1111-1111", "[PHONE_1]\r\n[CARD_1]"),
        ("+65 6123 4567\n010-6552-3704", "[PHONE_1]\n[PHONE_2]"),
        ("+86 138 0013 8000\n4111 1111 1111 1111", "[PHONE_1]\n[CARD_1]"),
        ("0571 8888 0896\n0571 8888 0176", "[PHONE_1]\n[PHONE_2]"),
    ])
    func eachNumberHasItsOwnPlaceholderAndTheLineBreakStays(_ text: String, _ wanted: String) throws {
        try Self.expectSent(text, wanted)
    }

    @Test(arguments: completeNumbers, ["3 people", "42", "2. Bob", "10 minutes please", "2026"])
    func aCompleteNumberTakesNothingOfTheNextLine(_ number: String, _ next: String) throws {
        for separator in Self.breaks { try Self.expectSent(number + separator + next, "[PHONE_1]" + separator + next) }
    }

    @Test(arguments: [
        ("+44 20 7946\n0958", "[PHONE_1]"), ("+86 138 0013\n8000", "[PHONE_1]"), ("+86 138 0013\n8000: call me", "[PHONE_1]: call me"),
        ("+1 415\n555-0132", "[PHONE_1]"), ("138 0013\n8000", "[PHONE_1]"), ("4111 1111\n1111 1111", "[CARD_1]"),
    ])
    func aNumberThatALineBreakCutsIsHiddenWhole(_ text: String, _ wanted: String) throws {
        try Self.expectSent(text, wanted)
    }
}

extension NumbersUnderEachOtherAcceptanceTests {
    static let card = "4111 1111 1111 1111"

    @Test(arguments: [" ", "\n"])
    func theClockBeforeACardStaysReadable(_ gap: String) throws {
        for minute in 0..<60 {
            let clock = "14:" + String(format: "%02d", minute)
            try Self.expectSent(clock + gap + Self.card, clock + gap + "[CARD_1]")
        }
    }

    @Test func theDateAboveACardStaysReadable() throws {
        for day in 1...31 { try Self.expectSent("12/\(day)\n" + Self.card, "12/\(day)\n[CARD_1]") }
    }

    @Test(arguments: [
        ("Order 0482\n4111 1111 1111 1111", "Order 0482\n[CARD_1]"), ("+86 138 0013 8000 3 people", "[PHONE_1] 3 people"),
    ])
    func whatStandsBesideANumberStaysReadable(_ text: String, _ wanted: String) throws { try Self.expectSent(text, wanted) }

    @Test(arguments: [
        ("0571 8888 3712", "139 9847 9828"), ("+1 415 555 4487", "090-0660-1104"), ("+81 90-5576-0154", "090-3166-8776"),
        ("+49 30 901820", "0571 8888 8379"), ("+1 415 555 4349", "4111 1111 1111 1111"),
    ])
    func twoNumbersOnOneLineAreBothHidden(_ first: String, _ second: String) throws {
        try Self.expectEveryDigitHidden([("", first), ("", second)], by: " ")
    }
}
