import Foundation
import Testing
@testable import AllInOneIMECore

struct PhonesBeforeADateAcceptanceTests {
    typealias Numbers = PhonesAndCardsBesideDatesAcceptanceTests
    typealias Sent = Numbers.Sent

    enum Form: String, CaseIterable, Sendable {
        case hyphens, hyphensWithoutZeros, yearFirstWithSlashes, yearFirstWithSlashesAndZeros, yearLastWithSlashes, yearLastWithSlashesAndZeros
        case dots, dotsWithoutZeros, yearFirstWithDots

        func date(_ month: Int, _ day: Int, _ year: Int) -> String {
            switch self {
            case .hyphens: String(format: "%d-%02d-%02d", year, month, day)
            case .hyphensWithoutZeros: "\(year)-\(month)-\(day)"
            case .yearFirstWithSlashes: "\(year)/\(month)/\(day)"
            case .yearFirstWithSlashesAndZeros: String(format: "%d/%02d/%02d", year, month, day)
            case .yearLastWithSlashes: "\(month)/\(day)/\(year)"
            case .yearLastWithSlashesAndZeros: String(format: "%02d/%02d/%d", month, day, year)
            case .dots: String(format: "%02d.%02d.%d", day, month, year)
            case .dotsWithoutZeros: "\(day).\(month).\(year)"
            case .yearFirstWithDots: String(format: "%d.%02d.%02d", year, month, day)
            }
        }
    }

    static let named: [Sent] = [
        Numbers.phone("+49 30 901820", then: " 2026-12-02"), Numbers.phone("+49 151 23456789", then: " 2026-12-02 14:32"),
        Numbers.phone("+44 20 7946 0958", then: " 2026-12-02"), Numbers.phone("+1 415 555 0132", then: " 12/2/2026"),
        Numbers.phone("+49 30 901820", then: " 2026/12/02"), Numbers.phone("+49 151 23456789", then: " 2026/12/02 14:32"),
        Numbers.phone("+44 20 7946 0958", then: " 2026/12/02"), Numbers.phone("+1 415 555 0132", then: " 2026/12/2"),
        Numbers.phone("+49 30 901820", then: " 12/2/2026"), Numbers.phone("+49 151 23456789", then: " 12/02/2026 14:32"),
        Numbers.phone("+44 20 7946 0958", then: " 12/2/2026"), Numbers.phone("+49 30 901820", then: " 2026-12-03"),
        Numbers.phone("+49 30 901820", then: " 2026-1-2"), Numbers.phone("+49 151 23456789", then: " 1999-12-01"),
        Numbers.phone("+49 30 901820", then: " 02.12.2026"), Numbers.phone("+49 151 23456789", then: " 2.12.2026 14:32"),
        Numbers.phone("+49 30 9018", then: " 2026-12-02"), Numbers.phone("+49 30 9018", then: " 02.12.2026"),
        Numbers.phone("+49 30 901820", then: " 14:32"), Numbers.phone("+49 30 9018", then: " 14:32"),
        Numbers.phone("+49 30 901820", then: " 0:00"), Numbers.phone("+49 151 23456789", then: " 23:59"),
    ]
    static let phones = NumbersAroundClocksSweepAcceptanceTests.phones + [
        "+49 151 23456789", "+43 1 5123456", "+39 06 1234 5678", "+41 44 668 18 00", "+352 27 12 34 56", "+886 2 2720 8889", "+852 2345 6789",
    ]
    static let days: [(month: Int, day: Int)] = (1...12).map { ($0, 2) } + (1...31).map { (12, $0) }
    static let clocks = (0..<24).flatMap { hour in
        [0, 5, 14, 32, 59].flatMap { [String(format: "%d:%02d", hour, $0)] + (hour < 10 ? [String(format: "%02d:%02d", hour, $0)] : []) }
    }
    static let endInAYear = ["+49 30 9018 2026", "+49 30 9018 1999", "+49 30 9018 2099", "+43 1 5123 2026", "+39 06 1234 2026"]

    static func wrong(_ phone: String, _ rests: [String], before: String, after: String) throws -> [String] {
        try rests.compactMap { rest in
            let text = before + phone + " " + rest + after
            let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(text))
            return sent == before + "[PHONE_1] " + rest + after && redaction.restore(sent) == text ? nil : "\(text.debugDescription) gives \(sent.debugDescription)"
        }
    }

    @Test(arguments: named)
    func theNumberIsHiddenWholeAndTheDateStays(_ wanted: Sent) throws {
        try Numbers.expect(wanted)
        for (before, after) in [("call ", ""), ("", ", thanks"), ("Ann: my number is ", "\nBob: ok")] {
            try Numbers.expect(Sent(text: before + wanted.text + after, sent: before + wanted.sent + after, values: wanted.values))
        }
    }

    @Test(arguments: phones, Form.allCases)
    func everyDigitOfEveryDateStays(_ phone: String, _ form: Form) throws {
        let dates = [1999, 2026].flatMap { year in Self.days.map { form.date($0.month, $0.day, year) } }
        for (before, after) in [("", ""), ("call ", " 14:32")] {
            let wrong = try Self.wrong(phone, dates, before: before, after: after)
            #expect(wrong.isEmpty, "\(wrong.count) of \(dates.count): \(wrong.prefix(4))")
        }
    }

    @Test(arguments: phones)
    func everyDigitOfEveryClockTimeStays(_ phone: String) throws {
        for (before, after) in [("", ""), ("call ", ", thanks"), ("Ann: ", " 02.12.2026")] {
            let wrong = try Self.wrong(phone, Self.clocks, before: before, after: after)
            #expect(wrong.isEmpty, "\(wrong.count) of \(Self.clocks.count): \(wrong.prefix(4))")
        }
    }

    @Test(arguments: endInAYear)
    func aNumberThatMerelyEndsInAYearIsHiddenWhole(_ phone: String) throws {
        for (before, after) in [("", ""), ("call ", ""), ("", " today"), ("call ", ", please"), ("", "\nBob: ok"), ("", "\n2026-12-02"), ("", " - thanks")] {
            try Numbers.expect(Numbers.phone(phone, after: before, then: after))
        }
    }
}
