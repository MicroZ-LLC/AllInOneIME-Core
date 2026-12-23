import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersWithWideGapsAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests

    enum Filler: String, CaseIterable, Sendable {
        case spaces = " "
        case tabs = "\t"
    }

    struct Gap {
        let filler: Filler
        let width: Int
        let above: Int

        var text: String {
            String(repeating: filler.rawValue, count: above) + "\n" + String(repeating: filler.rawValue, count: width - above)
        }
        var name: String { "\(above) \(filler), a line break, \(width - above) \(filler)" }

        static func all(of filler: Filler) -> [Gap] {
            [600, 1_100, 2_000].flatMap { width in [0, width / 2, width].map { Gap(filler: filler, width: width, above: $0) } }
        }
    }

    static let cards = ["4111 1111 1111 1111", "3782 822463 10005"]
    static let phones = ["+86 138 0013 8000", "0571 8888 8174"]
    static let lengthsBefore = [20, 300, 509, 512, 1_015, 1_500, 2_040, 2_047, 2_048, 4_090, 4_096, 5_000]

    static func answer(to number: String, behind length: Int) throws -> String {
        let before = String(String(repeating: "good morning to all of you, ", count: length / 28 + 1).prefix(length - 1)) + "\n"
        let text = before + number + "\nthanks", sent = try Pairs.Sent(text)
        #expect(before.count == length && sent.redaction.restore(sent.text) == text)
        return sent.text.hasPrefix(before) ? String(sent.text.dropFirst(length)) : "changed before the number: \(sent.text)"
    }

    @Test(arguments: cards + phones, Filler.allCases)
    func withOneSuchGapItIsHiddenWholeWhateverStandsBefore(_ number: String, _ filler: Filler) throws {
        let groups = number.components(separatedBy: " "), wanted = (Self.cards.contains(number) ? "[CARD_1]" : "[PHONE_1]") + "\nthanks"
        for gap in Gap.all(of: filler) {
            for place in 1..<groups.count {
                let written = groups[..<place].joined(separator: " ") + gap.text + groups[place...].joined(separator: " ")
                let others = try Self.lengthsBefore.filter { try Self.answer(to: written, behind: $0) != wanted }
                #expect(others.isEmpty, "\(number), behind group \(place) \(gap.name): not hidden whole behind \(others) characters")
            }
        }
    }

    @Test(arguments: cards + phones, Filler.allCases)
    func withSuchGapsEverywhereTheAnswerIsTheSameWhateverStandsBefore(_ number: String, _ filler: Filler) throws {
        for gap in Gap.all(of: filler) {
            let written = number.replacingOccurrences(of: " ", with: gap.text)
            let first = try Self.answer(to: written, behind: Self.lengthsBefore[0])
            let others = try Self.lengthsBefore.filter { try Self.answer(to: written, behind: $0) != first }
            #expect(others.isEmpty, "\(number), between its groups \(gap.name): another answer behind \(others) characters")
        }
    }
}
