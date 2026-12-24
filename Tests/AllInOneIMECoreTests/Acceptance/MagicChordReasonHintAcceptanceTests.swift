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
        (shortcut(0x00, .control, "⌃A"), .editingKey, "⌃A edits text and controls terminals.", "⌃A 是文本编辑和终端的快捷键。"),
        (shortcut(0x06, .control, "⌃Z"), .editingKey, "⌃Z edits text and controls terminals.", "⌃Z 是文本编辑和终端的快捷键。"),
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
        }
    }

    @Test func theReasonsOfOtherLanguagesAreTheCatalogsAlone() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys.union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
        let optionE = Self.shortcut(0x0E, .option, "⌥E")
        let expected: [String: String] = [
            "de": "⌥E tippt ein Zeichen.",
            "ja": "⌥E は文字を入力します。",
            "zh-Hant": "⌥E 會打出字元。",
            "fr": "⌥E tape un caractère.",
            "es": "⌥E escribe un carácter.",
            "ko": "⌥E 키는 문자를 입력합니다.",
            "pt-BR": "⌥E digita um caractere.",
        ]
        for (language, text) in expected.sorted(by: { $0.key < $1.key }) {
            #expect(MagicChordProblem.optionTypes.message(optionE, language: language) == text, "\(language)")
        }
    }

    @Test func theFrenchColonKeepsItsNoBreakSpaceInAReason() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys, in: ["fr"])
        let text = MagicChordProblem.noModifier.message(Self.shortcut(0x26, [], "J"), language: "fr")
        #expect(text == "Une touche seule ne suffit pas\u{00A0}: ajoutez un modificateur.", "\(text)")
    }
}
