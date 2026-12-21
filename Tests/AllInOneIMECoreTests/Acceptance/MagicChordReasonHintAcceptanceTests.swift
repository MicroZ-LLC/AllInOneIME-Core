import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordReasonHintAcceptanceTests {
    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let cases: [(chord: KeyShortcut, problem: MagicChordProblem, en: String, zh: String)] = [
        (shortcut(0x3A, .option, "⌥"), .notAKey, "Hold one modifier and press one key.", "要按住一个修饰键再按一个键。"),
        (shortcut(0x35, .option, "⌥⎋"), .escape, "Esc gives the keys back in panels.", "Esc 在面板里用来交还按键。"),
        (shortcut(0x26, [], "J"), .noModifier, "A single key can't be used: add a modifier.", "单个键不能用，要加修饰键。"),
        (shortcut(0x31, [.option, .command], "⌥⌘Space"), .twoModifiers,
         "⌥⌘␣ has more than one modifier: use one.", "⌥⌘␣ 的修饰键多了，只能用一个。"),
        (shortcut(0x0E, [.control, .option], "⌃⌥E"), .twoModifiers,
         "⌃⌥E has more than one modifier: use one.", "⌃⌥E 的修饰键多了，只能用一个。"),
        (shortcut(0x00, .control, "⌃A"), .editingKey, "⌃A is used in text fields and terminals.", "⌃A 在文本框和终端里有用。"),
        (shortcut(0x06, .control, "⌃Z"), .editingKey, "⌃Z is used in text fields and terminals.", "⌃Z 在文本框和终端里有用。"),
        (shortcut(0x7B, .option, "⌥←"), .editingKey, "⌥← is an editing key in text fields.", "⌥← 是文本框的编辑键。"),
        (shortcut(0x33, .command, "⌘⌫"), .editingKey, "⌘⌫ is an editing key in text fields.", "⌘⌫ 是文本框的编辑键。"),
        (shortcut(0x30, .option, "⌥⇥"), .editingKey, "⌥⇥ is an editing key in text fields.", "⌥⇥ 是文本框的编辑键。"),
        (shortcut(0x24, .control, "⌃⏎"), .editingKey, "⌃⏎ is an editing key in text fields.", "⌃⏎ 是文本框的编辑键。"),
        (shortcut(0x00, .shift, "⇧A"), .shiftTypes, "⇧A types a character.", "⇧A 会打出字符。"),
        (shortcut(0x31, .shift, "⇧Space"), .shiftTypes, "⇧␣ types a character.", "⇧␣ 会打出字符。"),
        (shortcut(0x0E, .option, "⌥E"), .optionTypes, "⌥E types a character.", "⌥E 会打出字符。"),
        (shortcut(0x09, .control, "⌃V"), .pasteAnywhere, "⌃V opens clipboard history.", "⌃V 用来打开剪贴板历史。"),
        (shortcut(0x0F, .command, "⌘R"), .panelKey, "⌘R is a key in AllInOneIME panels.", "⌘R 是 AllInOneIME 面板里的键。"),
        (shortcut(0x26, .command, "⌘J"), .menuShortcut, "⌘J is a menu shortcut.", "⌘J 是菜单快捷键。"),
        (shortcut(0x30, .command, "⌘⇥"), .switchesApps, "⌘⇥ switches apps.", "⌘⇥ 用来切换 App。"),
        (shortcut(0x31, .option, "⌥Space"), .actionKey, "⌥␣ is your action key.", "⌥␣ 是你的执行键。"),
    ]

    @Test func theProblemsAreWhatTheMessagesSay() {
        for entry in Self.cases {
            let problem = MagicChord.problem(entry.chord, actionKey: .optionSpace)
            #expect(problem == entry.problem, "\(entry.chord.name): \(String(describing: problem))")
        }
    }

    @Test func eachReasonIsOneShortLineNamingTheChord() {
        for entry in Self.cases {
            #expect(entry.problem.message(entry.chord, language: "en") == entry.en, "\(entry.problem) \(entry.chord.name) en")
            #expect(entry.problem.message(entry.chord, language: "zh-Hans") == entry.zh, "\(entry.problem) \(entry.chord.name) zh")
            #expect(entry.problem.message(entry.chord, language: "en", suggesting: nil) == entry.en, "\(entry.problem) nil hint en")
            #expect(entry.problem.message(entry.chord, language: "zh-Hans", suggesting: nil) == entry.zh, "\(entry.problem) nil hint zh")
        }
    }

    @Test func theHintComesAfterTheReasonWithTheSentenceRule() {
        for entry in Self.cases {
            let english = entry.problem.message(entry.chord, language: "en", suggesting: MagicChord.recommended)
            let chinese = entry.problem.message(entry.chord, language: "zh-Hans", suggesting: MagicChord.recommended)
            #expect(english == entry.en + " Try ⌥␣.", "\(entry.problem) \(entry.chord.name): \(english)")
            #expect(chinese == entry.zh + "试试 ⌥␣。", "\(entry.problem) \(entry.chord.name): \(chinese)")
        }
    }

    @Test func theHintNamesTheSuggestedChordWhateverItIs() {
        let other = Self.shortcut(0x60, .option, "⌥F5")
        let chord = Self.shortcut(0x26, .command, "⌘J")
        #expect(MagicChordProblem.menuShortcut.message(chord, language: "en", suggesting: other) == "⌘J is a menu shortcut. Try ⌥F5.")
        #expect(MagicChordProblem.menuShortcut.message(chord, language: "zh-Hans", suggesting: other) == "⌘J 是菜单快捷键。试试 ⌥F5。")
    }

    @Test func theSpecExamplesReadAsWritten() {
        let optionE = Self.shortcut(0x0E, .option, "⌥E")
        let commandJ = Self.shortcut(0x26, .command, "⌘J")
        let controlA = Self.shortcut(0x00, .control, "⌃A")
        let hint = MagicChord.recommended
        #expect(MagicChordProblem.optionTypes.message(optionE, language: "zh-Hans", suggesting: hint) == "⌥E 会打出字符。试试 ⌥␣。")
        #expect(MagicChordProblem.menuShortcut.message(commandJ, language: "zh-Hans", suggesting: hint) == "⌘J 是菜单快捷键。试试 ⌥␣。")
        #expect(MagicChordProblem.editingKey.message(controlA, language: "zh-Hans", suggesting: hint) == "⌃A 在文本框和终端里有用。试试 ⌥␣。")
        #expect(MagicChordProblem.optionTypes.message(optionE, language: "en", suggesting: hint) == "⌥E types a character. Try ⌥␣.")
        #expect(MagicChordProblem.menuShortcut.message(commandJ, language: "en") == "⌘J is a menu shortcut.")
        #expect(MagicChordProblem.noModifier.message(Self.shortcut(0x26, [], "J"), language: "zh-Hans", suggesting: hint)
                == "单个键不能用，要加修饰键。试试 ⌥␣。")
    }

    @Test func theReasonsOfOtherLanguagesAreTheCatalogsAndTheHintFollowsThem() {
        CatalogLookupForTests.serve(Set(MagicKeyRoundSevenCatalogData.rows.map(\.key)).union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
        let optionE = Self.shortcut(0x0E, .option, "⌥E")
        let hint = MagicChord.recommended
        let expected: [String: String] = [
            "de": "⌥E tippt ein Zeichen. Probier ⌥␣.",
            "ja": "⌥E は文字を入力します。⌥␣ を試してください。",
            "zh-Hant": "⌥E 會打出字元。試試 ⌥␣。",
            "fr": "⌥E tape un caractère. Essayez ⌥␣.",
            "es": "⌥E escribe un carácter. Prueba ⌥␣.",
            "ko": "⌥E 키는 문자를 입력합니다. ⌥␣ 키를 써 보세요.",
            "pt-BR": "⌥E digita um caractere. Experimente ⌥␣.",
        ]
        for (language, text) in expected.sorted(by: { $0.key < $1.key }) {
            #expect(MagicChordProblem.optionTypes.message(optionE, language: language, suggesting: hint) == text, "\(language)")
        }
    }

    @Test func theFrenchColonKeepsItsNoBreakSpaceInAComposedReason() {
        CatalogLookupForTests.serve(Set(MagicKeyRoundSevenCatalogData.rows.map(\.key)), in: ["fr"])
        let text = MagicChordProblem.noModifier.message(Self.shortcut(0x26, [], "J"), language: "fr", suggesting: MagicChord.recommended)
        #expect(text == "Une touche seule ne convient pas\u{00A0}: ajoutez une touche de modification. Essayez ⌥␣.", "\(text)")
    }
}
