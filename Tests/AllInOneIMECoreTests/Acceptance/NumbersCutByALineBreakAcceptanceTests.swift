import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersCutByALineBreakAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    static let cutNumbers = [
        ("4111 1111 1111\n1111 / 12/28", "[CARD_1] / 12/28"), ("4111 1111 1111\n1111/12/28", "[CARD_1]/12/28"),
        ("4111 1111 1111\n1111 / exp 12/28 / 123", "[CARD_1] / exp 12/28 / 123"), ("3056 227012\n4897/12/28", "[CARD_1]/12/28"),
        ("4111 1111 1111\n1111年", "[CARD_1]年"), ("+44 20 7946\n0958 / +44 20 7946 0959", "[PHONE_1] / [PHONE_2]"),
        ("+33 1 23 45 67\n89: Marie", "[PHONE_1]: Marie"), ("+33 1 23 45 67\n12: Marie", "[PHONE_1]: Marie"),
    ]
    static let around = [("", ""), ("Ann: ", ""), ("Ann: hello\n", "\nBob: ok"), ("这是 ", " thanks")]
    static let datesAndClocks = ["2026/12/22", "2026-12-22", "22/12/2026", "12/22 ok", "14:32", "3点", "3시", "12月22日"]
    static let endings = ["", " ok", "\nBob: ok", " / 12/28", "/12/28", ": Marie", "年"]
    static let beginsADate = #"^(?:[0-9]{1,2}(?:/[0-9]|:[0-9]{2}|[点點时時시月월日号號일])|(?:19|20)[0-9]{2}(?:/[0-9]|-[0-9]{1,2}-[0-9]|[年년]))"#

    @Test(arguments: cutNumbers)
    func aNumberThatGoesOnUnderTheBreakIsHiddenWhole(_ text: String, _ wanted: String) throws {
        for lineBreak in Pairs.breaks {
            for (before, after) in Self.around {
                try Pairs.expectSent(before + text.replacingOccurrences(of: "\n", with: lineBreak) + after, before + wanted + after)
            }
        }
    }

    @Test(arguments: Pairs.numbers, datesAndClocks)
    func aDateOrAClockUnderACompleteNumberStays(_ number: String, _ next: String) throws {
        let placeholder = Pairs.cards.contains(number) ? "[CARD_1]" : "[PHONE_1]"
        for lineBreak in Pairs.breaks {
            for (before, after) in Self.around {
                try Pairs.expectSent(before + number + lineBreak + next + after, before + placeholder + lineBreak + next + after)
            }
        }
    }

    @Test(arguments: ["6222 3915 2107 5186", "6222 5469 7202 8071", "6222 5682 2465 4488"], ["045", "335 ok", "935: Marie"])
    func aNumberOfNineteenDigitsEndsAtTheBreakWhereSixteenAreAWholeCard(_ card: String, _ next: String) throws {
        for lineBreak in Pairs.breaks { try Pairs.expectSent(card + lineBreak + next, "[CARD_1]" + lineBreak + next) }
    }

    struct Cut {
        let number: String
        let ending: String
        let firstLine: String
        let secondLine: String

        var isCutBelowAWholeCard: Bool { Redaction.isCard(firstLine.compactMap(\.wholeNumberValue)) }
        var mayGoOnAsADate: Bool { secondLine.range(of: NumbersCutByALineBreakAcceptanceTests.beginsADate, options: .regularExpression) != nil }

        init(_ number: String, at gap: String.Index, _ ending: String) {
            self.number = number
            self.ending = ending
            firstLine = String(number[..<gap])
            secondLine = String(number[number.index(after: gap)...]) + ending
        }

        static func all(of number: String, _ ending: String) throws -> [Cut] {
            guard try Pairs.Sent(number + ending).shownDigits(of: number, at: 0).isEmpty else { return [] }
            return number.indices.filter { " -".contains(number[$0]) }.map { Cut(number, at: $0, ending) }
        }

        func leak(_ lineBreak: String) throws -> String? {
            let text = firstLine + lineBreak + secondLine, sent = try Pairs.Sent(text)
            let shown = sent.shownDigits(of: String(text.dropLast(ending.count)), at: 0)
            return shown.isEmpty && sent.redaction.restore(sent.text) == text ? nil : "\(text.debugDescription) went out as \(sent.text.debugDescription)"
        }
    }

    static func cuts(_ ending: String) throws -> [Cut] {
        var writer = Writer(seed: 20_261_223)
        return try (0..<600).flatMap { index in
            let number = index % 3 == 0 ? writer.base.card() : writer.base.filled(Writer.phones[index % Writer.phones.count])
            return try Cut.all(of: number, ending)
        }
    }

    @Test(arguments: Pairs.breaks)
    func ofRandomNumbersCutAtEveryGroupOneOfAHundredShowsADigit(_ lineBreak: String) throws {
        var leaks: [String] = [], wrong: [String] = [], count = 0
        for ending in Self.endings {
            for cut in try Self.cuts(ending) {
                count += 1
                guard let leak = try cut.leak(lineBreak) else { continue }
                leaks.append(leak)
                if !cut.mayGoOnAsADate, !cut.isCutBelowAWholeCard { wrong.append(leak) }
            }
        }
        print("NumbersCutByALineBreak, by \(lineBreak.debugDescription): \(leaks.count) of \(count) show a digit")
        #expect(count > 9000 && wrong.isEmpty, "\(wrong.count) of \(count), no date on the second line:\n\(wrong.prefix(12).joined(separator: "\n"))")
        #expect(leaks.count * 100 <= count, "\(leaks.count) of \(count):\n\(leaks.prefix(12).joined(separator: "\n"))")
    }
}
