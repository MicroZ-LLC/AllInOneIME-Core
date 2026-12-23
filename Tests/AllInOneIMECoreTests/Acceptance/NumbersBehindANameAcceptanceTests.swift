import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersBehindANameAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests
    typealias Marks = NumbersAfterAMarkAcceptanceTests
    typealias Writer = NumbersOnOneLineAcceptanceTests.Writer

    static let marks = ["_", ".", "#", "/", "-"]
    static let localPhones = Writer.phones.filter { !$0.hasPrefix("+") } + ["0571-8888-####", "0571-8888 ####"]
    static let named = [
        ("张三/138 0013 8000", "张三/[PHONE_1]"), ("张三/13800138000", "张三/[PHONE_1]"), ("张三-0571-8888 7454", "张三-[PHONE_1]"),
        ("电话#139 4356 6461", "电话#[PHONE_1]"), ("テル-090-1234-5678", "テル-[PHONE_1]"), ("전화/010-1234-5678", "전화/[PHONE_1]"),
        ("Tel.415-555-0132", "Tel.[PHONE_1]"), ("HP.010-1234-5678", "HP.[PHONE_1]"), ("Phone#138 0013 8000", "Phone#[PHONE_1]"),
        ("Tel..138 0013 8000", "Tel..[PHONE_1]"), ("我的电话是……13800138000", "我的电话是……[PHONE_1]"),
        ("センター/03-1234-5678", "センター/[PHONE_1]"), ("オーナー-090-1234-5678", "オーナー-[PHONE_1]"),
        ("张三（销售）/138 0013 8000", "张三（销售）/[PHONE_1]"), ("【张三】-138 0013 8000", "【张三】-[PHONE_1]"),
        ("“张三”/138 0013 8000", "“张三”/[PHONE_1]"),
    ]
    static let behindAZero = [
        ("二〇-13800138000", "二〇-[PHONE_1]"), ("三〇〇/138 0013 8000", "三〇〇/[PHONE_1]"), ("张三〇#13800138000", "张三〇#[PHONE_1]"),
        ("〇.13800138000", "〇.[PHONE_1]"),
    ]
    static let behindARadical = [
        ("李⻰/13800138000", "李⻰/[PHONE_1]"), ("张⻜-13800138000", "张⻜-[PHONE_1]"), ("小⻢#138 0013 8000", "小⻢#[PHONE_1]"),
        ("⻩.13800138000", "⻩.[PHONE_1]"),
    ]
    static let names = [
        "张三", "電話", "王芳女士", "テル", "サポートセンター", "でんわ", "田中さん", "佐々", "전화", "김민준", "José", "Иван", "สมชาย",
        "张三〇", "〇",
    ]
    static let namesThatEndInACombiningMark = ["มานี", "प्रिया", "Jose\u{301}", "か\u{3099}"]
    static let closings = [
        "张三（销售）", "王芳(财务部)", "【张三】", "[Ann]", "“张三”", "‘张三’", "「田中」", "『田中』", "《张三》", "〔张三〕", "«Иван»", "{Ann}",
    ]
    static let words = ["tel", "phone", "mobile", "mob", "cell", "fax", "hp"].flatMap { [$0, $0.uppercased(), $0.capitalized] }
    static let staying = [
        "v1.139 4356 6461", "No.139 4356 6461", "SF-138 0013 8000", "a/138 0013 8000", "https://x.com/13800138000", "#139 4356 6461",
        "2-139 4356 6461", "100/138 0013 8000", "v1/138 0013 8000", "2024/12/13800138000", "/138 0013 8000", ".138 0013 8000",
        "-138 0013 8000", "_138 0013 8000", "a138 0013 8000", "SF13800138000",
    ]
    static let otherStarts = ["", "a", "SF", "No", "v1", "2", "https://x.com", "order "]

    static func expectHidden(behind start: String) throws {
        var writer = Writer(seed: 20_261_223)
        for phone in localPhones {
            for _ in 0..<4 {
                let first = writer.base.filled(phone), second = writer.base.filled(writer.pick(Writer.phones))
                for before in ["", "Ann: ", "好的\n"] { try Pairs.expectSent(before + start + first, before + start + "[PHONE_1]") }
                try Marks.expectNoDigit(start + first + " " + second)
            }
        }
    }

    @Test(arguments: named + behindAZero)
    func theNumberIsHiddenToItsFirstDigit(_ text: String, _ wanted: String) throws {
        for (before, after) in [("", ""), ("Ann: ", " ok"), ("好的\n", "\nBob: ok")] { try Pairs.expectSent(before + text + after, before + wanted + after) }
    }

    @Test(arguments: behindARadical)
    func aNumberBehindANameCopiedFromAPDFIsHidden(_ text: String, _ wanted: String) throws { try Pairs.expectSent(text, wanted) }

    @Test(arguments: names + namesThatEndInACombiningMark, marks)
    func aNumberBehindANameAndAMarkIsHidden(_ name: String, _ mark: String) throws { try Self.expectHidden(behind: name + mark) }

    @Test(arguments: closings, marks)
    func aNumberBehindAClosingBracketOrQuoteAndAMarkIsHidden(_ closing: String, _ mark: String) throws { try Self.expectHidden(behind: closing + mark) }

    @Test(arguments: words, marks)
    func aNumberBehindAWordForAPhoneAndAMarkIsHidden(_ word: String, _ mark: String) throws { try Self.expectHidden(behind: word + mark) }

    @Test(arguments: marks)
    func aNumberBehindADotAndAMarkIsHidden(_ mark: String) throws { try Self.expectHidden(behind: "Tel." + mark) }

    @Test(arguments: staying)
    func aNumberThatIsPartOfSomethingElseStays(_ text: String) throws {
        for (before, after) in [("", ""), ("Ann: ", " ok"), ("好的\n", "\nBob: ok")] { try Pairs.expectSent(before + text + after, before + text + after) }
    }

    @Test(arguments: otherStarts, marks)
    func behindAMarkWithNoNameBeforeItANumberStays(_ start: String, _ mark: String) throws {
        var writer = Writer(seed: 20_261_223)
        for phone in Self.localPhones {
            for _ in 0..<4 {
                let text = start + mark + writer.base.filled(phone)
                try Pairs.expectSent(text, text)
            }
        }
    }
}
