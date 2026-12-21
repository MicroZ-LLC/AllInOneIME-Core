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
        (shortcut(0x26, .control, "⌃J"), nil),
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
        #expect(MagicChord.problem(controlJ, actionKey: nil) == nil)
        #expect(MagicChord.problem(commandJ, actionKey: nil) == .menuShortcut)
        #expect(MagicChord.problem(Self.shortcut(0x30, .command, "⌘⇥"), actionKey: nil, roles: .mac) == .switchesApps)
    }

    @Test func theActionKeyIsRefused() {
        #expect(MagicChord.problem(Self.optionSpace, actionKey: .optionSpace) == .actionKey)
        let control = Self.shortcut(0x26, .control, "⌃J")
        #expect(MagicChord.problem(control, actionKey: .shortcut(control)) == .actionKey)
        #expect(MagicChord.problem(control, actionKey: .enter) == nil)
        #expect(MagicChord.problem(Self.optionSpace, actionKey: nil) == nil)
        #expect(MagicChord.problem(control, actionKey: nil) == nil)
    }

    @Test func namesInEnglishAndChinese() {
        #expect(MagicChord.keys(Self.optionSpace, language: "en") == ["⌥", "Space"])
        #expect(MagicChord.name(Self.optionSpace, language: "en") == "⌥Space")
        #expect(MagicChord.keys(Self.optionSpace, language: "zh-Hans") == ["⌥", "空格"])
        #expect(MagicChord.name(Self.optionSpace, language: "zh-Hans") == "⌥空格")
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
        (shortcut(0x3A, .option, "⌥"), .notAKey, "Hold one modifier and press one key, like ⌥Space.",
         "按住一个修饰键再按一个键，例如 ⌥空格。"),
        (shortcut(0x35, .option, "⌥⎋"), .escape, "Esc gives the keys back in every panel, so it can't open the commands.",
         "Esc 在每个面板里都用来交还按键，不能用来打开命令。"),
        (shortcut(0x31, [], "Space"), .noModifier, "A key alone is needed for typing: use ⌥Space.",
         "单按一个键是用来打字的：请用 ⌥空格。"),
        (shortcut(0x31, [.option, .command], "⌥⌘Space"), .twoModifiers,
         "Use one modifier with one key, like ⌥Space; ⌥⌘Space has more.", "只用一个修饰键加一个键，例如 ⌥空格；⌥⌘空格 多了。"),
        (shortcut(0x7B, .option, "⌥←"), .editingKey, "⌥← moves or edits text: use ⌥Space.",
         "⌥← 用来移动光标或编辑文字：请用 ⌥空格。"),
        (shortcut(0x00, .shift, "⇧A"), .shiftTypes, "⇧A types text (capitals, symbols): it would stop you typing it.",
         "⇧A 用来打字（大写字母、符号）：占用它就打不出来了。"),
        (shortcut(0x09, .control, "⌃V"), .pasteAnywhere, "⌃V opens clipboard history (paste anywhere).",
         "⌃V 用来打开剪贴板历史（随处粘贴）。"),
        (shortcut(0x0F, .command, "⌘R"), .panelKey, "⌘R is a key of AllInOneIME's panels.", "⌘R 是 AllInOneIME 面板里用的键。"),
        (shortcut(0x12, .option, "⌥1"), .optionTypes,
         "⌥ with a letter, digit or symbol types characters (for example accents).", "⌥ 加字母、数字或符号会打出字符（例如重音符号）。"),
        (shortcut(0x26, .command, "⌘J"), .menuShortcut,
         "Apps use ⌘ with a letter, digit or symbol for their menu shortcuts, so ⌘J can't open the commands.",
         "App 用 ⌘ 加字母、数字或符号作菜单快捷键，所以 ⌘J 不能用来打开命令。"),
        (shortcut(0x00, .control, "⌃A"), .editingKey, "⌃A moves or edits text: use ⌥Space.",
         "⌃A 用来移动光标或编辑文字：请用 ⌥空格。"),
        (shortcut(0x30, .command, "⌘⇥"), .switchesApps, "⌘⇥ switches apps in macOS: it never reaches an input method.",
         "⌘⇥ 在 macOS 里用来切换 App，到不了输入法。"),
        (shortcut(0x31, .option, "⌥Space"), .actionKey, "⌥Space is your action key (Settings → More Settings → Input and keys).",
         "⌥空格 是你的执行键（设置 →「更多设置」→「输入与按键」）。"),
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
        #expect(spotlight == "⌘Space belongs to Spotlight in macOS: it never reaches an input method.", "\(spotlight)")
        let spotlightZh = Self.spotlight.reason(Self.commandSpace, modifier: nil, language: "zh-Hans")
        #expect(spotlightZh == "⌘空格 归 macOS 的「Spotlight」使用，到不了输入法。", "\(spotlightZh)")
        let raycast = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(raycast == "⌥Space belongs to Raycast: it never reaches an input method.", "\(raycast)")
        let raycastZh = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "zh-Hans")
        #expect(raycastZh == "⌥空格 归 Raycast 使用，到不了输入法。", "\(raycastZh)")
        let system = MagicChordTaker(kind: .system, name: "").reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(system == "⌥Space is a macOS keyboard shortcut: it never reaches an input method.", "\(system)")
        let systemZh = MagicChordTaker(kind: .system, name: "").reason(Self.optionSpace, modifier: nil, language: "zh-Hans")
        #expect(systemZh == "⌥空格 是 macOS 的键盘快捷键，到不了输入法。", "\(systemZh)")
        let unknown = MagicChordTaker(kind: .unknownApp, name: "")
        let known = unknown.reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(known == "⌥Space didn't reach AllInOneIME: another app takes it first.", "\(known)")
        let knownZh = unknown.reason(Self.optionSpace, modifier: nil, language: "zh-Hans")
        #expect(knownZh == "⌥空格 没有到 AllInOneIME：别的 App 先拿走了。", "\(knownZh)")
        let nothing = unknown.reason(nil, modifier: .option, language: "en")
        #expect(nothing == "Nothing reached AllInOneIME: if you pressed a key with ⌥, another app takes that combination first.",
                "\(nothing)")
        let nothingZh = unknown.reason(nil, modifier: .option, language: "zh-Hans")
        #expect(nothingZh == "AllInOneIME 什么也没收到：如果你按了 ⌥ 加一个键，就是别的 App 先拿走了这个组合。", "\(nothingZh)")
    }
}
