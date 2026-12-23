import Foundation
import Testing
@testable import AllInOneIMECore

enum Tool079 {
    static let names = ["json", "base64", "uuid", "timestamp", "zone"]

    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    static func folder(_ name: String) -> URL { root.appendingPathComponent("Plugins/\(name)") }

    static func source(_ name: String) throws -> String {
        try String(contentsOf: folder(name).appendingPathComponent("main.js"), encoding: .utf8)
    }

    static func manifestData(_ name: String) throws -> Data {
        try Data(contentsOf: folder(name).appendingPathComponent("plugin.json"))
    }

    static func evaluate(_ source: String, _ input: String, language: Language? = .english, random: [UInt8]? = nil) throws -> String {
        try PluginScript.evaluate(source: source, input: input, fetcher: StubFetcher(), language: language, random: random)
    }

    static func run(_ name: String, _ input: String, language: Language? = .english, random: [UInt8]? = nil) throws -> String {
        try evaluate(try source(name), input, language: language, random: random)
    }

    struct Seeded: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func bytes(_ seed: UInt64, count: Int = 512) -> [UInt8] {
        var generator = Seeded(state: seed)
        return (0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }

    static func systemBytes(count: Int = 512) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }

    static func hasHan(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    @discardableResult
    static func expectError(_ name: String, _ input: String, language: Language = .english, random: [UInt8]? = nil,
                            sourceLocation: SourceLocation = #_sourceLocation) -> String {
        do {
            let output = try run(name, input, language: language, random: random)
            Issue.record("@\(name) \(input.debugDescription) should fail, gave \(output.debugDescription)", sourceLocation: sourceLocation)
        } catch let PluginScriptError.failed(message) {
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(!text.isEmpty && text.count <= 160 && !text.contains("\n"), "\(message.debugDescription)",
                    sourceLocation: sourceLocation)
            #expect(!["TypeError", "ReferenceError", "SyntaxError", "RangeError", "InternalError"].contains { text.contains($0) },
                    "\(text)", sourceLocation: sourceLocation)
            let own = input.split(separator: " ").reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
            #expect(hasHan(own) == (language == .chinese), "@\(name) \(input.debugDescription) in \(language): \(text)",
                    sourceLocation: sourceLocation)
            return text
        } catch {
            Issue.record("@\(name) \(input.debugDescription): \(error)", sourceLocation: sourceLocation)
        }
        return ""
    }

    static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
    }
}
