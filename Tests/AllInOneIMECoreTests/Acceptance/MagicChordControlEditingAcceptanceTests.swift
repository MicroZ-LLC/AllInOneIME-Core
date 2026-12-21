import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordControlEditingAcceptanceTests {
    static func control(_ usage: UInt16, _ name: String) -> KeyShortcut {
        KeyShortcut(usage: usage, modifiers: .control, name: name)
    }

    static let editingLetters: [KeyShortcut] = [
        control(0x04, "⌃A"), control(0x05, "⌃B"), control(0x07, "⌃D"), control(0x08, "⌃E"),
        control(0x09, "⌃F"), control(0x0B, "⌃H"), control(0x0E, "⌃K"), control(0x11, "⌃N"),
        control(0x12, "⌃O"), control(0x13, "⌃P"), control(0x17, "⌃T"), control(0x1C, "⌃Y"),
    ]

    static let allowedControl: [KeyShortcut] = [
        control(0x06, "⌃C"), control(0x0A, "⌃G"), control(0x0C, "⌃I"), control(0x0D, "⌃J"),
        control(0x0F, "⌃L"), control(0x10, "⌃M"), control(0x14, "⌃Q"), control(0x15, "⌃R"),
        control(0x16, "⌃S"), control(0x18, "⌃U"), control(0x1A, "⌃W"), control(0x1B, "⌃X"),
        control(0x1D, "⌃Z"), control(0x1E, "⌃1"), control(0x35, "⌃`"), control(0x2C, "⌃Space"),
        control(0x3E, "⌃F5"),
    ]

    static let taker = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")

    @Test func controlWithATextEditingLetterIsRefusedAsAnEditingKey() {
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

    @Test func theEditingKeyMessageNamesTheChordThenSuggestsOptionSpace() {
        let cases: [(KeyShortcut, String, String)] = [
            (Self.control(0x04, "⌃A"), "⌃A moves or edits text: use ⌥Space.", "⌃A 用来移动光标或编辑文字：请用 ⌥空格。"),
            (Self.control(0x08, "⌃E"), "⌃E moves or edits text: use ⌥Space.", "⌃E 用来移动光标或编辑文字：请用 ⌥空格。"),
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
        for chord in [Self.control(0x04, "⌃A"), Self.control(0x08, "⌃E"), Self.control(0x0E, "⌃K")] {
            #expect(MagicChord.problem(chord, actionKey: .enter, roles: .windows) == .menuShortcut, "\(chord.name)")
        }
        #expect(MagicChord.problem(Self.control(0x15, "⌃R"), actionKey: .enter, roles: .windows) == .panelKey)
    }
}
