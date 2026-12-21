import Foundation

public enum MagicChordProblem: Equatable, Sendable {
    case notAKey, escape, noModifier, twoModifiers, editingKey, shiftTypes, pasteAnywhere, panelKey, menuShortcut, optionTypes, switchesApps, actionKey

    public func message(_ chord: KeyShortcut, language: String) -> String {
        message(chord, language: language, suggesting: nil)
    }

    public func message(_ chord: KeyShortcut, language: String, suggesting: KeyShortcut?) -> String {
        guard let suggesting else { return reason(chord, language: language) }
        let t = InterfaceWords(language: language)
        let hint = MagicChord.name(suggesting, language: language)
        return MagicKeyText.sentences([reason(chord, language: language), t.tr("试试 \(hint)。", "Try \(hint).")], language: language)
    }

    private func reason(_ chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        let name = MagicChord.name(chord, language: language)
        switch self {
        case .notAKey:
            return t.tr("要按住一个修饰键再按一个键。", "Hold one modifier and press one key.")
        case .escape:
            return t.tr("Esc 在面板里用来交还按键。", "Esc gives the keys back in panels.")
        case .noModifier:
            return t.tr("单个键不能用，要加修饰键。", "A single key can't be used: add a modifier.")
        case .twoModifiers:
            return t.tr("\(name) 的修饰键多了，只能用一个。", "\(name) has more than one modifier: use one.")
        case .editingKey:
            return editingReason(chord, name: name, language: language)
        case .shiftTypes, .optionTypes:
            return t.tr("\(name) 会打出字符。", "\(name) types a character.")
        case .pasteAnywhere:
            return t.tr("\(name) 用来打开剪贴板历史。", "\(name) opens clipboard history.")
        case .panelKey:
            return t.tr("\(name) 是 AllInOneIME 面板里的键。", "\(name) is a key in AllInOneIME panels.")
        case .menuShortcut:
            return t.tr("\(name) 是菜单快捷键。", "\(name) is a menu shortcut.")
        case .switchesApps:
            return t.tr("\(name) 用来切换 App。", "\(name) switches apps.")
        case .actionKey:
            return t.tr("\(name) 是你的执行键。", "\(name) is your action key.")
        }
    }

    private func editingReason(_ chord: KeyShortcut, name: String, language: String) -> String {
        let t = InterfaceWords(language: language)
        if chord.modifiers.intersection(KeyShortcut.kinds) == .control, MagicChord.letterUsages.contains(chord.usage) {
            return t.tr("\(name) 在文本框和终端里有用。", "\(name) is used in text fields and terminals.")
        }
        return t.tr("\(name) 是文本框的编辑键。", "\(name) is an editing key in text fields.")
    }
}
