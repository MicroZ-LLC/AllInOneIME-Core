import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordUnknownUsageAcceptanceTests {
    static func decode(chord: String) throws -> Config {
        let json = #"{"commandTrigger": "~", "commandTriggerOn": false, "magicChord": \#(chord)}"#
        return try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    static func again(_ config: Config) throws -> Config {
        try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
    }

    static let optionSpaceAsAMacSendsIt = KeyEvent(keyCode: 0x31, usage: 0x2C, characters: "\u{A0}",
                                                   charactersIgnoringModifiers: " ", modifiers: .option)

    @Test(arguments: [65535, 0x2FF])
    func aChordOnAUsageNoKeyHasIsDroppedOnLoadAndStaysDropped(_ usage: Int) throws {
        let config = try Self.decode(chord: #"{"keyCode": 49, "usage": \#(usage), "modifiers": 4, "name": "⌥Space"}"#)
        #expect(config.magicChord == nil, "\(String(describing: config.magicChord))")
        #expect(config.commandTriggerOn, "no combination is left, so the character is on")
        #expect(config.commandTrigger == "~")
        let back = try Self.again(config)
        #expect(back.magicChord == nil && back.commandTriggerOn && back.commandTrigger == "~")
    }

    @Test func aChordWithUsageZeroAndAKnownKeyCodeStillWorks() throws {
        let config = try Self.decode(chord: #"{"keyCode": 49, "usage": 0, "modifiers": 4, "name": "⌥Space"}"#)
        let chord = try #require(config.magicChord)
        #expect(!config.commandTriggerOn)
        #expect(chord.matches(Self.optionSpaceAsAMacSendsIt), "\(chord)")
        let back = try Self.again(config)
        #expect(!back.commandTriggerOn)
        let readAgain = try #require(back.magicChord)
        #expect(readAgain.matches(Self.optionSpaceAsAMacSendsIt))
    }

    @Test(arguments: [
        #"{"keyCode": 49, "usage": 44, "modifiers": 4, "name": "⌥Space"}"#,
        #"{"keyCode": 49, "modifiers": 4, "name": "⌥Space"}"#,
    ])
    func anOrdinaryChordIsKeptAndMatches(_ json: String) throws {
        let config = try Self.decode(chord: json)
        let chord = try #require(config.magicChord)
        #expect(!config.commandTriggerOn)
        #expect(chord.matches(Self.optionSpaceAsAMacSendsIt), "\(chord)")
        let back = try Self.again(config)
        #expect(back.magicChord == chord && !back.commandTriggerOn)
    }

    @Test(arguments: [UInt16(0x70), 0x88])
    func aChordOnAKeyOnlyTheWindowsTableKnowsIsKept(_ usage: UInt16) throws {
        #expect(WindowsKeyCodes.usageByScanCode.values.contains(usage), "the premise: Windows knows the key")
        #expect(MacKeyCodes.code(usage: usage) == nil, "the premise: the Mac table doesn't")
        let config = try Self.decode(chord: #"{"keyCode": 0, "usage": \#(usage), "modifiers": 2, "name": "⌃?"}"#)
        let chord = try #require(config.magicChord)
        #expect(chord.usage == usage)
        #expect(!config.commandTriggerOn)
        #expect(chord.matches(KeyEvent(keyCode: 0, usage: usage, characters: "", modifiers: .control)))
        let back = try Self.again(config)
        #expect(back.magicChord == chord && !back.commandTriggerOn)
    }
}
