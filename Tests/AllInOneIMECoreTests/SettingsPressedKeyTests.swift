import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsPressedKeyTests {
    private func set(_ field: String, _ value: String, in rig: SettingsRig) -> String? {
        if case let .failure(problem) = rig.service.set(field, to: .string(value)) { return problem.message }
        return nil
    }

    private func label(_ field: String, in rig: SettingsRig) -> String? {
        let field = rig.service.document().field(field)
        return field?.choices?.first { $0.value == field?.value }?.label
    }

    @Test func aCombinationPressedIsTheMagicKey() throws {
        let rig = try SettingsRig("")
        #expect(rig.service.document().field("magicChord")?.records == true)
        #expect(set("magicChord", "press:2:63:", in: rig) == nil)
        #expect(label("magicChord", in: rig) == "Ctrl+F6")
        let chord = try #require(try Config.load(from: rig.url).magicChord)
        #expect(chord.usage == 63 && chord.modifiers == .command)
        #expect(set("magicChord", "press:2:44: ", in: rig) == nil)
        #expect(label("magicChord", in: rig) == "Ctrl+Space")
        #expect(set("magicChord", "off", in: rig) == nil)
        #expect(try Config.load(from: rig.url).magicChord == nil)
    }

    @Test func oneThatCannotBeTheMagicKeySaysWhy() throws {
        let rig = try SettingsRig("")
        for (pressed, said) in [
            ("press:2:22:S", "Ctrl+S is a menu shortcut."), ("press:4:61:", "Alt+F4 doesn't reach"),
            ("press:8:4:A", "Win+A doesn't reach"), ("press:0:63:", "single key"), ("press:1:4:A", "types a character"),
            ("press:3:63:", "more than one modifier"), ("press:x:63:", ""), ("press:2:0:", ""),
        ] {
            let message = set("magicChord", pressed, in: rig)
            #expect(said.isEmpty ? message != nil : message?.contains(said) == true, "\(pressed): \(message ?? "taken")")
        }
        #expect(try Config.load(from: rig.url).magicChord == nil)
    }

    @Test func aKeyPressedIsTheActionKey() throws {
        let rig = try SettingsRig("")
        #expect(rig.service.document().field("actionKey")?.choices?.compactMap(\.value.string) == ["enter", "optionTap", "optionSpace", "space"])
        for (pressed, key, name) in [
            ("press:2:44: ", ActionKey.optionSpace, "Ctrl+Space"), ("press:0:44: ", .space, "Space"), ("press:0:40:", .enter, "Enter"),
            ("optionTap", .optionTap, "Tap Ctrl"),
        ] {
            #expect(set("actionKey", pressed, in: rig) == nil)
            #expect(try Config.load(from: rig.url).actionKey == key)
            #expect(label("actionKey", in: rig) == name)
        }
        for (pressed, name) in [("press:2:40:", "Ctrl+Enter"), ("press:0:69:", "F12"), ("press:2:14:K", "Ctrl+K"), ("press:4:44: ", "Alt+Space")] {
            #expect(set("actionKey", pressed, in: rig) == nil)
            #expect(label("actionKey", in: rig) == name)
        }
        #expect(set("actionKey", "press:0:14:K", in: rig)?.contains("add Ctrl") == true)
        #expect(set("actionKey", "press:4:14:K", in: rig)?.contains("doesn't reach") == true)
        #expect(label("actionKey", in: rig) == "Alt+Space")
    }

    @Test func theMagicKeyIsNotTheActionKeyToo() throws {
        let rig = try SettingsRig("")
        #expect(set("actionKey", "optionSpace", in: rig) == nil)
        #expect(set("magicChord", "4:44", in: rig) == nil, "Alt+Space isn't Ctrl+Space")
        #expect(set("magicChord", "press:2:44: ", in: rig)?.contains("your action key") == true)
    }
}
