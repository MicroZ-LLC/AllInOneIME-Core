import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersUnderEachOtherSweepAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests

    struct Line {
        let label: String
        let text: String
        let isNumber: Bool
    }

    struct Writer {
        static let phones = [
            "+1 415 555 ####", "+65 6### ####", "+86 138 #### ####", "+44 20 7946 ####", "+81 90-####-####", "+33 1 ## ## ## ##",
            "+49 30 90####", "415-555-####", "010-6###-####", "0571 8888 ####", "139 #### ####",
        ]
        static let cards = ["4### #### #### ####", "4###-####-####-####", "37## ###### #####", "6222 #### #### #### ###"]
        static let words = ["ok", "thanks", "好的", "see you", "Bob"]
        static let labels = ["Tel: ", "- ", "Ann: ", "电话：", "Card: "]
        var random: SplitMix64

        mutating func filled(_ pattern: String) -> String {
            String(pattern.map { $0 == "#" ? Character(String(Int.random(in: 0...9, using: &random))) : $0 })
        }

        mutating func card() -> String {
            let open = filled(Self.cards.randomElement(using: &random) ?? "")
            return (0...9).map { open.dropLast() + String($0) }.first { Redaction.isCard($0.compactMap(\.wholeNumberValue)) } ?? open
        }

        mutating func other() -> String {
            let (day, minute) = (Int.random(in: 1...28, using: &random), Int.random(in: 10...59, using: &random))
            switch Int.random(in: 0...4, using: &random) {
            case 0: return "2026-12-\(day + 10 > 28 ? 28 : day + 10)"
            case 1: return "12/\(day)"
            case 2: return "14:\(minute)"
            case 3: return "$\(day).\(minute)"
            default: return Self.words.randomElement(using: &random) ?? ""
            }
        }

        mutating func line() -> Line {
            let label = Int.random(in: 0...4, using: &random) == 0 ? Self.labels.randomElement(using: &random) ?? "" : ""
            switch Int.random(in: 0...5, using: &random) {
            case 0...2: return Line(label: label, text: filled(Self.phones.randomElement(using: &random) ?? ""), isNumber: true)
            case 3: return Line(label: label, text: card(), isNumber: true)
            default: return Line(label: label, text: other(), isNumber: false)
            }
        }

        mutating func lines() -> [Line] { (0..<Int.random(in: 2...4, using: &random)).map { _ in line() } }
    }

    static func leak(in lines: [Line]) throws -> String? {
        let text = lines.map { $0.label + $0.text }.joined(separator: "\n")
        let sent = try Pairs.Sent(text)
        var offset = 0
        for line in lines {
            let start = offset + line.label.utf16.count
            offset = start + line.text.utf16.count + 1
            guard line.isNumber, !sent.shownDigits(of: line.text, at: start).isEmpty,
                  try Pairs.Sent(line.text).shownDigits(of: line.text, at: 0).isEmpty else { continue }
            return "\(text.debugDescription) went out as \(sent.text.debugDescription)"
        }
        return sent.redaction.restore(sent.text) == text ? nil : "\(text.debugDescription) did not come back"
    }

    @Test func inRandomListsNoDigitOfANumberGoesOut() throws {
        var writer = Writer(random: SplitMix64(seed: 20_261_223))
        let leaks = try (0..<3000).compactMap { _ in try Self.leak(in: writer.lines()) }
        #expect(leaks.isEmpty, "\(leaks.count) of 3000:\n\(leaks.prefix(20).joined(separator: "\n"))")
    }

    @Test func aLongTextWithTwoThousandNumbersIsDoneInUnderTwoSeconds() throws {
        var writer = Writer(random: SplitMix64(seed: 7))
        let text = (0..<2000).map { index in
            let number = index % 4 == 3 ? writer.card() : writer.filled(Writer.phones[index % Writer.phones.count])
            return number + "\n" + String(repeating: "word ", count: 10).prefix(48 - number.count) + "\n"
        }.joined()
        try #require(text.count == 100_000)
        var redaction = try #require(Redaction(RedactionSettings(enabled: true)))
        var sent = ""
        let time = Timing.cpuTime { sent = redaction.hide(text) }
        #expect(time < .seconds(2), "\(time)")
        #expect(try Pairs.Sent.placeholders(in: sent).count >= 1900)
    }
}
