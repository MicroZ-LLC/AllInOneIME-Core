import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordConfigAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    static func object(_ config: Config) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    @Test func theChordRoundTrips() throws {
        var config = Config.default
        config.magicChord = Self.optionSpace
        let written = try Self.object(config)
        let chord = try #require(written["magicChord"] as? [String: Any], "\(written.keys.sorted())")
        #expect(chord["keyCode"] as? Int == 49)
        #expect(chord["usage"] as? Int == 44)
        #expect(chord["modifiers"] as? Int == 4)
        #expect(chord["name"] as? String == "⌥Space")
        #expect(chord.count == 4, "\(chord)")
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(back.magicChord == Self.optionSpace)
    }

    @Test func theChordLoadsFromItsWrittenForm() throws {
        let config = try Self.decode(#"{"magicChord": {"keyCode": 49, "usage": 44, "modifiers": 4, "name": "⌥Space"}}"#)
        #expect(config.magicChord == Self.optionSpace)
        #expect(config.commandTrigger == "@")
    }

    @Test func anOldConfigKeepsItsCharacterAndHasNoChord() throws {
        let config = try Self.decode(#"{"commandTrigger": "~"}"#)
        #expect(config.commandTrigger == "~" && config.magicChord == nil)
        let written = try Self.object(config)
        #expect(written["magicChord"] == nil, "\(written.keys.sorted())")
        #expect(written["commandTrigger"] as? String == "~")
    }

    @Test func aChordTheSettingsWouldRefuseIsDroppedOnLoad() throws {
        let refused = [
            #"{"keyCode": 49, "usage": 44, "modifiers": 0, "name": "Space"}"#,
            #"{"keyCode": 0, "usage": 4, "modifiers": 1, "name": "⇧A"}"#,
            #"{"keyCode": 49, "usage": 44, "modifiers": 6, "name": "⌃⌥Space"}"#,
            #"{"keyCode": 38, "usage": 13, "modifiers": 8, "name": "⌘J"}"#,
            #"{"keyCode": 48, "usage": 43, "modifiers": 8, "name": "⌘⇥"}"#,
        ]
        for chord in refused {
            let config = try Self.decode(#"{"commandTrigger": "~", "magicChord": \#(chord)}"#)
            #expect(config.magicChord == nil, "\(chord) is dropped")
            #expect(config.commandTrigger == "~" && config.commandTriggerOn, "the character is the magic key: \(chord)")
        }
    }

    @Test func anOptionChordWithAKeyThatTypesIsDroppedOnLoadAndTheCharacterIsActive() throws {
        let refused = [
            #"{"keyCode": 38, "usage": 13, "modifiers": 4, "name": "⌥J"}"#,
            #"{"keyCode": 14, "usage": 8, "modifiers": 4, "name": "⌥E"}"#,
        ]
        for chord in refused {
            let config = try Self.decode(#"{"commandTrigger": "~", "commandTriggerOn": false, "magicChord": \#(chord)}"#)
            #expect(config.magicChord == nil, "\(chord) is dropped")
            #expect(config.commandTrigger == "~" && config.commandTriggerOn, "the character stays and is on: \(chord)")
        }
    }

    @Test func theChordIsAKnownKeyAndNotSynced() {
        #expect(Config.allKeys.contains("magicChord"))
        #expect(!ICloudSync.settingsKeys.contains("magicChord"))
        #expect(ICloudSync.settingsKeys.contains("commandTrigger"))
    }

    @Test func theDefaultHasNoChord() {
        #expect(Config.default.magicChord == nil)
    }
}
