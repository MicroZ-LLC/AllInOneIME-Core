import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersAfterAMarkAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    static let texts = [
        "电话（139 4356 6461 0571 8888 7454）", "(139 4356 6461 0571 8888 7454)", "张三，139 4356 6461 0571 8888 7454",
        "（139 9573 5111 0571 8888 0368 ok", "+63 2 1724 4573 0571 3343 6435", "+49 30 6487 0596 6023 5925",
    ]
    static let marks = [
        "（", "(", "，", "、", "。", "；", ";", ",", "!", "！", "?", "？", "【", "[", "{", "《", "<", "“", "\"", "'", "「", "*", "=", "|", "~",
        "～", "·", "—", "•", "&", "：", ":",
    ]

    static let hours = [
        ("14:139 4356 6461 0571 8888 7454", "14:139 [CARD_1]"), ("14：139 4356 6461 0571 8888 7454", "14：139 [CARD_1]"),
        ("9:139 9573 5111 0571 8888 0368", "9:139 9573 [CARD_1]"), ("14:139 4356 6461", "14:[PHONE_1]"),
    ]

    static func digitsLeft(in text: String) throws -> String {
        let left = NSMutableString(string: text)
        for range in try Pairs.Sent.placeholders(in: text).reversed() { left.replaceCharacters(in: range, with: "") }
        return String(left).filter { ("0"..."9").contains($0) }
    }

    static func expectNoDigit(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let sent = try Pairs.Sent(text), left = try digitsLeft(in: sent.text)
        #expect(left.isEmpty, "\(text.debugDescription) went out as \(sent.text.debugDescription)", sourceLocation: sourceLocation)
        #expect(sent.redaction.restore(sent.text) == text, sourceLocation: sourceLocation)
    }

    @Test(arguments: texts)
    func noDigitOfTheTwoNumbersIsLeft(_ text: String) throws {
        for (before, after) in [("", ""), ("Ann: ", "\nBob: ok"), ("好的\n", " 谢谢")] { try Self.expectNoDigit(before + text + after) }
    }

    @Test(arguments: hours)
    func afterTheHourOfAClockItStaysAsItIs(_ text: String, _ wanted: String) throws { try Pairs.expectSent(text, wanted) }

    static func pairWithACardAcross(by writer: inout Writer) -> (first: String, second: String) {
        let open = writer.base.filled("139 4### ###"), second = writer.base.filled("0571 8888 ####")
        let first = (0...9).map { open + String($0) }.first {
            Redaction.isCard(($0.dropFirst(4) + second.prefix(9)).compactMap(\.wholeNumberValue))
        }
        return (first ?? open, second)
    }

    static func expectNumbersHidden(after mark: String) throws {
        var writer = Writer(seed: 20_261_223)
        for _ in 0..<150 {
            let first = writer.base.filled(writer.pick(Writer.phones)), second = writer.base.filled(writer.pick(Writer.phones))
            try Pairs.expectSent("张三" + mark + first, "张三" + mark + "[PHONE_1]")
            try expectNoDigit("张三" + mark + first + " " + second)
        }
        for _ in 0..<40 {
            let (first, second) = pairWithACardAcross(by: &writer)
            try expectNoDigit("张三" + mark + first + " " + second)
        }
    }

    @Test(arguments: marks)
    func aNumberAfterAMarkIsHiddenToItsFirstDigit(_ mark: String) throws { try Self.expectNumbersHidden(after: mark) }

    @Test(arguments: ["…", "……", "..."])
    func aNumberAfterDotsIsHiddenToo(_ dots: String) throws { try Self.expectNumbersHidden(after: dots) }
}
