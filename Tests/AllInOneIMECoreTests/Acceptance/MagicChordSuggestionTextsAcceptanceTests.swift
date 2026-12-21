import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordSuggestionTextsAcceptanceTests {
    static let noModifierEnglish = "A single key can't be used: add a modifier."
    static let noModifierChinese = "单个键不能用，要加修饰键。"
    static let editingEnglish = "%@ is an editing key in text fields."
    static let editingChinese = "%@ 是文本框的编辑键。"
    static let terminalEnglish = "%@ is used in text fields and terminals."
    static let terminalChinese = "%@ 在文本框和终端里有用。"

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let alone: [KeyShortcut] = [shortcut(0x31, [], "Space"), shortcut(0x26, [], "J"), shortcut(0x60, [], "F5")]
    static let editing: [KeyShortcut] = [
        shortcut(0x7B, .option, "⌥←"), shortcut(0x24, .command, "⌘⏎"), shortcut(0x30, .control, "⌃⇥"),
        shortcut(0x33, .option, "⌥⌫"),
    ]

    @Test func aKeyAloneSaysAModifierIsNeededWithoutNamingTheKey() {
        for chord in Self.alone {
            let problem = MagicChord.problem(chord, actionKey: .enter)
            #expect(problem == .noModifier, "\(chord.name): \(String(describing: problem))")
            #expect(MagicChordProblem.noModifier.message(chord, language: "en") == Self.noModifierEnglish, "\(chord.name)")
            #expect(MagicChordProblem.noModifier.message(chord, language: "zh-Hans") == Self.noModifierChinese, "\(chord.name)")
        }
    }

    @Test func anEditingKeyNamesItselfAndSaysItIsAnEditingKey() {
        for chord in Self.editing {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "\(chord.name)")
            let name = MagicChord.name(chord, language: "en")
            let nameZh = MagicChord.name(chord, language: "zh-Hans")
            let english = Self.editingEnglish.replacingOccurrences(of: "%@", with: name)
            let chinese = Self.editingChinese.replacingOccurrences(of: "%@", with: nameZh)
            #expect(MagicChordProblem.editingKey.message(chord, language: "en") == english, "\(chord.name)")
            #expect(MagicChordProblem.editingKey.message(chord, language: "zh-Hans") == chinese, "\(chord.name)")
        }
    }

    static let terminal: [KeyShortcut] = [shortcut(0x00, .control, "⌃A"), shortcut(0x0E, .control, "⌃E"), shortcut(0x08, .control, "⌃C")]

    @Test func controlWithALetterSaysItIsUsedInTextFieldsAndTerminals() {
        for chord in Self.terminal {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "\(chord.name)")
            let name = MagicChord.name(chord, language: "en")
            #expect(MagicChordProblem.editingKey.message(chord, language: "en") == Self.terminalEnglish.replacingOccurrences(of: "%@", with: name))
            #expect(MagicChordProblem.editingKey.message(chord, language: "zh-Hans") == Self.terminalChinese.replacingOccurrences(of: "%@", with: name))
        }
    }

    static let everyProblem: [(MagicChordProblem, KeyShortcut)] = [
        (.notAKey, shortcut(0x3A, .option, "⌥")),
        (.escape, shortcut(0x35, .option, "⌥⎋")),
        (.noModifier, shortcut(0x26, [], "J")),
        (.twoModifiers, shortcut(0x31, [.option, .command], "⌥⌘Space")),
        (.editingKey, shortcut(0x7B, .option, "⌥←")),
        (.shiftTypes, shortcut(0x00, .shift, "⇧A")),
        (.pasteAnywhere, shortcut(0x09, .control, "⌃V")),
        (.panelKey, shortcut(0x0F, .command, "⌘R")),
        (.menuShortcut, shortcut(0x26, .command, "⌘J")),
        (.optionTypes, shortcut(0x26, .option, "⌥J")),
        (.switchesApps, shortcut(0x30, .command, "⌘⇥")),
        (.actionKey, shortcut(0x31, .option, "⌥Space")),
    ]

    @Test func noReasonSuggestsALetterWithAModifierOtherThanControl() {
        let oldEnglish = ["⌃ with a letter", "pick a letter", "Hold one of ⌘ ⌥ ⌃ ⇧", "⌥ with a letter types characters"]
        let oldChinese = ["⌃ 加字母", "请按住 ⌘ ⌥ ⌃ ⇧", "请换成字母", "⌥ 加字母会打出字符"]
        for (problem, chord) in Self.everyProblem {
            let english = problem.message(chord, language: "en")
            let chinese = problem.message(chord, language: "zh-Hans")
            for text in oldEnglish { #expect(!english.contains(text), "\(problem) in English: \(english)") }
            for text in oldChinese { #expect(!chinese.contains(text), "\(problem) in Chinese: \(chinese)") }
        }
    }

    static func check(_ english: String, chinese: String) throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings), "no live catalog entry \"\(english)\"")
        #expect(entry["comment"] as? String == chinese)
    }

    @Test func theCatalogHoldsTheNewTextsWithTheirChinese() throws {
        try Self.check(Self.noModifierEnglish, chinese: Self.noModifierChinese)
        try Self.check(Self.editingEnglish, chinese: Self.editingChinese)
        try Self.check(Self.terminalEnglish, chinese: Self.terminalChinese)
    }

    @Test func theOldTextsAreNoLongerLiveCatalogEntries() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let old = [
            "Hold one of ⌘ ⌥ ⌃ ⇧ with %@: a key alone is needed for typing.",
            "%@ moves or edits text: pick a letter, digit, symbol, Space or F-key.",
            "⌥ with a letter types characters (for example accents).",
            "A key alone is needed for typing: use ⌃ with a letter, or ⌥Space.",
            "%@ moves or edits text: use ⌃ with a letter, or ⌥Space.",
            "A key alone is needed for typing: use ⌥Space.",
            "%@ moves or edits text: use ⌥Space.",
            "Hold one modifier and press one key, like ⌥Space.",
        ]
        for english in old {
            #expect(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings) == nil, "\"\(english)\" is still live")
        }
    }
}
