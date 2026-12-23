import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersBesideDatesSweepAcceptanceTests {
    typealias Phones = PhonesBeforeADateAcceptanceTests
    typealias Clocks = NumbersAroundClocksSweepAcceptanceTests

    enum Side: CaseIterable, Sendable {
        case before, after

        func line(_ stamp: String, _ number: String) -> String { self == .before ? "\(stamp) \(number)" : "\(number) \(stamp)" }
    }

    static let local = [
        "138 0013 8000", "139 0571 1234", "138-0013-8000", "13800138000", "010 6552 9988", "0571 8765 4321", "0571-87654321", "(415) 555-0132",
        "415-555-0132", "415 555 0132", "030 901820", "0151 23456789", "090-1234-5678", "0912 345 678",
    ]
    static let numbers = local + Clocks.cards
    static let noNumbers = ["345 6789", "2345 6789", "120 1500", "0571 8765", "0012 3456"]
    static let chineseDates = (1990...2035).map { "\($0)年12月2日" }

    static func dates(_ form: Phones.Form) -> [String] { Phones.days.map { form.date($0.month, $0.day, 2026) } }

    static func sent(_ text: String) throws -> String {
        let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(text))
        #expect(redaction.restore(sent) == text)
        return sent
    }

    static func expectWhole(_ number: String, _ side: Side, _ stamps: [String], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let placeholder = Clocks.cards.contains(number) ? "[CARD_1]" : "[PHONE_1]"
        let wrong = try stamps.compactMap { stamp in
            let sent = try sent(side.line(stamp, number))
            return sent == side.line(stamp, placeholder) ? nil : "\(side.line(stamp, number)) gives \(sent)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(stamps.count): \(wrong.prefix(4))", sourceLocation: sourceLocation)
    }

    @Test(arguments: numbers, Phones.Form.allCases)
    func everyDigitOfADateStays(_ number: String, _ form: Phones.Form) throws {
        for side in Side.allCases { try Self.expectWhole(number, side, Self.dates(form)) }
    }

    @Test(arguments: numbers)
    func everyDigitOfAClockTimeStays(_ number: String) throws {
        for side in Side.allCases { try Self.expectWhole(number, side, Phones.clocks) }
    }

    @Test(arguments: numbers + Phones.phones)
    func everyDigitOfAChineseDateStays(_ number: String) throws {
        for side in Side.allCases { try Self.expectWhole(number, side, Self.chineseDates) }
    }

    @Test(arguments: noNumbers)
    func digitsThatAreNoNumberTakeNothingFromTheDateOrClockBesideThem(_ digits: String) throws {
        let stamps = Phones.clocks + Phones.Form.allCases.flatMap(Self.dates)
        for side in Side.allCases {
            let wrong = try stamps.compactMap { stamp in
                let line = side.line(stamp, digits), sent = try Self.sent(line)
                return (side == .before ? sent.hasPrefix(stamp + " ") : sent.hasSuffix(" " + stamp)) ? nil : "\(line) gives \(sent)"
            }
            #expect(wrong.isEmpty, "\(wrong.count) of \(stamps.count): \(wrong.prefix(4))")
        }
    }
}
