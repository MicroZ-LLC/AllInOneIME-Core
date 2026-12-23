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
