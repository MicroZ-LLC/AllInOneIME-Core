import Foundation

public enum MagicKeyText {
    public static func cardLine(chord: KeyShortcut?, trigger: String, language: String,
                                terms: PlatformTerms = Platform.current.terms) -> String {
        let t = InterfaceWords(language: language)
        guard let chord else { return t.tr("在行首输入 \(trigger)，打开命令面板。", "Type \(trigger) at line start to open the command panel.") }
        let shown = MagicChord.name(chord, language: language, terms: terms)
        return t.tr("在任意位置按 \(shown)，打开命令面板。", "Press \(shown) anywhere to open the command panel.")
    }

    static func symbolHelp(chord: KeyShortcut?, language: String, terms: PlatformTerms = Platform.current.terms) -> String {
        let help = InterfaceWords(language: language).tr("输入一个符号，例如 @ 或 ~。打在行首打开命令列表。",
                                                         "Type one symbol, such as @ or ~, to open commands at the start of a line.")
        guard let chord else { return help }
        return sentences([cardLine(chord: chord, trigger: "", language: language, terms: terms), help], language: language)
    }

    public static func cardExample(language: String) -> String {
        InterfaceWords(language: language).tr("例如 ", "e.g. ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func nothingArrived(language: String) -> String {
        InterfaceWords(language: language).tr("没有收到这个组合键。可能被 macOS 或别的 App 占用了。",
                                              "That key combination didn't arrive. macOS or another app may use it.")
    }

    public static func takenReason(chord: KeyShortcut, takers: [MagicChordTaker], language: String) -> String {
        MagicChordTaker.primary(takers)?.reason(chord, language: language) ?? ""
    }

    public static func cardTakenOff(chord: KeyShortcut, takers: [MagicChordTaker], language: String) -> String {
        let t = InterfaceWords(language: language)
        let taker = MagicChordTaker.primary(takers) ?? MagicChordTaker(kind: .unknownApp, name: "")
        let name = takerName(taker, language: language)
        let shown = MagicChord.name(chord, language: language)
        let spaced = chineseSpaced(name, leading: false, trailing: true)
        return t.tr("\(spaced)占用了 \(shown)，魔法键现在不能用。请点「更换」。",
                    "\(t.chinese ? spaced : name) uses \(shown), so the magic key doesn't work. Click Change.")
    }

    public static func takenBy(_ taker: MagicChordTaker, chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        let name = takerName(taker, language: language)
        let shown = MagicChord.name(chord, language: language)
        let spaced = chineseSpaced(name, leading: false, trailing: true)
        return t.tr("\(spaced)占用了 \(shown)。", "\(t.chinese ? spaced : name) uses \(shown).")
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

    public static func customCommandsFooter(chord: KeyShortcut, language: String, terms: PlatformTerms = Platform.current.terms) -> String {
        let shown = MagicChord.name(chord, language: language, terms: terms)
        return InterfaceWords(language: language).tr("保存后，在任意输入框按 \(shown) 再打名字就能用，和 improve 一样。",
                                                     "Once saved, press \(shown) in any text field and type its name, like improve.")
    }

    public static func aiCommandsHelp(chord: KeyShortcut, language: String, terms: PlatformTerms = Platform.current.terms) -> String {
        let shown = MagicChord.name(chord, language: language, terms: terms)
        return InterfaceWords(language: language).tr("按 \(shown) 再打名字使用。预设的也可以改名字和提示词，移除后还能加回来。",
                                                     "Press \(shown) and type the name to use one. The presets can be renamed and edited too, and added back once removed.")
    }

    public static func commandsSummary(languages: String, chord: KeyShortcut, language: String) -> String {
        let shown = MagicChord.name(chord, language: language)
        return InterfaceWords(language: language).tr("平时就是普通输入法：\(languages)。别的事，按 \(shown)，再打你想做的事。",
                                                     "A regular input method: \(languages). For everything else, press \(shown) and say what you want.")
    }

    public static func turnOffFailed(chord: KeyShortcut, names: String, language: String) -> String {
        let t = InterfaceWords(language: language)
        let shown = MagicChord.name(chord, language: language)
        let spaced = chineseSpaced(names, leading: false, trailing: true)
        return t.tr("已保存。\(spaced)仍在用 \(shown)，请在系统设置里关掉它。",
                    "Saved. \(t.chinese ? spaced : names) still uses \(shown); turn it off in System Settings.")
    }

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
            if let told = scopedMagicChord { return told.chord }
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

    struct ScopedMagicChord: Sendable {
        var chord: KeyShortcut?
    }

    @TaskLocal static var scopedMagicChord: ScopedMagicChord?

    static func withMagicKey<Result>(of config: Config, _ body: () throws -> Result) rethrows -> Result {
        try $scopedCommandTrigger.withValue(config.commandTrigger) {
            try $scopedMagicChord.withValue(ScopedMagicChord(chord: config.magicChord), operation: body)
        }
    }
}
