import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

/// What a writer of config.json keeps of what it doesn't own, beyond the round-trip table
/// (`Quality079SettingsWriters*AcceptanceTests`): the implementer's own cases of each rule it follows.
struct ConfigWritersKeepTests {
    func file(_ text: String) throws -> URL {
        let url = TestScratch.temporary("config-writers-keep-\(UUID().uuidString).json")
        try Data(text.utf8).write(to: url)
        return url
    }

    func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

    // MARK: - Numbers

    /// An object a writer changes one field of is written back with every other number as the file has it: an integer
    /// beyond 2^53 (either sign, up to UInt64's largest and a larger one) with its digits, a fraction and an exponent with
    /// their value.
    @Test func anIntegerBeyondTheDoublesIsWrittenBackWithItsDigits() throws {
        let numbers = #"{ "big" : 9007199254740993, "negative" : -9007199254740993, "largest" : 18446744073709551615, "#
            + #""larger" : 123456789012345678901234567890, "#
            + #""fraction" : 0.1, "exponent" : 1e300, "whole" : 2.0, "list" : [ 9007199254740995, { "deep" : 9007199254740997 } ] }"#
        let url = try file(#"{ "redaction" : { "enabled" : true, "future" : \#(numbers) } }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        try Config.change(at: url) { $0.redaction.phones = true }
        let written = try text(url)
        for digits in ["9007199254740993", "-9007199254740993", "18446744073709551615", "123456789012345678901234567890",
                       "9007199254740995", "9007199254740997"] {
            #expect(written.contains(" \(digits)"), "\(digits) not written back as it was:\n\(written)")
        }
        let future = try #require(Quality079SettingsWritersRig.value(at: ["redaction", "future"], in: JSONSerialization.jsonObject(
            with: Data(contentsOf: url))) as? [String: Any])
        #expect((future["fraction"] as? NSNumber)?.doubleValue == 0.1)
        #expect((future["exponent"] as? NSNumber)?.doubleValue == 1e300)
        #expect((future["whole"] as? NSNumber)?.doubleValue == 2)
        #expect(try Config.load(from: url).redaction.phones)
    }

    /// A writer that changes the file's JSON itself (`AIConfig.patchingFile`) keeps the digits of what it didn't change in
    /// a list it rewrites, an item it changed too.
    @Test func aListChangedInPlaceKeepsTheDigitsOfWhatItDidNotChange() throws {
        let url = try file(#"{ "customCommands" : [ { "name" : "a", "n" : 9007199254740993 }, { "name" : "b", "n" : 9007199254740995 } ] }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        try AIConfig.patchingFile(at: url) { file in
            guard case var .array(items)? = file["customCommands"], case var .object(first) = items[0] else { return }
            first["name"] = .string("a2")
            items[0] = .object(first)
            items.append(.object(["name": .string("c")]))
            file["customCommands"] = .array(items)
        }
        let written = try text(url)
        #expect(written.contains("9007199254740993") && written.contains("9007199254740995"), "\(written)")
        #expect(written.contains("\"a2\"") && written.contains("\"c\""))
    }
}
