import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordMenuShortcutTextAcceptanceTests {
    static let menuEnglish = "%@ is a menu shortcut."
    static let menuChinese = "%@ 是菜单快捷键。"
    static let noModifierEnglish = "A single key can't be used: add a modifier."
    static let noModifierChinese = "单个键不能用，要加修饰键。"
    static let editingEnglish = "%@ is an editing key in text fields."
    static let editingChinese = "%@ 是文本框的编辑键。"

    static let oldKeys = [
        "A key alone is needed for typing: use ⌃ with a letter, or ⌥Space.",
        "%@ moves or edits text: use ⌃ with a letter, or ⌥Space.",
        "Apps use ⌘ with letters for their menu shortcuts, so %@ can't open the commands.",
        "Apps use ⌘ with a letter, digit or symbol for their menu shortcuts, so %@ can't open the commands.",
        "A key alone is needed for typing: use ⌥Space.",
        "%@ moves or edits text: use ⌥Space.",
    ]

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let alone: [KeyShortcut] = [shortcut(0x31, [], "Space"), shortcut(0x26, [], "J"), shortcut(0x60, [], "F5")]
    static let editing: [KeyShortcut] = [
        shortcut(0x7B, .option, "⌥←"), shortcut(0x24, .command, "⌘⏎"), shortcut(0x30, .control, "⌃⇥"), shortcut(0x30, .option, "⌥⇥"),
    ]
    static let menu: [KeyShortcut] = [
        shortcut(0x26, .command, "⌘J"),
        KeyShortcut(usage: 0x1E, modifiers: .command, name: "⌘1"),
        KeyShortcut(usage: 0x38, modifiers: .command, name: "⌘/"),
        KeyShortcut(usage: 0x36, modifiers: .command, name: "⌘,"),
    ]

    static func filled(_ text: String, _ name: String) -> String {
        text.replacingOccurrences(of: "%@", with: name)
    }

    @Test func aKeyAloneSuggestsOnlyOptionSpaceWithNoKeyName() {
        for chord in Self.alone {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .noModifier, "\(chord.name)")
            #expect(MagicChordProblem.noModifier.message(chord, language: "en") == Self.noModifierEnglish, "\(chord.name)")
            #expect(MagicChordProblem.noModifier.message(chord, language: "zh-Hans") == Self.noModifierChinese, "\(chord.name)")
        }
    }

    @Test func anEditingKeyNamesItselfFirstAndSuggestsOnlyOptionSpace() {
        for chord in Self.editing {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .editingKey, "\(chord.name)")
            let english = Self.filled(Self.editingEnglish, MagicChord.name(chord, language: "en"))
            let chinese = Self.filled(Self.editingChinese, MagicChord.name(chord, language: "zh-Hans"))
            #expect(MagicChordProblem.editingKey.message(chord, language: "en") == english, "\(chord.name)")
            #expect(MagicChordProblem.editingKey.message(chord, language: "zh-Hans") == chinese, "\(chord.name)")
        }
    }

    @Test func theMenuShortcutReasonCoversLettersDigitsAndSymbols() {
        for chord in Self.menu {
            #expect(MagicChord.problem(chord, actionKey: .enter) == .menuShortcut, "\(chord.name)")
            let english = Self.filled(Self.menuEnglish, MagicChord.name(chord, language: "en"))
            let chinese = Self.filled(Self.menuChinese, MagicChord.name(chord, language: "zh-Hans"))
            #expect(MagicChordProblem.menuShortcut.message(chord, language: "en") == english, "\(chord.name)")
            #expect(MagicChordProblem.menuShortcut.message(chord, language: "zh-Hans") == chinese, "\(chord.name)")
        }
    }

    static let representative: [(MagicChordProblem, [KeyShortcut])] = [
        (.notAKey, [shortcut(0x3A, .option, "⌥")]),
        (.escape, [shortcut(0x35, .option, "⌥⎋")]),
        (.noModifier, alone),
        (.twoModifiers, [shortcut(0x31, [.option, .command], "⌥⌘Space"), shortcut(0x00, [.control, .option], "⌃⌥A")]),
        (.editingKey, editing),
        (.shiftTypes, [shortcut(0x00, .shift, "⇧A")]),
        (.pasteAnywhere, [shortcut(0x09, .control, "⌃V")]),
        (.panelKey, [shortcut(0x0F, .command, "⌘R")]),
        (.menuShortcut, menu),
        (.optionTypes, [shortcut(0x12, .option, "⌥1"), shortcut(0x26, .option, "⌥J")]),
        (.switchesApps, [shortcut(0x30, .command, "⌘⇥")]),
        (.actionKey, [shortcut(0x31, .option, "⌥Space")]),
    ]

    @Test func noReasonSuggestsControlWithALetterOrUsesTheOldMenuWording() {
        for (problem, chords) in Self.representative {
            for chord in chords {
                let english = problem.message(chord, language: "en")
                let chinese = problem.message(chord, language: "zh-Hans")
                #expect(!english.contains("⌃ with a letter"), "\(problem) \(chord.name): \(english)")
                #expect(!chinese.contains("⌃ 加字母"), "\(problem) \(chord.name): \(chinese)")
                #expect(!english.contains("with letters"), "\(problem) \(chord.name): \(english)")
                #expect(!chinese.contains("加字母作"), "\(problem) \(chord.name): \(chinese)")
            }
        }
    }

    @Test func theCatalogHoldsTheNewTextsWithTheirChinese() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for (english, chinese) in [(Self.menuEnglish, Self.menuChinese), (Self.noModifierEnglish, Self.noModifierChinese),
                                   (Self.editingEnglish, Self.editingChinese)] {
            let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings), "no live catalog entry \"\(english)\"")
            #expect(entry["comment"] as? String == chinese, "\(english)")
        }
    }

    @Test func theOlderTextsAreNoLongerLiveCatalogEntries() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in Self.oldKeys {
            #expect(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings) == nil, "\"\(english)\" is still live")
        }
    }

    @Test func noLiveCatalogEntrySuggestsControlWithALetter() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for (key, value) in strings where value["extractionState"] as? String != "stale" {
            #expect(!key.contains("⌃ with a letter"), "\"\(key)\"")
            #expect(!(value["comment"] as? String ?? "").contains("⌃ 加字母"), "\"\(key)\" in Chinese")
            for (language, text) in Cleanup079FalseTextAcceptanceTests.translations(value) {
                #expect(!text.contains("⌃ with a letter") && !text.contains("⌃ 加字母"), "\(language): \"\(key)\"")
            }
        }
    }
}
