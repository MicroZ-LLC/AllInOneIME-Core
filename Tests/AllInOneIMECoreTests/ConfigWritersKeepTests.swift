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

extension ConfigWritersKeepTests {
    // MARK: - Lists of commands and sources

    static let commands = #"""
    { "customCommands" : [
        { "name" : "alpha", "type" : "prompt", "prompt" : "do alpha", "later" : { "n" : 9007199254740993 } },
        { "name" : "beta", "type" : "prompt", "prompt" : "do beta", "later" : "b" },
        { "name" : "gamma", "type" : "prompt", "prompt" : "do gamma", "later" : "g" }
    ] }
    """#

    func commandsField(_ url: URL, _ field: String) throws -> [String] {
        let list = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])["customCommands"] as? [[String: Any]]
        return (list ?? []).map { $0[field].map { "\($0)" } ?? "-" }
    }

    /// A command renamed in Settings keeps the fields this version doesn't know (the item it was, where it was); the others
    /// keep theirs.
    @Test func aCommandRenamedKeepsWhatThisVersionDoesNotKnow() throws {
        let url = try file(Self.commands)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        let shown = try #require(store.config.customCommands.first { $0.name == "beta" })
        var renamed = shown
        renamed.name = "delta"
        #expect(store.saveCommand(renamed, editing: "beta", shown: shown))
        #expect(try commandsField(url, "name") == ["alpha", "delta", "gamma"])
        #expect(try commandsField(url, "later").dropFirst() == ["b", "g"] && text(url).contains("\"n\" : 9007199254740993"))
    }

    /// A command deleted goes, and so does its place: the others follow in order, each with what this version doesn't know.
    @Test func aCommandDeletedGoesTheOthersKeepTheirFields() throws {
        let url = try file(Self.commands)
        defer { try? FileManager.default.removeItem(at: url) }
        SettingsStore(configURL: url).deleteCommand(named: "beta")
        #expect(try commandsField(url, "name") == ["alpha", "gamma"])
        #expect(try commandsField(url, "later").last == "g" && text(url).contains("9007199254740993"))
    }

    /// An extension source enabled is added; those there keep the fields this version doesn't know.
    @Test func aSourceEnabledLeavesTheOthersFieldsAlone() throws {
        let root = TestScratch.temporary("config-writers-keep-root-\(UUID().uuidString)", isDirectory: true)
        let url = try file(#"{ "extensionSources" : [ { "url" : "https://example.com/a.git", "later" : 9007199254740993 } ] }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        try ExtensionSources.enableInConfigFile(ExtensionSource(url: "https://example.com/b.git"), at: url, quarantining: [:], root: root)
        let list = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])["extensionSources"] as? [[String: Any]]
        #expect(list?.map { $0["url"] as? String } == ["https://example.com/a.git", "https://example.com/b.git"])
        #expect(try text(url).contains("\"later\" : 9007199254740993"))
    }
}
