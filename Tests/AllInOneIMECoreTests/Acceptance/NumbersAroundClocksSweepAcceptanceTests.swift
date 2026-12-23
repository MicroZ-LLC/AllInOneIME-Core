import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersAroundClocksSweepAcceptanceTests {
    enum Place: CaseIterable, Sendable {
        case before, after, above, below

        func around(_ stamp: String) -> (before: String, after: String) {
            switch self {
            case .before: (stamp + " ", "")
            case .after: ("", " " + stamp)
            case .above: (stamp + "\n", "")
            case .below: ("", "\n" + stamp)
            }
        }
    }

    struct Stamp {
        let text: String
        let last: String
    }

    static let cards = [
        "4111 1111 1111 1111", "4111-1111-1111-1111", "3782 822463 10005", "3782-822463-10005", "3056 930902 5904", "3056-930902-5904",
        "622848 0402564890018", "622848-0402564890018", "4111111111111111", "378282246310005", "30569309025904", "6228480402564890018",
    ]
    static let phones = [
        "+86 138 0013 8000", "+1 415 555 0132", "+1 (415) 555-0132", "+44 20 7946 0958", "+33 1 23 45 67 89", "+81 90 1234 5678",
        "+49 30 901820", "+7 912 345-67-89", "+8613800138000",
    ]
    static let stamps: [Stamp] = (0..<60).map { minute in
        let two = String(format: "%02d", minute)
        return Stamp(text: "\(minute % 24):\(two)", last: ":" + two)
    } + (1...31).flatMap { day in
        let two = String(format: "%02d", day)
        return [Stamp(text: "12/\(day)", last: "/\(day)"), Stamp(text: "2026-12-\(two)", last: "-" + two), Stamp(text: "12月\(day)日", last: "月\(day)日")]
    }

    static func hide(_ number: String, _ stamp: Stamp, _ place: Place) throws -> (before: String, sent: String, after: String, back: Bool) {
        let (before, after) = place.around(stamp.text)
        let text = before + number + after
        let (sent, redaction) = try CardUnderADateAcceptanceTests.hidden(PromptText(text))
        return (before, sent, after, redaction.restore(sent) == text)
    }

    @Test(arguments: cards, Place.allCases)
    func noDigitOfACardIsLeftAndNothingElseIsHidden(_ card: String, _ place: Place) throws {
        let wrong = try Self.stamps.compactMap { stamp -> String? in
            let (before, sent, after, back) = try Self.hide(card, stamp, place)
            return sent == before + "[CARD_1]" + after && back ? nil : "\(stamp.text): \(sent.debugDescription)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(Self.stamps.count): \(wrong.prefix(12))")
    }

    @Test(arguments: phones, Place.allCases)
    func noDigitOfAPhoneNumberIsLeftAndTheMinuteAndTheDayStay(_ phone: String, _ place: Place) throws {
        let wrong = try Self.stamps.compactMap { stamp -> String? in
            let (before, sent, after, back) = try Self.hide(phone, stamp, place)
            let hidden = String(sent.dropFirst(before.count)).prefixMatch(of: /\+?\[(?:PHONE|CARD)_1\]/)
            let rest = hidden.map { String(sent.dropFirst(before.count + $0.output.count)) } ?? ""
            let whole = hidden != nil && sent.hasPrefix(before) && after.hasSuffix(rest) && (after.isEmpty || rest.hasSuffix(stamp.last))
            return whole && back ? nil : "\(stamp.text): \(sent.debugDescription)"
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(Self.stamps.count): \(wrong.prefix(12))")
    }
}
