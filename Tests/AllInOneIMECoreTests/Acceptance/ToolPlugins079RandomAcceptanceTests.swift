import Foundation
import Testing
@testable import AllInOneIMECore

enum ByteSource: String, CaseIterable, CustomTestStringConvertible {
    case injected, system

    var testDescription: String { rawValue }

    func bytes(_ run: Int, count: Int = 256) -> [UInt8] {
        self == .injected ? Tool079.bytes(UInt64(run) + 1000, count: count) : Tool079.systemBytes(count: count)
    }
}

@Suite("ToolPlugins079: @uuid", .enabled(if: Available.javaScript))
struct ToolPlugins079UUIDAcceptanceTests {
    static let v4 = "[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"
    static let v7 = "[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}"

    static func lines(_ input: String, language: Language = .english, random: [UInt8] = Tool079.bytes(1)) throws -> [String] {
        try Tool079.run("uuid", input, language: language, random: random).components(separatedBy: "\n")
    }

    @Test func oneByDefault() throws {
        let lines = try Self.lines("")
        #expect(lines.count == 1 && Tool079.matches(lines[0], Self.v4), "\(lines)")
    }

    @Test(arguments: ["upper", "大写"])
    func upperCase(_ input: String) throws {
        let lines = try Self.lines(input, language: .chinese)
        #expect(lines.count == 1 && Tool079.matches(lines[0], Self.v4.uppercased()),
                "\(lines)")
        #expect(lines[0].lowercased() == (try Self.lines(""))[0])
    }

    @Test(arguments: 1...16)
    func severalFrom256Bytes(_ count: Int) throws {
        let lines = try Self.lines("\(count)")
        #expect(lines.count == count && lines.allSatisfy { Tool079.matches($0, Self.v4) }, "\(lines)")
        #expect(Set(lines).count == count)
    }

    @Test(arguments: 17...20)
    func seventeenToTwentyNeedMoreThan256Bytes(_ count: Int) throws {
        let lines = try Self.lines("\(count)", random: Tool079.bytes(2, count: 512))
        #expect(lines.count == count && lines.allSatisfy { Tool079.matches($0, Self.v4) }, "\(lines)")
        #expect(Set(lines).count == count)
    }

    @Test func version7() throws {
        for language in [Language.english, .chinese] {
            let before = UInt64(Date().timeIntervalSince1970 * 1000)
            let lines = try Self.lines("v7", language: language)
            let after = UInt64(Date().timeIntervalSince1970 * 1000)
            #expect(lines.count == 1 && Tool079.matches(lines[0], Self.v7), "\(lines)")
            let time = try #require(UInt64(lines[0].replacingOccurrences(of: "-", with: "").prefix(12), radix: 16))
            #expect(time + 1 >= before && time <= after + 1, "\(time) not in \(before)...\(after)")
        }
    }

    @Test func theBytesDecide() throws {
        #expect(try Self.lines("8", random: Tool079.bytes(5)) == Self.lines("8", random: Tool079.bytes(5)))
        #expect(try Self.lines("", random: Tool079.bytes(5)) != Self.lines("", random: Tool079.bytes(6)))
    }

    @Test(arguments: ByteSource.allCases)
    func twoThousand(_ source: ByteSource) throws {
        let script = try Tool079.source("uuid")
        var all: [String] = []
        for run in 0..<125 {
            all += try Tool079.evaluate(script, "16", random: source.bytes(run)).components(separatedBy: "\n")
        }
        #expect(all.count == 2000 && Set(all).count == 2000)
        #expect(all.allSatisfy { Tool079.matches($0, Self.v4) })
        for position in 0..<36 where ![8, 13, 14, 18, 23].contains(position) {
            let seen = Set(all.map { Array($0)[position] })
            #expect(seen.count == (position == 19 ? 4 : 16), "position \(position): \(seen.sorted())")
        }
    }

    static let missing: [(String, [UInt8]?)] = [
        ("", nil), ("", []), ("", Tool079.bytes(1, count: 15)), ("upper", nil), ("v7", nil), ("v7", []),
        ("v7", Tool079.bytes(1, count: 5)), ("7", Tool079.bytes(1, count: 100)), ("16", Tool079.bytes(1, count: 200)),
    ]

    @Test(arguments: missing)
    func missingBytesThrow(_ input: String, _ random: [UInt8]?) {
        Tool079.expectError("uuid", input, random: random)
        Tool079.expectError("uuid", input, language: .chinese, random: random)
    }

    @Test(arguments: ["0", "21", "-1", "1.5", "1000", "v9", "abc"])
    func refuses(_ input: String) {
        Tool079.expectError("uuid", input, random: Tool079.bytes(1))
        Tool079.expectError("uuid", input, language: .chinese, random: Tool079.bytes(1))
    }
}

