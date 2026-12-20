import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicCharacterNoneConfigAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let chordJSON = #""magicChord": {"keyCode": 49, "usage": 44, "modifiers": 4, "name": "⌥Space"}"#

    static func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    static func object(_ config: Config) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    static func withChord(trigger: String = "~") -> Config {
        var config = Config.default
        config.commandTrigger = trigger
        config.magicChord = optionSpace
        return config
    }

    @Test func theCharacterIsOnByDefault() {
        #expect(Config.default.commandTriggerOn)
    }

    @Test func noneIsPossibleOnlyWhileAChordIsSet() {
        var config = Config.default
        config.commandTriggerOn = false
        #expect(config.commandTriggerOn, "no chord: setting false has no effect")
        config.magicChord = Self.optionSpace
        config.commandTriggerOn = false
        #expect(!config.commandTriggerOn)
        config.commandTriggerOn = true
        #expect(config.commandTriggerOn)
    }

    @Test func removingTheChordTurnsTheCharacterBackOnAndItStaysOn() {
        var config = Self.withChord()
        config.commandTriggerOn = false
        config.magicChord = nil
        #expect(config.commandTriggerOn && config.commandTrigger == "~", "the kept character comes back")
        config.magicChord = Self.optionSpace
        #expect(config.commandTriggerOn, "a chord set again leaves the character on")
    }

    @Test func settingAnotherChordKeepsTheCharacterNone() {
        var config = Self.withChord()
        config.commandTriggerOn = false
        config.magicChord = KeyShortcut(keyCode: 0x32, modifiers: .control, name: "⌃`")
        #expect(!config.commandTriggerOn)
    }

    @Test func choosingACharacterSetsItAndTurnsItOn() {
        var config = Self.withChord()
        config.commandTriggerOn = false
        config.chooseCommandTrigger("#")
        #expect(config.commandTrigger == "#" && config.commandTriggerOn)
        config.commandTriggerOn = false
        config.chooseCommandTrigger("#")
        #expect(config.commandTrigger == "#" && config.commandTriggerOn, "the same character turns it on again")
    }

    @Test func choosingAnInvalidSymbolFallsBackAsThePropertyDoes() {
        var chosen = Self.withChord()
        chosen.commandTriggerOn = false
        chosen.chooseCommandTrigger("ab")
        var assigned = Self.withChord()
        assigned.commandTrigger = "ab"
        #expect(chosen.commandTrigger == assigned.commandTrigger && chosen.commandTrigger == "@")
        #expect(chosen.commandTriggerOn)
    }

    @Test func noneIsWrittenOnlyWhenFalse() throws {
        var config = Self.withChord()
        #expect(try Self.object(config)["commandTriggerOn"] == nil)
        config.commandTriggerOn = false
        let written = try Self.object(config)
        #expect(written["commandTriggerOn"] as? Bool == false, "\(written.keys.sorted())")
        #expect(written["commandTrigger"] as? String == "~")
        #expect(written["magicChord"] != nil)
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(!back.commandTriggerOn && back.magicChord == Self.optionSpace && back.commandTrigger == "~")
        config.commandTriggerOn = true
        #expect(try Self.object(config)["commandTriggerOn"] == nil)
    }

    @Test func anOldConfigWithoutTheKeyHasTheCharacterOn() throws {
        #expect(try Self.decode(#"{"commandTrigger": "~"}"#).commandTriggerOn)
        #expect(try Self.decode("{\(Self.chordJSON)}").commandTriggerOn)
        #expect(try Self.decode("{}").commandTriggerOn)
    }

    @Test func theKeyIsReadOnlyWithAValidChord() throws {
        let none = try Self.decode(#"{"commandTrigger": "~", \#(Self.chordJSON), "commandTriggerOn": false}"#)
        #expect(!none.commandTriggerOn && none.magicChord == Self.optionSpace && none.commandTrigger == "~")
        #expect(try Self.decode(#"{"commandTriggerOn": false}"#).commandTriggerOn, "no chord: on")
        #expect(try Self.decode(#"{"commandTriggerOn": false, "magicChord": null}"#).commandTriggerOn)
        let refused = try Self.decode(
            #"{"commandTriggerOn": false, "magicChord": {"keyCode": 38, "usage": 13, "modifiers": 8, "name": "⌘J"}}"#)
        #expect(refused.magicChord == nil && refused.commandTriggerOn, "the chord is dropped, so the character is on")
        let invalid = try Self.decode(
            #"{"commandTriggerOn": false, "magicChord": {"keyCode": 49, "usage": 44, "modifiers": 0, "name": "Space"}}"#)
        #expect(invalid.magicChord == nil && invalid.commandTriggerOn)
    }

    @Test func aValueThatIsNotABooleanLeavesTheCharacterOn() throws {
        for value in [#""no""#, "0", "1", "null", "[]", #"{"a": 1}"#] {
            let config = try Self.decode(#"{\#(Self.chordJSON), "commandTriggerOn": \#(value)}"#)
            #expect(config.commandTriggerOn && config.magicChord == Self.optionSpace, "\(value)")
        }
    }

    @Test func theKeyIsKnownAndNotSynced() {
        #expect(Config.allKeys.contains("commandTriggerOn"))
        #expect(Config.allKeys.contains("commandTrigger") && Config.allKeys.contains("magicChord"))
        #expect(!ICloudSync.settingsKeys.contains("commandTriggerOn"))
        #expect(!ICloudSync.settingsKeys.contains("magicChord"))
    }

    @Test func aFileRoundTripKeepsNone() throws {
        let folder = TestScratch.temporary("character-none-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(##"{"commandTrigger": "#", \##(Self.chordJSON), "commandTriggerOn": false}"##.utf8).write(to: url)
        let loaded = try Config.load(from: url)
        #expect(!loaded.commandTriggerOn && loaded.commandTrigger == "#" && loaded.magicChord == Self.optionSpace)
    }
}

struct MagicCharacterNoneAIConfigAcceptanceTests {
    typealias Config = AllInOneIMECore.Config

    static func environment(_ typed: String) -> AIConfig.Environment { AIConfig.Environment(chinese: false, typedText: typed) }

    static func none(trigger: String = "~") -> Config {
        var config = MagicCharacterNoneConfigAcceptanceTests.withChord(trigger: trigger)
        config.commandTriggerOn = false
        return config
    }

    static func rows(_ symbol: String, config: Config) throws -> [AIConfig.Row] {
        let json = #"{"changes": [{"key": "commandTrigger", "value": "\#(symbol)"}]}"#
        return AIConfig.check(try AIConfig.parse(json), config: config, environment: environment("use \(symbol) as the magic key")).rows
    }

    @Test func theSameSymbolWhileNoneIsAChangeRow() throws {
        let config = Self.none()
        let rows = try Self.rows("~", config: config)
        #expect(rows.count == 1 && rows[0].status == .change && rows[0].edit == .commandTrigger("~"), "\(rows.map { $0.text(language: "en") })")
    }

    @Test func theSameSymbolWhileOnIsAlreadySet() throws {
        var config = Self.none()
        config.commandTriggerOn = true
        let json = #"{"changes": [{"key": "commandTrigger", "value": "~"}]}"#
        let result = AIConfig.preview(try AIConfig.parse(json), config: config, environment: Self.environment("use ~ as the magic key"))
        #expect(result == .failure(.alreadySet), "\(result)")
    }

    @Test func theSameSymbolWhileNoneIsAPreviewWithAnEdit() throws {
        let json = #"{"changes": [{"key": "commandTrigger", "value": "~"}]}"#
        let result = AIConfig.preview(try AIConfig.parse(json), config: Self.none(), environment: Self.environment("use ~ as the magic key"))
        guard case let .success(preview) = result else {
            Issue.record("not a preview: \(result)")
            return
        }
        #expect(preview.edits == [.commandTrigger("~")], "\(preview.edits)")
    }

    @Test func aDifferentSymbolIsAChangeRowInBothStates() throws {
        for on in [true, false] {
            var config = Self.none()
            config.commandTriggerOn = on
            let rows = try Self.rows("#", config: config)
            #expect(rows.count == 1 && rows[0].status == .change, "on \(on): \(rows.map { $0.text(language: "en") })")
        }
    }

    @Test(arguments: ["#", "~"])
    func applyingTheSymbolTurnsTheCharacterOn(symbol: String) {
        var config = Self.none()
        AIConfig.apply([.commandTrigger(symbol)], to: &config)
        #expect(config.commandTrigger == symbol && config.commandTriggerOn)
        #expect(config.magicChord == MagicCharacterNoneConfigAcceptanceTests.optionSpace, "the chord stays")
    }
}

struct MagicCharacterNoneSettingsAcceptanceTests {
    static func service(config: String) throws -> (SettingsStore, SettingsService, URL) {
        let folder = TestScratch.temporary("character-none-settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(config.utf8).write(to: url)
        let store = SettingsStore(configURL: url)
        let service = SettingsService(store: store, platform: .mac, library: PluginLibrary(directory: folder.appendingPathComponent("plugins")),
                                      secrets: .inMemory())
        return (store, service, url)
    }

    static let none = #"{"uiLanguage": "en", "commandTrigger": "~", \#(MagicCharacterNoneConfigAcceptanceTests.chordJSON), "commandTriggerOn": false}"#

    @Test(arguments: ["#", "~"])
    func pickingACharacterInSettingsTurnsItOn(symbol: String) throws {
        let (store, service, url) = try Self.service(config: Self.none)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(!store.config.commandTriggerOn)
        #expect((try? service.set("commandTrigger", to: .string(symbol)).get()) != nil)
        #expect(store.config.commandTrigger == symbol && store.config.commandTriggerOn, "\(store.config.commandTrigger)")
        let saved = try Config.load(from: url)
        #expect(saved.commandTrigger == symbol && saved.commandTriggerOn && saved.magicChord != nil)
    }

    @Test func theSettingsHelpIsTheLineStartRule() throws {
        let (_, service, url) = try Self.service(config: #"{"uiLanguage": "en"}"#)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(service.document().field("commandTrigger")?.help == "Type one symbol, such as @ or ~, to open commands at the start of a line.")
    }
}
