import Foundation

public enum MagicKeyText {
    public static func cardNote(chord: KeyShortcut?, language: String) -> String {
        let t = InterfaceWords(language: language)
        guard chord != nil else { return t.tr("行首打它，打开命令。", "Typed at the start of a line, it opens the commands.") }
        return t.tr("在哪里按都能打开命令。", "Pressed anywhere, it opens the commands.")
    }

    public static func cardWarning(chord: KeyShortcut, takers: [MagicChordTaker], trigger: String?, language: String) -> String {
        let t = InterfaceWords(language: language)
        let shown = MagicChord.name(chord, language: language)
        let names = takers.map { takerName($0, language: language) }.joined(separator: t.chinese ? "、" : ", ")
        guard let trigger else {
            return t.tr("现在 \(shown) 到不了 AllInOneIME（\(names)），也没有字符能打开命令：请点「更换」，选一个字符或别的组合键。",
                        "Right now \(shown) doesn't reach AllInOneIME (\(names)), and no character opens the commands: click Change to pick a character or another key combination.")
        }
        return t.tr("现在 \(shown) 到不了 AllInOneIME（\(names)）。在行首打 \(trigger) 照样能打开命令。",
                    "Right now \(shown) doesn't reach AllInOneIME (\(names)). \(trigger) still opens the commands at the start of a line.")
    }

    public static func weekHint(chord: KeyShortcut, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("按 \(shown)，可以看到全部命令", "Press \(shown) to see every command")
    }

    public static func pinyinFooter(chord: KeyShortcut, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("空格 选词 · \(shown) 用命令", "Space picks · \(shown) for commands")
    }

    public static func customCommandsFooter(chord: KeyShortcut, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("保存后，在任意输入框按 \(shown) 再打名字就能用，和 improve 一样。",
                                                     "Once saved, press \(shown) in any text field and type its name, like improve.")
    }

    public static func commandsSummary(languages: String, chord: KeyShortcut, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("平时就是普通输入法：\(languages)。别的事，按 \(shown)，再打你想做的事。",
                                                     "A regular input method: \(languages). For everything else, press \(shown) and say what you want.")
    }

    public static func savedGuidance(chord: KeyShortcut, taker: MagicChordTaker, language: String) -> String {
        let t = InterfaceWords(language: language)
        let shown = MagicChord.name(chord, language: language)
        switch taker.kind {
        case let .app(bundleID):
            guard let path = hotkeyPaths[bundleID] else { break }
            return t.tr("已保存。\(taker.name) 放开后 \(shown) 就能用：在 \(taker.name) 里，\(path)。",
                        "Saved. \(shown) works once \(taker.name) lets go of it: in \(taker.name), \(path).")
        case .unknownApp:
            break
        case .system, .systemHotkey:
            return t.tr("已保存。在「系统设置 → 键盘 → 键盘快捷键」里关掉它，\(shown) 就能用。",
                        "Saved. Turn it off in System Settings → Keyboard → Keyboard Shortcuts, and \(shown) works.")
        }
        return t.tr("已保存。占用它的 App 放开后，\(shown) 就能用。", "Saved. \(shown) works once the app that takes it lets go of it.")
    }

    public static func turnOffFailed(chord: KeyShortcut, names: String, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("已保存，但没能关闭「\(names)」的 \(shown)：请在「系统设置 → 键盘 → 键盘快捷键」里关闭。",
                                                     "Saved, but \(names)'s \(shown) couldn't be turned off: turn it off in System Settings → Keyboard → Keyboard Shortcuts.")
    }

    private static let hotkeyPaths = [
        "com.raycast.macos": "Settings → General → Raycast Hotkey",
        "com.runningwithcrayons.Alfred": "Alfred Preferences → General → Alfred Hotkey",
    ]

    private static func takerName(_ taker: MagicChordTaker, language: String) -> String {
        let t = InterfaceWords(language: language)
        switch taker.kind {
        case .unknownApp: return t.tr("别的 App", "another app")
        case .system: return "macOS"
        case .systemHotkey, .app: return taker.name
        }
    }
}

extension UIText {
    public static var magicChord: KeyShortcut? {
        get {
            if let scoped = scopedInterface { return scoped.magicChord as? KeyShortcut }
            return magicChordState.withLock { $0 }
        }
        set {
            if let scoped = scopedInterface {
                scoped.magicChord = newValue
                return
            }
            magicChordState.withLock { $0 = newValue }
        }
    }

    private static let magicChordState = Locked<KeyShortcut?>(initialState: nil)
}
