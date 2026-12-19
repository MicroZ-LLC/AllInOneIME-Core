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

extension ConfigWritersKeepTests {
    // MARK: - An app's profile emptied, or Removed

    static let apps = #"""
    { "appProfiles" : {
        "com.example.alpha" : { "noAI" : true, "//" : "why", "later" : 9007199254740993 },
        "com.example.beta" : { "typeOut" : true },
        "not a bundle id" : { "noAI" : true }
    } }
    """#

    func profile(_ url: URL, _ app: String) throws -> [String: Any]? {
        try Quality079SettingsWritersRig.value(at: ["appProfiles", app], in: JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any]
    }

    /// The Assistant's "AI back on" leaves the app's profile setting nothing: in the file it loses `noAI` only, what a
    /// later version wrote in it stays; its Undo puts `noAI` back.
    @Test func aProfileTheAssistantEmptiesKeepsWhatThisVersionDoesNotKnowAndUndoes() throws {
        let url = try file(Self.apps)
        defer { try? FileManager.default.removeItem(at: url) }
        let applied = try AIConfig.applying([.app("com.example.alpha", .noAI(false))], at: url, now: Date(timeIntervalSince1970: 0))
        let alpha = try #require(try profile(url, "com.example.alpha"))
        #expect(try alpha["noAI"] == nil && alpha["//"] as? String == "why" && text(url).contains("9007199254740993"))
        #expect(try Config.load(from: url).profile(for: "com.example.alpha")?.noAI == nil)
        #expect(try AIConfig.undoing(applied, at: url, now: Date(timeIntervalSince1970: 1))?.undone == 1)
        let undone = try #require(try profile(url, "com.example.alpha"))
        #expect(undone["noAI"] as? Bool == true && undone["//"] as? String == "why")
    }

    /// The same in Settings (an app's last setting turned off), and the last profile: the app entries the file has that
    /// this version leaves out on read stay.
    @Test func theLastProfileEmptiedInSettingsKeepsTheEntriesThisVersionLeftOut() throws {
        let url = try file(Self.apps)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = SettingsStore(configURL: url)
        store.changeProfile("com.example.beta") { $0.typeOut = nil }
        #expect(try profile(url, "com.example.beta") == nil, "beta had nothing this version doesn't know: it goes")
        store.changeProfile("com.example.alpha") { $0.noAI = nil }
        #expect(try profile(url, "com.example.alpha")?["//"] as? String == "why")
        #expect(try profile(url, "not a bundle id")?["noAI"] as? Bool == true)
    }

    /// Settings' Remove of an app takes its whole entry, what this version doesn't know of it too; the others stay.
    @Test func removeTakesTheWholeEntry() throws {
        let url = try file(Self.apps)
        defer { try? FileManager.default.removeItem(at: url) }
        SettingsStore(configURL: url).removeProfile("COM.example.Alpha")
        #expect(try profile(url, "com.example.alpha") == nil)
        #expect(try profile(url, "com.example.beta")?["typeOut"] as? Bool == true)
        #expect(try profile(url, "not a bundle id") != nil)
    }
}

extension ConfigWritersKeepTests {
    // MARK: - A stale copy

    /// A Settings window opened earlier changes a field of an app whose profile the Assistant removed meanwhile (nothing
    /// else in it): only the field it changed is written, never its copy's other fields: the app's No AI isn't put back.
    @Test func aStaleCopyWritesOnlyWhatItChangedOfAnEntryRemovedMeanwhile() throws {
        let url = try file(#"{ "appProfiles" : { "com.example.alpha" : { "noAI" : true }, "com.example.beta" : { "typeOut" : true } } }"#)
        defer { try? FileManager.default.removeItem(at: url) }
        let window = SettingsStore(configURL: url)
        _ = try AIConfig.applying([.app("com.example.alpha", .noAI(false))], at: url)
        #expect(try profile(url, "com.example.alpha") == nil)
        window.changeProfile("com.example.alpha") { $0.typeOut = false }
        let alpha = try #require(try profile(url, "com.example.alpha"))
        #expect(alpha["typeOut"] as? Bool == false && alpha["noAI"] == nil, "\(alpha)")
        #expect(try profile(url, "com.example.beta")?["typeOut"] as? Bool == true)
    }
}
