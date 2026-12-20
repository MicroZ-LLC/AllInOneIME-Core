import Foundation

public enum MagicChordProblem: Equatable, Sendable {
    case notAKey, escape, noModifier, twoModifiers, editingKey, shiftTypes, pasteAnywhere, panelKey, menuShortcut, optionTypes, switchesApps, actionKey

    public func message(_ chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        let (name, key) = (MagicChord.name(chord, language: language), MagicChord.label(chord, language: language))
        switch self {
        case .notAKey:
            return t.tr("按住一个修饰键再按一个键，例如 ⌥空格。", "Hold one modifier and press one key, like ⌥Space.")
        case .escape:
            return t.tr("Esc 在每个面板里都用来交还按键，不能用来打开命令。",
                        "Esc gives the keys back in every panel, so it can't open the commands.")
        case .noModifier:
            return t.tr("请按住 ⌘ ⌥ ⌃ ⇧ 中的一个再按 \(key)：单按一个键是用来打字的。",
                        "Hold one of ⌘ ⌥ ⌃ ⇧ with \(key): a key alone is needed for typing.")
        case .twoModifiers:
            return t.tr("只用一个修饰键加一个键，例如 ⌥空格；\(name) 多了。",
                        "Use one modifier with one key, like ⌥Space; \(name) has more.")
        case .editingKey:
            return t.tr("\(name) 用来移动光标或编辑文字：请换成字母、数字、符号、空格或 F 键。",
                        "\(name) moves or edits text: pick a letter, digit, symbol, Space or F-key.")
        case .shiftTypes:
            return t.tr("\(name) 用来打字（大写字母、符号）：占用它就打不出来了。",
                        "\(name) types text (capitals, symbols): it would stop you typing it.")
        case .pasteAnywhere:
            return t.tr("\(name) 用来打开剪贴板历史（随处粘贴）。", "\(name) opens clipboard history (paste anywhere).")
        case .panelKey:
            return t.tr("\(name) 是 AllInOneIME 面板里用的键。", "\(name) is a key of AllInOneIME's panels.")
        case .menuShortcut:
            return t.tr("App 用 ⌘ 加字母作菜单快捷键，所以 \(name) 不能用来打开命令。",
                        "Apps use ⌘ with letters for their menu shortcuts, so \(name) can't open the commands.")
        case .optionTypes:
            return t.tr("⌥ 加字母会打出字符（例如重音符号）。", "⌥ with a letter types characters (for example accents).")
        case .switchesApps:
            return t.tr("\(name) 在 macOS 里用来切换 App，到不了输入法。",
                        "\(name) switches apps in macOS: it never reaches an input method.")
        case .actionKey:
            return t.tr("\(name) 是你的执行键（设置 →「更多设置」→「输入与按键」）。",
                        "\(name) is your action key (Settings → More Settings → Input and keys).")
        }
    }
}
