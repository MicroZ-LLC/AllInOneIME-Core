import Foundation

public enum FnKeyAction: Equatable, Sendable {
    case nothing
    case changeInputSource
    case emojiAndSymbols
    case dictation
    case systemDefault
    case other(Int)

    public init(usageType: Int?) {
        switch usageType {
        case nil: self = .systemDefault
        case 0?: self = .nothing
        case 1?: self = .changeInputSource
        case 2?: self = .emojiAndSymbols
        case 3?: self = .dictation
        case let value?: self = .other(value)
        }
    }

    func name(_ t: InterfaceWords) -> String? {
        switch self {
        case .changeInputSource: return t.tr("更改输入法", "Change Input Source", key: "fnKey.changeInputSource")
        case .emojiAndSymbols: return t.tr("显示表情与符号", "Show Emoji & Symbols", key: "fnKey.emojiAndSymbols")
        case .dictation: return t.tr("开始听写", "Start Dictation", key: "fnKey.dictation")
        case .nothing, .systemDefault, .other: return nil
        }
    }

    public func voiceAdvice(in t: InterfaceWords = InterfaceWords(language: UIText.language)) -> String? {
        guard self != .nothing else { return nil }
        if self == .changeInputSource {
            return t.tr("macOS 按下 fn 键时还会「更改输入法」，按住 fn 说话时也可能触发它。请在 系统设置 → 键盘 里把按下 fn 键时的操作改成"
                            + "「不执行任何操作」。这样 fn（🌐）键就不再切换输入法，改用 ⌃空格 切换（键盘快捷键… → 输入法 →「选择上一个输入法」）。",
                        "macOS also does “Change Input Source” when fn is pressed, and holding fn to talk may set that off. In "
                            + "System Settings → Keyboard, set what pressing fn does to “Do Nothing”. The fn (🌐) key then no "
                            + "longer switches input sources: ⌃Space does (Keyboard Shortcuts… → Input Sources → “Select the "
                            + "previous input source”).")
        }
        guard let name = name(t) else {
            return t.tr("macOS 按下 fn 键时还会执行别的操作，按住 fn 说话时也可能触发它。请在 系统设置 → 键盘 里把按下 fn 键时的操作改成「不执行任何操作」。",
                        "macOS also acts when fn is pressed, and holding fn to talk may set that off. In System Settings → Keyboard, "
                            + "set what pressing fn does to “Do Nothing”.")
        }
        return t.tr("macOS 按下 fn 键时还会「\(name)」，按住 fn 说话时也可能触发它。请在 系统设置 → 键盘 里把按下 fn 键时的操作改成「不执行任何操作」。",
                    "macOS also does “\(name)” when fn is pressed, and holding fn to talk may set that off. In System Settings → "
                        + "Keyboard, set what pressing fn does to “Do Nothing”.")
    }
}
