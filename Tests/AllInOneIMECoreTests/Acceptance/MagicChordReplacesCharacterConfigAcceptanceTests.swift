import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordReplacesCharacterConfigAcceptanceTests {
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

    @Test func theCharacterIsTheMagicKeyByDefault() {
        #expect(Config.default.commandTriggerOn && Config.default.magicChord == nil && Config.default.commandTrigger == "@")
    }

    @Test func theCharacterIsOnExactlyWhileNoCombinationIsSet() {
        var config = Config.default
        for chord in [Self.optionSpace, nil, KeyShortcut(keyCode: 0x60, modifiers: .option, name: "⌥F5"), nil] {
            config.magicChord = chord
            #expect(config.commandTriggerOn == (chord == nil), "\(String(describing: chord))")
        }
    }

    @Test func settingACombinationKeepsTheStoredCharacter() {
        let config = Self.withChord(trigger: "#")
        #expect(config.commandTrigger == "#" && !config.commandTriggerOn)
    }

    @Test func storingAnotherCharacterLeavesTheCombinationTheMagicKey() {
        var config = Self.withChord()
        config.commandTrigger = "#"
        #expect(config.magicChord == Self.optionSpace && !config.commandTriggerOn && config.commandTrigger == "#")
    }

    @Test func removingTheCombinationBringsTheLastCharacterBack() {
        var config = Self.withChord()
        config.magicChord = nil
        #expect(config.commandTriggerOn && config.commandTrigger == "~", "the kept character comes back")
        config.magicChord = Self.optionSpace
        #expect(!config.commandTriggerOn, "a combination set again replaces it again")
    }

    @Test func settingAnotherCombinationKeepsTheCharacterReplaced() {
        var config = Self.withChord()
        config.magicChord = KeyShortcut(keyCode: 0x32, modifiers: .control, name: "⌃`")
        #expect(!config.commandTriggerOn && config.commandTrigger == "~")
    }

    @Test(arguments: ["#", "~"])
    func choosingACharacterSetsItAndRemovesTheCombination(symbol: String) {
        var config = Self.withChord()
        config.chooseCommandTrigger(symbol)
        #expect(config.commandTrigger == symbol && config.magicChord == nil && config.commandTriggerOn)
    }

    @Test func choosingAnInvalidSymbolFallsBackAsThePropertyDoes() {
        var chosen = Self.withChord()
        chosen.chooseCommandTrigger("ab")
        var assigned = Self.withChord()
        assigned.commandTrigger = "ab"
        #expect(chosen.commandTrigger == assigned.commandTrigger && chosen.commandTrigger == "@")
        #expect(chosen.commandTriggerOn && chosen.magicChord == nil)
    }

    @Test func theFlagIsNeverWritten() throws {
        let withChord = Self.withChord()
        let written = try Self.object(withChord)
        #expect(written["commandTriggerOn"] == nil, "\(written.keys.sorted())")
        #expect(written["commandTrigger"] as? String == "~")
        #expect(written["magicChord"] != nil)
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(withChord))
        #expect(!back.commandTriggerOn && back.magicChord == Self.optionSpace && back.commandTrigger == "~")
        var chosen = withChord
        chosen.chooseCommandTrigger("#")
        let character = try Self.object(chosen)
        #expect(character["commandTriggerOn"] == nil && character["magicChord"] == nil, "\(character.keys.sorted())")
        #expect(character["commandTrigger"] as? String == "#")
        #expect(try Self.object(.default)["commandTriggerOn"] == nil)
        for value in ["true", "false"] {
            let leftover = try Self.decode(#"{\#(Self.chordJSON), "commandTriggerOn": \#(value)}"#)
            #expect(try Self.object(leftover)["commandTriggerOn"] == nil, "read from a file with \(value)")
        }
    }

    @Test func aFileWithBothUsesTheCombinationOnly() throws {
        let both = try Self.decode(#"{"commandTrigger": "~", \#(Self.chordJSON)}"#)
        #expect(both.magicChord == Self.optionSpace && !both.commandTriggerOn && both.commandTrigger == "~")
        let chordAlone = try Self.decode("{\(Self.chordJSON)}")
        #expect(chordAlone.magicChord == Self.optionSpace && !chordAlone.commandTriggerOn && chordAlone.commandTrigger == "@")
    }

    @Test func aFileWithoutACombinationUsesTheCharacter() throws {
        let character = try Self.decode(#"{"commandTrigger": "~"}"#)
        #expect(character.commandTriggerOn && character.commandTrigger == "~")
        #expect(try Self.decode("{}").commandTriggerOn)
    }

    static let leftovers = ["true", "false", #""no""#, "0", "1", "null", "[]", #"{"a": 1}"#]

    @Test(arguments: leftovers)
    func aLeftoverFlagInAFileChangesNothing(_ value: String) throws {
        let refused = #""magicChord": {"keyCode": 38, "usage": 13, "modifiers": 8, "name": "⌘J"}"#
        for rest in [Self.chordJSON, #""magicChord": null"#, refused, #""typeOut": true"#] {
            let without = try Self.decode(#"{"commandTrigger": "~", \#(rest)}"#)
            let with = try Self.decode(#"{"commandTrigger": "~", \#(rest), "commandTriggerOn": \#(value)}"#)
            #expect(with == without, "\(value) with \(rest)")
            #expect(with.commandTriggerOn == (with.magicChord == nil), "\(value) with \(rest)")
        }
    }

    @Test(arguments: [
        #"{"keyCode": 38, "usage": 13, "modifiers": 8, "name": "⌘J"}"#,
        #"{"keyCode": 49, "usage": 44, "modifiers": 0, "name": "Space"}"#,
        #"{"keyCode": 49, "usage": 65535, "modifiers": 4, "name": "⌥Space"}"#,
        #""⌥Space""#,
    ])
    func aCombinationDroppedOnLoadLeavesTheCharacterActive(_ chord: String) throws {
        let config = try Self.decode(#"{"commandTrigger": "~", "magicChord": \#(chord)}"#)
        #expect(config.magicChord == nil && config.commandTriggerOn && config.commandTrigger == "~", "\(chord)")
    }

    @Test func onlyTheCharacterIsSynced() {
        #expect(Config.allKeys.contains("commandTrigger") && Config.allKeys.contains("magicChord"))
        #expect(!ICloudSync.settingsKeys.contains("commandTriggerOn"))
        #expect(!ICloudSync.settingsKeys.contains("magicChord"))
        let sent = ICloudSync.values(of: Self.withChord(), in: Set(ICloudSync.Category.allCases))
        #expect(sent["magicChord"] == nil && sent["commandTriggerOn"] == nil, "\(sent.keys.sorted())")
        #expect(sent["commandTrigger"] == .string("~"))
    }

    @Test func aFileRoundTripKeepsTheCombinationAndTheCharacterBehindIt() throws {
        let folder = TestScratch.temporary("chord-replaces-character-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(##"{"commandTrigger": "#", \##(Self.chordJSON), "commandTriggerOn": true}"##.utf8).write(to: url)
        var loaded = try Config.load(from: url)
        #expect(!loaded.commandTriggerOn && loaded.commandTrigger == "#" && loaded.magicChord == Self.optionSpace)
        try loaded.write(to: url)
        loaded = try Config.load(from: url)
        #expect(!loaded.commandTriggerOn && loaded.commandTrigger == "#" && loaded.magicChord == Self.optionSpace)
        loaded.magicChord = nil
        try loaded.write(to: url)
        let back = try Config.load(from: url)
        #expect(back.commandTriggerOn && back.commandTrigger == "#" && back.magicChord == nil)
    }
}

struct MagicChordReplacesCharacterAIConfigAcceptanceTests {
    typealias Config = AllInOneIMECore.Config

    static func environment(_ typed: String) -> AIConfig.Environment { AIConfig.Environment(chinese: false, typedText: typed) }

    static func withChord() -> Config { MagicChordReplacesCharacterConfigAcceptanceTests.withChord() }

    static func rows(_ symbol: String, config: Config) throws -> [AIConfig.Row] {
        let json = #"{"changes": [{"key": "commandTrigger", "value": "\#(symbol)"}]}"#
        return AIConfig.check(try AIConfig.parse(json), config: config, environment: environment("use \(symbol) as the magic key")).rows
    }

    @Test func theSameSymbolWithACombinationIsAChangeRow() throws {
        let config = Self.withChord()
        let rows = try Self.rows("~", config: config)
        #expect(rows.count == 1 && rows[0].status == .change && rows[0].edit == .commandTrigger("~"), "\(rows.map { $0.text(language: "en") })")
    }

    @Test func theSameSymbolWithoutACombinationIsAlreadySet() throws {
        var config = Self.withChord()
        config.magicChord = nil
        let json = #"{"changes": [{"key": "commandTrigger", "value": "~"}]}"#
        let result = AIConfig.preview(try AIConfig.parse(json), config: config, environment: Self.environment("use ~ as the magic key"))
        #expect(result == .failure(.alreadySet), "\(result)")
    }

    @Test func theSameSymbolWithACombinationIsAPreviewWithAnEdit() throws {
        let json = #"{"changes": [{"key": "commandTrigger", "value": "~"}]}"#
        let result = AIConfig.preview(try AIConfig.parse(json), config: Self.withChord(), environment: Self.environment("use ~ as the magic key"))
        guard case let .success(preview) = result else {
            Issue.record("not a preview: \(result)")
            return
        }
        #expect(preview.edits == [.commandTrigger("~")], "\(preview.edits)")
    }

    @Test func aDifferentSymbolIsAChangeRowInBothStates() throws {
        for chord in [Self.withChord().magicChord, nil] {
            var config = Self.withChord()
            config.magicChord = chord
            let rows = try Self.rows("#", config: config)
            #expect(rows.count == 1 && rows[0].status == .change, "\(String(describing: chord)): \(rows.map { $0.text(language: "en") })")
        }
    }

    @Test(arguments: ["#", "~"])
    func applyingTheSymbolRemovesTheCombination(symbol: String) {
        var config = Self.withChord()
        AIConfig.apply([.commandTrigger(symbol)], to: &config)
        #expect(config.commandTrigger == symbol && config.commandTriggerOn)
        #expect(config.magicChord == nil)
    }
}

struct MagicChordReplacesCharacterSettingsAcceptanceTests {
    static func service(config: String) throws -> (SettingsStore, SettingsService, URL) {
        let folder = TestScratch.temporary("chord-replaces-character-settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(config.utf8).write(to: url)
        let store = SettingsStore(configURL: url)
        let service = SettingsService(store: store, platform: .mac, library: PluginLibrary(directory: folder.appendingPathComponent("plugins")),
                                      secrets: .inMemory())
        return (store, service, url)
    }

    static let withChord = #"{"uiLanguage": "en", "commandTrigger": "~", \#(MagicChordReplacesCharacterConfigAcceptanceTests.chordJSON)}"#

    @Test(arguments: ["#", "~"])
    func pickingACharacterInSettingsRemovesTheCombination(symbol: String) throws {
        let (store, service, url) = try Self.service(config: Self.withChord)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(!store.config.commandTriggerOn)
        #expect((try? service.set("commandTrigger", to: .string(symbol)).get()) != nil)
        #expect(store.config.commandTrigger == symbol && store.config.magicChord == nil && store.config.commandTriggerOn, "\(store.config.commandTrigger)")
        let saved = try Config.load(from: url)
        #expect(saved.commandTrigger == symbol && saved.commandTriggerOn && saved.magicChord == nil)
    }

    @Test func theSettingsHelpIsTheLineStartRule() throws {
        let (_, service, url) = try Self.service(config: #"{"uiLanguage": "en"}"#)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(service.document().field("commandTrigger")?.help == "Type one symbol, such as @ or ~, to open commands at the start of a line.")
    }
}
