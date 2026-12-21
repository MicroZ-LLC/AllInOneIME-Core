import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordRulesAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let table: [(KeyShortcut, MagicChordProblem?)] = [
        (shortcut(0x31, [], "Space"), .noModifier),
        (shortcut(0x26, [], "J"), .noModifier),
        (shortcut(0x31, [.option, .command], "⌥⌘Space"), .twoModifiers),
        (shortcut(0x31, [.control, .option], "⌃⌥Space"), .twoModifiers),
        (shortcut(0x35, .option, "⌥⎋"), .escape),
        (shortcut(0x35, [], "⎋"), .escape),
        (shortcut(0x24, .option, "⌥⏎"), .editingKey),
        (shortcut(0x24, .command, "⌘⏎"), .editingKey),
        (shortcut(0x30, .control, "⌃⇥"), .editingKey),
        (shortcut(0x30, .command, "⌘⇥"), .switchesApps),
        (shortcut(0x30, .option, "⌥⇥"), .editingKey),
        (shortcut(0x7B, .option, "⌥←"), .editingKey),
        (shortcut(0x7C, .command, "⌘→"), .editingKey),
        (shortcut(0x33, .option, "⌥⌫"), .editingKey),
        (shortcut(0x75, .control, "⌃⌦"), .editingKey),
        (shortcut(0x73, .option, "⌥↖"), .editingKey),
        (shortcut(0x00, .shift, "⇧A"), .shiftTypes),
        (shortcut(0x12, .shift, "⇧1"), .shiftTypes),
        (shortcut(0x31, .shift, "⇧Space"), .shiftTypes),
        (shortcut(0x2C, .shift, "⇧/"), .shiftTypes),
        (shortcut(0x09, .control, "⌃V"), .pasteAnywhere),
        (shortcut(0x00, .control, "⌃A"), .editingKey),
        (shortcut(0x0E, .control, "⌃E"), .editingKey),
        (shortcut(0x28, .control, "⌃K"), .editingKey),
        (shortcut(0x12, .option, "⌥1"), .optionTypes),
        (shortcut(0x1D, .option, "⌥0"), .optionTypes),
        (shortcut(0x19, .option, "⌥9"), .optionTypes),
        (shortcut(0x53, .option, "⌥1"), .optionTypes),
        (shortcut(0x52, .option, "⌥0"), .optionTypes),
        (shortcut(0x0E, .option, "⌥E"), .optionTypes),
        (shortcut(0x0F, .command, "⌘R"), .panelKey),
        (shortcut(0x0C, .command, "⌘Q"), .menuShortcut),
        (shortcut(0x0D, .command, "⌘W"), .menuShortcut),
        (shortcut(0x08, .command, "⌘C"), .menuShortcut),
        (shortcut(0x09, .command, "⌘V"), .menuShortcut),
        (shortcut(0x07, .command, "⌘X"), .menuShortcut),
        (shortcut(0x06, .command, "⌘Z"), .menuShortcut),
        (shortcut(0x00, .command, "⌘A"), .menuShortcut),
        (shortcut(0x26, .command, "⌘J"), .menuShortcut),
        (shortcut(0x28, .command, "⌘K"), .menuShortcut),
        (shortcut(0x12, .command, "⌘1"), .menuShortcut),
        (shortcut(0x2C, .command, "⌘/"), .menuShortcut),
        (shortcut(0x29, .command, "⌘;"), .menuShortcut),
        (shortcut(0x2B, .command, "⌘,"), .menuShortcut),
        (shortcut(0x2F, .command, "⌘."), .menuShortcut),
        (shortcut(0x53, .command, "⌘1"), .menuShortcut),
        (shortcut(0x31, .command, "⌘Space"), nil),
        (shortcut(0x32, .command, "⌘`"), nil),
        (KeyShortcut(keyCode: 0x26, usage: 0, modifiers: .option, name: "⌥J"), .notAKey),
        (shortcut(0x3A, .option, "⌥"), .notAKey),
        (shortcut(0x31, .option, "⌥Space"), nil),
        (shortcut(0x31, .control, "⌃Space"), nil),
        (shortcut(0x32, .control, "⌃`"), nil),
        (shortcut(0x26, .control, "⌃J"), .editingKey),
        (shortcut(0x08, .control, "⌃C"), .editingKey),
        (shortcut(0x06, .control, "⌃Z"), .editingKey),
        (shortcut(0x12, .control, "⌃1"), nil),
        (shortcut(0x60, .control, "⌃F5"), nil),
        (shortcut(0x60, .option, "⌥F5"), nil),
        (shortcut(0x60, .shift, "⇧F5"), nil),
        (shortcut(0x61, .command, "⌘F6"), nil),
    ]

    @Test func eachRuleAndItsReason() {
        for (chord, expected) in Self.table {
            let problem = MagicChord.problem(chord, actionKey: .enter)
            #expect(problem == expected, "\(chord.name): \(String(describing: problem)), wanted \(String(describing: expected))")
        }
    }

    @Test func underWindowsRolesControlIsThePrimaryModifier() {
        let controlJ = Self.shortcut(0x26, .control, "⌃J")
        let commandJ = Self.shortcut(0x26, .command, "⌘J")
        #expect(MagicChord.problem(controlJ, actionKey: nil, roles: .windows) == .menuShortcut)
        #expect(MagicChord.problem(commandJ, actionKey: nil, roles: .windows) != .menuShortcut)
        #expect(MagicChord.problem(controlJ, actionKey: nil) == .editingKey)
        #expect(MagicChord.problem(commandJ, actionKey: nil) == .menuShortcut)
        #expect(MagicChord.problem(Self.shortcut(0x30, .command, "⌘⇥"), actionKey: nil, roles: .mac) == .switchesApps)
    }

    @Test func theActionKeyIsRefused() {
        #expect(MagicChord.problem(Self.optionSpace, actionKey: .optionSpace) == .actionKey)
        let control = Self.shortcut(0x32, .control, "⌃`")
        #expect(MagicChord.problem(control, actionKey: .shortcut(control)) == .actionKey)
        #expect(MagicChord.problem(control, actionKey: .enter) == nil)
        #expect(MagicChord.problem(Self.optionSpace, actionKey: nil) == nil)
        #expect(MagicChord.problem(control, actionKey: nil) == nil)
    }

    @Test func namesInEnglishAndChinese() {
        #expect(MagicChord.keys(Self.optionSpace, language: "en") == ["⌥", "␣"])
        #expect(MagicChord.name(Self.optionSpace, language: "en") == "⌥␣")
        #expect(MagicChord.keys(Self.optionSpace, language: "zh-Hans") == ["⌥", "␣"])
        #expect(MagicChord.name(Self.optionSpace, language: "zh-Hans") == "⌥␣")
        #expect(MagicChord.name(Self.shortcut(0x32, .control, "⌃`"), language: "en") == "⌃`")
        #expect(MagicChord.name(Self.shortcut(0x60, .option, "⌥F5"), language: "en") == "⌥F5")
        let command = MagicChord.recorded(keyCode: 0x26, usage: MacKeyCodes.usage(0x26), modifiers: .command, characters: "j")
        #expect(MagicChord.name(command, language: "en") == "⌘J")
        let recorded = MagicChord.recorded(keyCode: 0x31, usage: 0x2C, modifiers: .option, characters: "\u{00A0}")
        #expect(recorded == Self.optionSpace)
        #expect(recorded.name == "⌥Space" && recorded.usage == 0x2C && recorded.modifiers == .option)
        #expect(MagicChord.recommended == Self.optionSpace)
        #expect(MagicChord.recommended.usage == 0x2C && MagicChord.recommended.keyCode == 0x31)
    }

    static let messages: [(chord: KeyShortcut, problem: MagicChordProblem, en: String, zh: String)] = [
        (shortcut(0x3A, .option, "⌥"), .notAKey, "Hold one modifier and press one key.", "要按住一个修饰键再按一个键。"),
        (shortcut(0x35, .option, "⌥⎋"), .escape, "Esc gives the keys back in panels.", "Esc 在面板里用来交还按键。"),
        (shortcut(0x31, [], "Space"), .noModifier, "A single key can't be used: add a modifier.", "单个键不能用，要加修饰键。"),
        (shortcut(0x31, [.option, .command], "⌥⌘Space"), .twoModifiers,
         "⌥⌘␣ has more than one modifier: use one.", "⌥⌘␣ 的修饰键多了，只能用一个。"),
        (shortcut(0x7B, .option, "⌥←"), .editingKey, "⌥← is an editing key in text fields.", "⌥← 是文本框的编辑键。"),
        (shortcut(0x00, .shift, "⇧A"), .shiftTypes, "⇧A types a character.", "⇧A 会打出字符。"),
        (shortcut(0x09, .control, "⌃V"), .pasteAnywhere, "⌃V opens clipboard history.", "⌃V 用来打开剪贴板历史。"),
        (shortcut(0x0F, .command, "⌘R"), .panelKey, "⌘R is a key in AllInOneIME panels.", "⌘R 是 AllInOneIME 面板里的键。"),
        (shortcut(0x12, .option, "⌥1"), .optionTypes, "⌥1 types a character.", "⌥1 会打出字符。"),
        (shortcut(0x26, .command, "⌘J"), .menuShortcut, "⌘J is a menu shortcut.", "⌘J 是菜单快捷键。"),
        (shortcut(0x00, .control, "⌃A"), .editingKey, "⌃A is used in text fields and terminals.", "⌃A 在文本框和终端里有用。"),
        (shortcut(0x30, .command, "⌘⇥"), .switchesApps, "⌘⇥ switches apps.", "⌘⇥ 用来切换 App。"),
        (shortcut(0x31, .option, "⌥Space"), .actionKey, "⌥␣ is your action key.", "⌥␣ 是你的执行键。"),
    ]

    @Test func messagesInEnglishAndChinese() {
        for entry in Self.messages {
            #expect(entry.problem.message(entry.chord, language: "en") == entry.en, "\(entry.problem) in English")
            #expect(entry.problem.message(entry.chord, language: "zh-Hans") == entry.zh, "\(entry.problem) in Chinese")
        }
    }

    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")

    @Test func theCheckGoesStaticFirstThenTakers() {
        let shiftA = Self.shortcut(0x00, .shift, "⇧A")
        #expect(MagicChord.check(shiftA, actionKey: .enter, takers: [Self.raycast]) == .refused(.shiftTypes))
        #expect(MagicChord.check(Self.optionSpace, actionKey: .enter, takers: []) == .free)
        #expect(MagicChord.check(Self.optionSpace, actionKey: .enter, takers: [Self.raycast]) == .taken([Self.raycast]))
        #expect(MagicChord.check(Self.optionSpace, actionKey: .optionSpace, takers: []) == .refused(.actionKey))
        #expect(Self.spotlight.canTurnOff)
        #expect(!Self.raycast.canTurnOff)
        #expect(!MagicChordTaker(kind: .system, name: "").canTurnOff)
        #expect(!MagicChordTaker(kind: .unknownApp, name: "").canTurnOff)
    }

    @Test func takerReasonsInEnglishAndChinese() {
        let spotlight = Self.spotlight.reason(Self.commandSpace, modifier: nil, language: "en")
        #expect(spotlight == "Spotlight uses ⌘␣. Use anyway turns that Spotlight shortcut off.", "\(spotlight)")
        let raycast = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(raycast == "Raycast uses ⌥␣. Change it in Raycast, or pick another.", "\(raycast)")
        let raycastZh = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "zh-Hans")
        #expect(raycastZh == "Raycast 占用了 ⌥␣。请在 Raycast 里改掉它，或换一个。", "\(raycastZh)")
        let system = MagicChordTaker(kind: .system, name: "").reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(system == "macOS uses ⌥␣. Pick another.", "\(system)")
        let unknown = MagicChordTaker(kind: .unknownApp, name: "")
        let known = unknown.reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(known == "Another app uses ⌥␣. Pick another.", "\(known)")
        let nothing = unknown.reason(nil, modifier: .option, language: "en")
        #expect(nothing == "Nothing reached AllInOneIME: if you pressed a key with ⌥, another app takes that combination first.",
                "\(nothing)")
        let nothingZh = unknown.reason(nil, modifier: .option, language: "zh-Hans")
        #expect(nothingZh == "AllInOneIME 什么也没收到：如果你按了 ⌥ 加一个键，就是别的 App 先拿走了这个组合。", "\(nothingZh)")
    }
}
