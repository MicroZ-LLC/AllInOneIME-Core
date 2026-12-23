import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct NumbersOnOneLineAcceptanceTests {
    typealias Pairs = NumbersUnderEachOtherAcceptanceTests

    struct Pair: Sendable, CustomTestStringConvertible {
        var label = ""
        let first: String
        let second: String

        var testDescription: String { "\(label)\(first) \(second)" }
    }

    static let pairs = [
        Pair(first: "139 7077 3568", second: "0571 8888 7143"), Pair(first: "+65 6245 6278", second: "0571 8888 4318"),
        Pair(first: "139 2375 4646", second: "4298-1484-5822-5497"), Pair(first: "4245 8079 0365 7414", second: "139 0680 8915"),
        Pair(label: "电话：", first: "139 4356 6461", second: "0571 8888 7454"), Pair(label: "Tel:", first: "139 4356 6461", second: "0571 8888 7454"),
    ]

    @Test(arguments: pairs, [" ", "  ", "\n", "\r\n"])
    func noDigitOfTwoNumbersSideBySideGoesOut(_ pair: Pair, _ separator: String) throws {
        try Pairs.expectEveryDigitHidden([(pair.label, pair.first), ("", pair.second)], by: separator)
    }

    enum Kind: Sendable { case number, stays, label }

    struct Item: Sendable {
        var label = ""
        let text: String
        let kind: Kind
    }

    struct Writer {
        typealias Base = NumbersUnderEachOtherSweepAcceptanceTests.Writer
        static let phones = [
            "139 #### ####", "138-####-####", "137########", "0571 8888 ####", "010-6###-####", "+86 138 #### ####", "+1 415 555 ####",
            "415-555-####", "+65 6### ####", "+44 20 7946 ####", "+81 90-####-####", "090-####-####", "+33 1 ## ## ## ##",
            "+49 30 90####", "+852 2### ####", "+7 912 ###-##-##",
        ]
        static let labels = ["Tel: ", "Tel:", "电话：", "Ann: ", "- ", "手机 "]
        var base: Base

        init(seed: UInt64) { base = Base(random: SplitMix64(seed: seed)) }

        mutating func pick<T>(_ items: [T]) -> T { items[Int.random(in: 0..<items.count, using: &base.random)] }

        mutating func other() -> String {
            let (day, minute) = (Int.random(in: 1...28, using: &base.random), Int.random(in: 10...59, using: &base.random))
            let two = String(format: "%02d", day)
            return pick(["2026-12-\(two)", "12/\(day)", "12月\(day)日", "\(day % 24):\(minute)", "14:\(minute)", "$\(day).\(minute)", "¥\(minute)", "\(minute)元"])
        }

        mutating func item() -> Item {
            let label = pick([0, 0, 0, 1]) == 1 ? pick(Self.labels) : ""
            switch pick([0, 0, 0, 1, 2, 2, 3]) {
            case 0: return Item(label: label, text: base.filled(pick(Self.phones)), kind: .number)
            case 1: return Item(label: label, text: base.card(), kind: .number)
            case 2: return Item(text: other(), kind: .stays)
            default: return Item(text: pick(["ok", "Bob", "好的", "see you", "地址"]), kind: .label)
            }
        }

        mutating func items() -> [Item] { (0..<pick([3, 4, 5, 6])).map { _ in item() } }
    }

    struct Result {
        var leaked: [String] = []
        var overHidden: [String] = []
        var notRestored: [String] = []
    }

    static func sweep(_ seed: UInt64, by separator: String) throws -> Result {
        var writer = Writer(seed: seed), result = Result()
        for _ in 0..<1000 {
            let items = writer.items(), text = items.map { $0.label + $0.text }.joined(separator: separator)
            let sent = try Pairs.Sent(text), said = "\(text.debugDescription) went out as \(sent.text.debugDescription)"
            if sent.redaction.restore(sent.text) != text { result.notRestored.append(said) }
            var offset = 0, leaks = false, hides = false
            for item in items {
                let start = offset + item.label.utf16.count, shown = sent.shownDigits(of: item.text, at: start)
                offset = start + (item.text + separator).utf16.count
                if item.kind == .number, !shown.isEmpty { leaks = true }
                if item.kind == .stays, shown.count < item.text.filter(\.isNumber).count { hides = true }
            }
            if leaks { result.leaked.append(said) }
            if hides { result.overHidden.append(said) }
        }
        return result
    }

    static func list(_ found: [String]) -> String { "\(found.count) of 1000:\n\(found.prefix(12).joined(separator: "\n"))" }

    static let mostListsHidingAnotherNumber = [" ": 20, "  ": 0, "\n": 10]

    @Test(arguments: [UInt64(20_261_223), 7, 415, 86], [" ", "  ", "\n"])
    func inListsOfThreeToSixItemsNoDigitOfANumberGoesOut(_ seed: UInt64, _ separator: String) throws {
        let result = try Self.sweep(seed, by: separator), most = try #require(Self.mostListsHidingAnotherNumber[separator])
        #expect(result.leaked.isEmpty, "\(Self.list(result.leaked))")
        #expect(result.notRestored.isEmpty, "\(Self.list(result.notRestored))")
        print("NumbersOnOneLine, seed \(seed), by \(separator.debugDescription): "
            + "\(result.overHidden.count) of 1000 lists hide another number with a phone or card number")
        #expect(result.overHidden.count <= most, "\(Self.list(result.overHidden))")
    }

    @Test func eachNumberOfTheListsIsHiddenAlone() throws {
        var writer = Writer(seed: 3)
        for pattern in Writer.phones {
            for _ in 0..<20 { try Pairs.expectSent(writer.base.filled(pattern), "[PHONE_1]") }
        }
        for _ in 0..<200 { try Pairs.expectSent(writer.base.card(), "[CARD_1]") }
    }
}
