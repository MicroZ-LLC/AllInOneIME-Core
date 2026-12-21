import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordControlEditingAcceptanceTests {
    static func control(_ usage: UInt16, _ name: String) -> KeyShortcut {
        KeyShortcut(usage: usage, modifiers: .control, name: name)
    }

    static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")

    static let editingLetters: [KeyShortcut] = letters.enumerated().filter { $0.element != "V" }.map {
        control(0x04 + UInt16($0.offset), "⌃\($0.element)")
    }

    static let allowedControl: [KeyShortcut] = [
        control(0x1E, "⌃1"), control(0x27, "⌃0"), control(0x35, "⌃`"), control(0x2C, "⌃Space"), control(0x3E, "⌃F5"),
        control(0x2D, "⌃-"), control(0x36, "⌃,"),
    ]

    static let taker = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")

    @Test func controlWithAnyLetterButVIsRefusedAsAnEditingKey() {
        for chord in Self.editingLetters {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "\(chord.name)")
            #expect(MagicChord.problem(chord, actionKey: nil) == .editingKey, "\(chord.name) with no action key")
        }
    }

    @Test func theCheckRefusesThemEvenWhenTakersAreGiven() {
        for chord in Self.editingLetters {
            for takers in [[], [Self.taker]] {
                #expect(MagicChord.check(chord, actionKey: .enter, takers: takers) == .refused(.editingKey),
                        "\(chord.name) with \(takers.count) takers")
            }
        }
    }

    @Test func theControlLetterCountIsTwentyFiveAndNoLetterIsMissing() {
        #expect(Self.editingLetters.count == 25 && Self.letters.count == 26)
        #expect(Set(Self.editingLetters.map(\.usage)).count == 25 && !Self.editingLetters.contains { $0.usage == 0x19 })
    }

    @Test func theEditingKeyMessageNamesTheChordAsUsedInTextFieldsAndTerminals() {
        let cases: [(KeyShortcut, String, String)] = [
            (Self.control(0x04, "⌃A"), "⌃A is used in text fields and terminals.", "⌃A 在文本框和终端里有用。"),
            (Self.control(0x06, "⌃C"), "⌃C is used in text fields and terminals.", "⌃C 在文本框和终端里有用。"),
            (Self.control(0x1D, "⌃Z"), "⌃Z is used in text fields and terminals.", "⌃Z 在文本框和终端里有用。"),
        ]
        for (chord, english, chinese) in cases {
            let problem = MagicChord.problem(chord, actionKey: .enter)
            #expect(problem == .editingKey, "\(chord.name)")
            #expect(MagicChordProblem.editingKey.message(chord, language: "en") == english, "\(chord.name)")
            #expect(MagicChordProblem.editingKey.message(chord, language: "zh-Hans") == chinese, "\(chord.name)")
        }
    }

    @Test func controlVKeepsTheMoreExactPasteAnywhereReason() {
        let chord = Self.control(0x19, "⌃V")
        #expect(MagicChord.problem(chord, actionKey: .enter) == .pasteAnywhere)
        #expect(MagicChord.check(chord, actionKey: .enter, takers: [Self.taker]) == .refused(.pasteAnywhere))
    }

    @Test func theLetterRuleDoesNotDependOnTheKeyboardLayout() {
        for chord in [KeyShortcut(keyCode: 0x00, usage: 0x1B, modifiers: .control, name: "⌃A"),
                      KeyShortcut(keyCode: 0x2C, usage: 0x04, modifiers: .control, name: "⌃/")] {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "usage \(chord.usage)")
        }
    }

    @Test func theOtherControlChordsStayAllowed() {
        for chord in Self.allowedControl {
            #expect(MagicChord.problem(chord, actionKey: .enter) == nil, "\(chord.name)")
            #expect(MagicChord.check(chord, actionKey: .enter, takers: []) == .free, "\(chord.name)")
        }
    }

    @Test func theOtherModifiersWithTheSameLetterKeepTheirReasons() {
        let command = KeyShortcut(usage: 0x04, modifiers: .command, name: "⌘A")
        let option = KeyShortcut(usage: 0x04, modifiers: .option, name: "⌥A")
        let shift = KeyShortcut(usage: 0x04, modifiers: .shift, name: "⇧A")
        let controlOption = KeyShortcut(usage: 0x04, modifiers: [.control, .option], name: "⌃⌥A")
        let controlShift = KeyShortcut(usage: 0x08, modifiers: [.control, .shift], name: "⌃⇧E")
        #expect(MagicChord.problem(command, actionKey: .enter) == .menuShortcut)
        #expect(MagicChord.problem(option, actionKey: .enter) == .optionTypes)
        #expect(MagicChord.problem(shift, actionKey: .enter) == .shiftTypes)
        #expect(MagicChord.problem(controlOption, actionKey: .enter) == .twoModifiers)
        #expect(MagicChord.problem(controlShift, actionKey: .enter) == .twoModifiers)
    }

    @Test func underWindowsRolesControlWithALetterIsStillTheMenuShortcut() {
        for chord in [Self.control(0x04, "⌃A"), Self.control(0x08, "⌃E"), Self.control(0x0E, "⌃K"), Self.control(0x06, "⌃C")] {
            #expect(MagicChord.problem(chord, actionKey: .enter, roles: .windows) == .menuShortcut, "\(chord.name)")
        }
        #expect(MagicChord.problem(Self.control(0x15, "⌃R"), actionKey: .enter, roles: .windows) == .panelKey)
    }
}