@Suite("ToolPlugins079: @password", .enabled(if: Available.javaScript))
struct ToolPlugins079PasswordAcceptanceTests {
    enum Kind: CaseIterable {
        case upper, lower, digit, symbol

        init?(_ c: Character) {
            guard let value = c.asciiValue, (33...126).contains(value) else { return nil }
            self = c.isUppercase ? .upper : c.isLowercase ? .lower : c.isNumber ? .digit : .symbol
        }
    }

    static func password(_ input: String, seed: UInt64 = 1) throws -> String {
        try Tool079.run("password", input, random: Tool079.bytes(seed))
    }

    static func isStrong(_ text: String, length: Int) -> Bool {
        text.count == length && text.allSatisfy { Kind($0) != nil } && Set(text.compactMap { Kind($0) }).count == 4
    }

    static func isSimple(_ text: String, length: Int) -> Bool {
        text.count == length && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) && !"0O1lI".contains($0) }
    }

    @Test func twentyByDefault() throws {
        let text = try Self.password("")
        #expect(Self.isStrong(text, length: 20), "\(text)")
    }

    @Test(arguments: [8, 9, 12, 20, 32, 63, 64])
    func lengthChosen(_ length: Int) throws {
        for seed in 1...50 {
            let text = try Self.password("\(length)", seed: UInt64(seed))
            #expect(Self.isStrong(text, length: length), "\(text)")
        }
    }

    @Test(arguments: ["simple", "简单"])
    func simple(_ input: String) throws {
        for seed in 1...50 {
            let text = try Self.password(input, seed: UInt64(seed))
            #expect(Self.isSimple(text, length: 20), "\(text)")
        }
    }

    @Test func theBytesDecide() throws {
        #expect(try Self.password("", seed: 4) == Self.password("", seed: 4))
        #expect(try Self.password("", seed: 4) != Self.password("", seed: 5))
    }

    @Test(arguments: ByteSource.allCases, ["", "simple"])
    func twoThousand(_ source: ByteSource, _ input: String) throws {
        let script = try Tool079.source("password")
        let all = try (0..<2000).map { try Tool079.evaluate(script, input, random: source.bytes($0)) }
        #expect(Set(all).count == 2000)
        let bad = all.filter { input.isEmpty ? !Self.isStrong($0, length: 20) : !Self.isSimple($0, length: 20) }
        #expect(bad.isEmpty, "\(bad.prefix(3))")
        let used = Set(all.joined())
        if input.isEmpty {
            #expect(used.filter(\.isUppercase).count >= 24 && used.filter(\.isLowercase).count >= 24)
            #expect(used.filter(\.isNumber).count >= 8 && used.filter { Kind($0) == .symbol }.count >= 4, "\(String(used.sorted()))")
        } else {
            #expect(used.count == 57, "\(String(used.sorted()))")
        }
        for start in [0, 19] {
            #expect(Set(all.map { Kind(Array($0)[start]) }).count == (input.isEmpty ? 4 : 3), "character \(start)")
        }
    }

    @Test(arguments: ["64", "simple"])
    func noModuloBias(_ input: String) throws {
        let script = try Tool079.source("password")
        var counts: [Character: Int] = [:]
        for run in 0..<(input == "64" ? 2000 : 6000) {
            for c in try Tool079.evaluate(script, input, random: Tool079.bytes(UInt64(run) + 50_000)) { counts[c, default: 0] += 1 }
        }
        for kind in Kind.allCases {
            let group = counts.filter { Kind($0.key) == kind }.map { Double($0.value) }
            guard group.count > 1 else { continue }
            let mean = group.reduce(0, +) / Double(group.count)
            let chi = group.reduce(0) { $0 + ($1 - mean) * ($1 - mean) / mean }
            let freedom = Double(group.count - 1)
            #expect(chi < freedom + 6 * (2 * freedom).squareRoot(), "\(kind): chi-square \(chi) for \(group.count) characters")
        }
    }

    @Test(arguments: ["", "8", "64", "simple", "简单"])
    func missingBytesThrow(_ input: String) {
        for random in [nil, [], Tool079.bytes(1, count: 1), Tool079.bytes(1, count: 4)] as [[UInt8]?] {
            Tool079.expectError("password", input, random: random)
            Tool079.expectError("password", input, language: .chinese, random: random)
        }
    }

    @Test(arguments: ["words", "单词", "7", "65", "0", "-20", "1000", "abc"])
    func refuses(_ input: String) {
        Tool079.expectError("password", input, random: Tool079.bytes(1))
        Tool079.expectError("password", input, language: .chinese, random: Tool079.bytes(1))
    }
}
