import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TwoNumbersWithASlashAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Behind = NumbersBehindANameAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    static let firsts = Writer.phones.filter { $0.hasSuffix("####") }
    static let written = [
        ("13800138000/13943566461", "[PHONE_1]/[PHONE_2]"), ("138 0013 8000/139 4356 6461", "[PHONE_1]/[PHONE_2]"),
        ("138 0013 8000/0571 8888 7454", "[PHONE_1]/[PHONE_2]"), ("138-0013-8000/139-4356-6461", "[PHONE_1]/[PHONE_2]"),
        ("138 0013 8000 / 139 4356 6461", "[PHONE_1] / [PHONE_2]"), ("13800138000/+86 139 4356 6461", "[PHONE_1]/[PHONE_2]"),
        ("张三/0571-8888-7454/138 0013 8000", "张三/[PHONE_1]/[PHONE_2]"), ("4111 1111 1111 1111/139 4356 6461", "[CARD_1]/[PHONE_1]"),
        ("13800138000/13943566461/0571 8888 7454", "[PHONE_1]/[PHONE_2]/[PHONE_3]"),
    ]

    @Test(arguments: written)
    func eachHasItsPlaceholder(_ text: String, _ wanted: String) throws {
        for (before, after) in [("", ""), ("电话：", " ok"), ("好的\n", "\nBob: ok")] { try Pairs.expectSent(before + text + after, before + wanted + after) }
    }

    @Test(arguments: firsts)
    func ofTwoRandomNumbersNoDigitIsLeft(_ pattern: String) throws {
        var writer = Writer(seed: 20_261_223)
        for other in Behind.localPhones {
            for _ in 0..<10 {
                let first = writer.base.filled(pattern), second = writer.base.filled(other)
                for start in ["", "电话：", "张三/", "Ann: "] {
                    try Pairs.expectSent(start + first + "/" + second, start + "[PHONE_1]/[PHONE_2]")
                }
            }
        }
    }
}
