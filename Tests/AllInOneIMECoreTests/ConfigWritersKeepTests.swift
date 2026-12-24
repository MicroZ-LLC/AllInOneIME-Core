import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ConfigWritersKeepTests {
    func file(_ text: String) throws -> URL {
        let url = TestScratch.temporary("config-writers-keep-\(UUID().uuidString).json")
        try Data(text.utf8).write(to: url)
        return url
    }

    func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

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

    @Test func aCommandDeletedGoesTheOthersKeepTheirFields() throws {
        let url = try file(Self.commands)
        defer { try? FileManager.default.removeItem(at: url) }
        SettingsStore(configURL: url).deleteCommand(named: "beta")
        #expect(try commandsField(url, "name") == ["alpha", "gamma"])
        #expect(try commandsField(url, "later").last == "g" && text(url).contains("9007199254740993"))
    }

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
