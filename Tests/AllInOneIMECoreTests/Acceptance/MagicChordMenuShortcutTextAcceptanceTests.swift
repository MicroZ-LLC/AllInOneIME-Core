import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordMenuShortcutTextAcceptanceTests {
    static let menuEnglish = "Apps use ⌘ with a letter, digit or symbol for their menu shortcuts, so %@ can't open the commands."
    static let menuChinese = "App 用 ⌘ 加字母、数字或符号作菜单快捷键，所以 %@ 不能用来打开命令。"
    static let noModifierEnglish = "A key alone is needed for typing: use ⌥Space."
    static let noModifierChinese = "单按一个键是用来打字的：请用 ⌥空格。"
    static let editingEnglish = "%@ moves or edits text: use ⌥Space."
    static let editingChinese = "%@ 用来移动光标或编辑文字：请用 ⌥空格。"

    static let oldKeys = [
        "A key alone is needed for typing: use ⌃ with a letter, or ⌥Space.",
        "%@ moves or edits text: use ⌃ with a letter, or ⌥Space.",
        "Apps use ⌘ with letters for their menu shortcuts, so %@ can't open the commands.",
    ]

    static let menuTranslations: [String: String] = [
        "de": "Apps nutzen ⌘ mit einem Buchstaben, einer Ziffer oder einem Symbol für ihre Menü-Kurzbefehle, deshalb kann %@ die Befehle nicht öffnen.",
        "es": "Las apps usan ⌘ con una letra, un dígito o un símbolo para los atajos de sus menús, así que %@ no puede abrir los comandos.",
        "fr": "Les apps utilisent ⌘ avec une lettre, un chiffre ou un symbole pour les raccourcis de leurs menus\u{00A0}: %@ ne peut donc pas ouvrir les commandes.",
        "ja": "Appはメニューのショートカットに ⌘ と文字、数字、記号のキーを使うため、%@ ではコマンドを開けません。",
        "ko": "앱은 메뉴 단축키에 ⌘와 글자, 숫자 또는 기호 키를 쓰므로 %@ 키로는 명령을 열 수 없습니다.",
        "pt-BR": "Os apps usam ⌘ com uma letra, um dígito ou um símbolo nos atalhos dos menus, então %@ não pode abrir os comandos.",
        "zh-Hant": "App 用 ⌘ 加字母、數字或符號當選單快速鍵，所以 %@ 不能用來開啟指令。",
    ]

    static let noModifierTranslations: [String: String] = [
        "de": "Eine einzelne Taste wird zum Tippen gebraucht: Nimm ⌥Leertaste.",
        "es": "Una tecla sola se necesita para escribir: usa ⌥Espacio.",
        "fr": "Une touche seule sert à saisir du texte\u{00A0}: utilisez ⌥Espace.",
        "ja": "キー単独は文字入力に使います。⌥スペースにしてください。",
        "ko": "키 하나만 누르는 것은 입력에 쓰입니다. ⌥Space를 쓰세요.",
        "pt-BR": "Uma tecla sozinha é necessária para digitar: use ⌥Espaço.",
        "zh-Hant": "單按一個鍵是用來打字的：請改用 ⌥空白鍵。",
    ]

    static let editingTranslations: [String: String] = [
        "de": "%@ bewegt den Cursor oder bearbeitet Text: Nimm ⌥Leertaste.",
        "es": "%@ mueve el cursor o edita el texto: usa ⌥Espacio.",
        "fr": "%@ déplace le curseur ou modifie le texte\u{00A0}: utilisez ⌥Espace.",
        "ja": "%@ はカーソル移動やテキスト編集に使います。⌥スペースにしてください。",
        "ko": "%@ 키는 커서 이동이나 텍스트 편집에 쓰입니다. ⌥Space로 바꾸세요.",
        "pt-BR": "%@ move o cursor ou edita o texto: use ⌥Espaço.",
        "zh-Hant": "%@ 用來移動游標或編輯文字：請改用 ⌥空白鍵。",
    ]

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let alone: [KeyShortcut] = [shortcut(0x31, [], "Space"), shortcut(0x26, [], "J"), shortcut(0x60, [], "F5")]
    static let editing: [KeyShortcut] = [
        shortcut(0x7B, .option, "⌥←"), shortcut(0x24, .command, "⌘⏎"), shortcut(0x30, .control, "⌃⇥"),
        KeyShortcut(usage: 0x04, modifiers: .control, name: "⌃A"),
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

    static func check(_ english: String, chinese: String, translations: [String: String]) throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings), "no live catalog entry \"\(english)\"")
        #expect(entry["comment"] as? String == chinese)
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        #expect(Set(translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others))
        for (language, text) in translations {
            #expect(translated[language] == text, "\(language): \(translated[language] ?? "none")")
        }
    }

    @Test func theCatalogHoldsTheMenuShortcutTextInEveryLanguage() throws {
        try Self.check(Self.menuEnglish, chinese: Self.menuChinese, translations: Self.menuTranslations)
    }

    @Test func theCatalogHoldsTheNoModifierTextInEveryLanguage() throws {
        try Self.check(Self.noModifierEnglish, chinese: Self.noModifierChinese, translations: Self.noModifierTranslations)
    }

    @Test func theCatalogHoldsTheEditingKeyTextInEveryLanguage() throws {
        try Self.check(Self.editingEnglish, chinese: Self.editingChinese, translations: Self.editingTranslations)
    }

    @Test func theRoundFiveTextsAreNoLongerLiveCatalogEntries() throws {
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
