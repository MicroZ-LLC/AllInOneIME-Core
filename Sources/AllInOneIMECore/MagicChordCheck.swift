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
        guard let chord else {
            let symbol = modifier.map { MagicChord.symbols(Modifiers.kind($0)) } ?? ""
            return t.tr("AllInOneIME 什么也没收到：如果你按了 \(symbol) 加一个键，就是别的 App 先拿走了这个组合。",
                        "Nothing reached AllInOneIME: if you pressed a key with \(symbol), another app takes that combination first.")
        }
        return MagicKeyText.sentences([MagicKeyText.takenBy(self, chord: chord, language: language), next(language: language)], language: language)
    }

    private func next(language: String) -> String {
        let t = InterfaceWords(language: language)
        switch kind {
        case .systemHotkey:
            return t.tr("选「仍然使用」会关掉\(MagicKeyText.chineseSpaced(name, leading: true, trailing: true))的这个快捷键。",
                        "Use anyway turns that \(name) shortcut off.")
        case .app:
            return t.tr("请在 \(name) 里改掉它，或换一个。", "Change it in \(name), or pick another.")
        case .system, .unknownApp:
            return t.tr("请换一个。", "Pick another.")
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
