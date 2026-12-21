import Foundation

public enum MagicKeyText {
    public static func cardLine(chord: KeyShortcut?, trigger: String, language: String) -> String {
        let t = InterfaceWords(language: language)
        guard let chord else { return t.tr("在行首输入 \(trigger)，打开命令面板。", "Type \(trigger) at line start to open the command panel.") }
        let shown = MagicChord.name(chord, language: language)
        return t.tr("在任意位置按 \(shown)，打开命令面板。", "Press \(shown) anywhere to open the command panel.")
    }

    public static func cardExample(language: String) -> String {
        InterfaceWords(language: language).tr("例如 ", "e.g. ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cardAlsoCharacter(trigger: String, language: String) -> String {
        InterfaceWords(language: language).tr("行首打 \(trigger) 也行", "\(trigger) at line start works too")
    }

    public static func cardTaken(chord: KeyShortcut, takers: [MagicChordTaker], language: String) -> String {
        MagicChordTaker.primary(takers).map { takenBy($0, chord: chord, language: language) } ?? ""
    }

    public static func takenReason(chord: KeyShortcut, takers: [MagicChordTaker], modifier: Key.ModifierKind?, language: String) -> String {
        MagicChordTaker.primary(takers)?.reason(chord, modifier: modifier, language: language) ?? ""
    }

    public static func cardTakenNext(trigger: String, language: String) -> String {
        InterfaceWords(language: language).tr("行首打 \(trigger) 仍可用。", "At line start, \(trigger) still works.")
    }

    public static func cardTakenOff(chord: KeyShortcut, takers: [MagicChordTaker], language: String) -> String {
        let t = InterfaceWords(language: language)
        let taker = MagicChordTaker.primary(takers) ?? MagicChordTaker(kind: .unknownApp, name: "")
        let name = takerName(taker, language: language)
        let shown = MagicChord.name(chord, language: language)
        return t.tr("\(chineseSpaced(name, leading: false, trailing: true))占用了 \(shown)，魔法键现在不能用。请点「更换」。",
                    "\(name) uses \(shown), so the magic key doesn't work. Click Change.")
    }

    public static func takenBy(_ taker: MagicChordTaker, chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        let name = takerName(taker, language: language)
        let shown = MagicChord.name(chord, language: language)
        return t.tr("\(chineseSpaced(name, leading: false, trailing: true))占用了 \(shown)。", "\(name) uses \(shown).")
    }

    public static func sentences(_ parts: [String], language: String) -> String {
        let compact = InterfaceLanguage.isChinese(language) || language == "ja" || language.hasPrefix("ja-")
        return parts.joined(separator: compact ? "" : " ")
    }

    static func chineseSpaced(_ name: String, leading: Bool, trailing: Bool) -> String {
        let before = leading && name.unicodeScalars.first.map(isAsciiWordScalar) == true ? " " : ""
        let after = trailing && name.unicodeScalars.last.map(isAsciiWordScalar) == true ? " " : ""
        return before + name + after
    }

    private static func isAsciiWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && CharacterSet.alphanumerics.contains(scalar)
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
        return InterfaceWords(language: language).tr("已保存，但\(chineseSpaced(names, leading: true, trailing: true))仍占用 \(shown)。",
                                                     "Saved, but \(names) still uses \(shown).")
    }

    private static let hotkeyPaths = [
        "com.raycast.macos": "Settings → General → Raycast Hotkey",
        "com.runningwithcrayons.Alfred": "Alfred Preferences → General → Alfred Hotkey",
    ]

    static func takerName(_ taker: MagicChordTaker, language: String) -> String {
        let t = InterfaceWords(language: language)
        switch taker.kind {
        case .unknownApp: return t.tr("别的 App", "Another app")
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
