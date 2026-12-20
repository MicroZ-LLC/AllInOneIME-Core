import Foundation

public struct MagicChordTaker: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case systemHotkey(ids: [Int])
        case system
        case app(bundleID: String)
        case unknownApp
    }

    public var kind: Kind
    public var name: String

    public init(kind: Kind, name: String) {
        self.kind = kind
        self.name = name
    }

    public var canTurnOff: Bool {
        if case .systemHotkey = kind { return true }
        return false
    }

    public func reason(_ chord: KeyShortcut?, modifier: Key.ModifierKind?, language: String) -> String {
        let t = InterfaceWords(language: language)
        let shown = chord.map { MagicChord.name($0, language: language) } ?? ""
        switch kind {
        case .systemHotkey:
            return t.tr("\(shown) 归 macOS 的「\(name)」使用，到不了输入法。", "\(shown) belongs to \(name) in macOS: it never reaches an input method.")
        case .system:
            return t.tr("\(shown) 是 macOS 的键盘快捷键，到不了输入法。", "\(shown) is a macOS keyboard shortcut: it never reaches an input method.")
        case .app:
            return t.tr("\(shown) 归 \(name) 使用，到不了输入法。", "\(shown) belongs to \(name): it never reaches an input method.")
        case .unknownApp:
            guard chord != nil else {
                let symbol = modifier.map { MagicChord.symbols(Modifiers.kind($0)) } ?? ""
                return t.tr("AllInOneIME 什么也没收到：如果你按了 \(symbol) 加一个键，就是别的 App 先拿走了这个组合。",
                            "Nothing reached AllInOneIME: if you pressed a key with \(symbol), another app takes that combination first.")
            }
            return t.tr("\(shown) 没有到 AllInOneIME：别的 App 先拿走了。", "\(shown) didn't reach AllInOneIME: another app takes it first.")
        }
    }
}

public enum MagicChordCheck: Equatable, Sendable {
    case free
    case refused(MagicChordProblem)
    case taken([MagicChordTaker])
}

public protocol MagicChordTakers: Sendable {
    func takers(of chord: KeyShortcut) -> [MagicChordTaker]
}
