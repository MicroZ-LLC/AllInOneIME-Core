import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordSuggestionTextsAcceptanceTests {
    static let noModifierEnglish = "A key alone is needed for typing: use ⌃ with a letter, or ⌥Space."
    static let noModifierChinese = "单按一个键是用来打字的：请用 ⌃ 加字母，或 ⌥空格。"
    static let editingEnglish = "%@ moves or edits text: use ⌃ with a letter, or ⌥Space."
    static let editingChinese = "%@ 用来移动光标或编辑文字：请用 ⌃ 加字母，或 ⌥空格。"

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let alone: [KeyShortcut] = [shortcut(0x31, [], "Space"), shortcut(0x26, [], "J"), shortcut(0x60, [], "F5")]
    static let editing: [KeyShortcut] = [
        shortcut(0x7B, .option, "⌥←"), shortcut(0x24, .command, "⌘⏎"), shortcut(0x30, .control, "⌃⇥"),
        shortcut(0x33, .option, "⌥⌫"),
    ]

    @Test func aKeyAloneSuggestsControlWithALetterOrOptionSpaceWithoutNamingTheKey() {
        for chord in Self.alone {
            let problem = MagicChord.problem(chord, actionKey: .enter)
            #expect(problem == .noModifier, "\(chord.name): \(String(describing: problem))")
            #expect(MagicChordProblem.noModifier.message(chord, language: "en") == Self.noModifierEnglish, "\(chord.name)")
            #expect(MagicChordProblem.noModifier.message(chord, language: "zh-Hans") == Self.noModifierChinese, "\(chord.name)")
        }
    }

    @Test func anEditingKeyNamesItselfThenSuggestsControlWithALetterOrOptionSpace() {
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
        let oldEnglish = ["pick a letter", "Hold one of ⌘ ⌥ ⌃ ⇧", "⌥ with a letter types characters"]
        let oldChinese = ["请按住 ⌘ ⌥ ⌃ ⇧", "请换成字母", "⌥ 加字母会打出字符"]
        for (problem, chord) in Self.everyProblem {
            let english = problem.message(chord, language: "en")
            let chinese = problem.message(chord, language: "zh-Hans")
            for text in oldEnglish { #expect(!english.contains(text), "\(problem) in English: \(english)") }
            for text in oldChinese { #expect(!chinese.contains(text), "\(problem) in Chinese: \(chinese)") }
        }
    }

    static let noModifierTranslations: [String: String] = [
        "de": "Eine einzelne Taste wird zum Tippen gebraucht: Nimm ⌃ mit einem Buchstaben oder ⌥Leertaste.",
        "es": "Una tecla sola se necesita para escribir: usa ⌃ con una letra o ⌥Espacio.",
        "fr": "Une touche seule sert à saisir du texte\u{00A0}: utilisez ⌃ avec une lettre ou ⌥Espace.",
        "ja": "キー単独は文字入力に使います。⌃ と文字のキー、または ⌥スペースにしてください。",
        "ko": "키 하나만 누르는 것은 입력에 쓰입니다. ⌃와 글자 키, 또는 ⌥Space를 쓰세요.",
        "pt-BR": "Uma tecla sozinha é necessária para digitar: use ⌃ com uma letra ou ⌥Espaço.",
        "zh-Hant": "單按一個鍵是用來打字的：請改用 ⌃ 加字母，或 ⌥空白鍵。",
    ]

    static let editingTranslations: [String: String] = [
        "de": "%@ bewegt den Cursor oder bearbeitet Text: Nimm ⌃ mit einem Buchstaben oder ⌥Leertaste.",
        "es": "%@ mueve el cursor o edita el texto: usa ⌃ con una letra o ⌥Espacio.",
        "fr": "%@ déplace le curseur ou modifie le texte\u{00A0}: utilisez ⌃ avec une lettre ou ⌥Espace.",
        "ja": "%@ はカーソル移動やテキスト編集に使います。⌃ と文字のキー、または ⌥スペースにしてください。",
        "ko": "%@ 키는 커서 이동이나 텍스트 편집에 쓰입니다. ⌃와 글자 키, 또는 ⌥Space로 바꾸세요.",
        "pt-BR": "%@ move o cursor ou edita o texto: use ⌃ com uma letra ou ⌥Espaço.",
        "zh-Hant": "%@ 用來移動游標或編輯文字：請改用 ⌃ 加字母，或 ⌥空白鍵。",
    ]

    static func check(_ english: String, chinese: String, translations: [String: String]) throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings), "no live catalog entry \"\(english)\"")
        #expect(entry["comment"] as? String == chinese)
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        for (language, text) in translations {
            #expect(translated[language] == text, "\(language): \(translated[language] ?? "none")")
        }
    }

    @Test func theCatalogHoldsTheNoModifierTextInEveryLanguage() throws {
        try Self.check(Self.noModifierEnglish, chinese: Self.noModifierChinese, translations: Self.noModifierTranslations)
    }

    @Test func theCatalogHoldsTheEditingKeyTextInEveryLanguage() throws {
        try Self.check(Self.editingEnglish, chinese: Self.editingChinese, translations: Self.editingTranslations)
    }

    @Test func theOldTextsAreNoLongerLiveCatalogEntries() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let old = [
            "Hold one of ⌘ ⌥ ⌃ ⇧ with %@: a key alone is needed for typing.",
            "%@ moves or edits text: pick a letter, digit, symbol, Space or F-key.",
            "⌥ with a letter types characters (for example accents).",
        ]
        for english in old {
            #expect(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings) == nil, "\"\(english)\" is still live")
        }
    }
}
