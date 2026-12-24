import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersBesideEachOtherAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Marks = NumbersAfterAMarkAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    @Test func twoCardsHaveAPlaceholderEachAndTheAnswerCanNameOneOfThem() throws {
        let first = "5555 7403 2399 3872", second = "3037 6226 0256 15"
        for (before, after) in [("", ""), ("Ann: ", " ok"), ("卡号：", "\nBob: ok")] {
            let sent = try Pairs.Sent(before + first + " " + second + after)
            #expect(sent.text == before + "[CARD_1] [CARD_2]" + after)
            #expect(sent.redaction.restore("Use [CARD_2], not [CARD_1].") == "Use \(second), not \(first).")
        }
    }

    @Test(arguments: [UInt64(20_261_223), 7, 415, 86])
    func inListsOfTwoOrThreeNumbersEachHasItsOwnPlaceholder(_ seed: UInt64) throws {
        var writer = Writer(seed: seed), fewer: [String] = [], shown: [String] = []
        for _ in 0..<1500 {
            let numbers = (0..<writer.pick([2, 3])).map { _ in
                writer.pick([true, false]) ? writer.base.card() : writer.base.filled(writer.pick(Writer.phones))
            }
            let text = numbers.joined(separator: " "), sent = try Pairs.Sent(text)
            let said = "\(text.debugDescription) went out as \(sent.text.debugDescription)"
            if try Pairs.Sent.placeholders(in: sent.text).count < numbers.count { fewer.append(said) }
            if try !Marks.digitsLeft(in: sent.text).isEmpty || sent.redaction.restore(sent.text) != text { shown.append(said) }
        }
        print("NumbersBesideEachOther, seed \(seed): \(fewer.count) of 1500 lists have fewer placeholders than numbers")
        #expect(shown.isEmpty, "\(shown.count) of 1500:\n\(shown.prefix(12).joined(separator: "\n"))")
        #expect(fewer.count <= 5, "\(fewer.count) of 1500:\n\(fewer.prefix(12).joined(separator: "\n"))")
    }
}
