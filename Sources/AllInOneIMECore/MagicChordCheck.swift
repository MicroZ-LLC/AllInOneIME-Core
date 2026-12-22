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

    public var isApp: Bool {
        switch kind {
        case .app, .unknownApp: return true
        case .systemHotkey, .system: return false
        }
    }

    public static func primary(_ takers: [MagicChordTaker]) -> MagicChordTaker? {
        takers.first { $0.kind == .system } ?? takers.first(where: \.isApp) ?? takers.first
    }

    public func reason(_ chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        if isApp {
            let shown = MagicChord.name(chord, language: language)
            let name = MagicKeyText.takerName(self, language: language)
            let spaced = MagicKeyText.chineseSpaced(name, leading: false, trailing: true)
            return t.tr("\(spaced)可能占用了 \(shown)。", "\(t.chinese ? spaced : name) may use \(shown).")
        }
        let next = canTurnOff ? t.tr("选「仍然使用」会关闭该快捷键。", "“Use anyway” turns that shortcut off.") : t.tr("请换一个。", "Pick another.")
        return MagicKeyText.sentences([MagicKeyText.takenBy(self, chord: chord, language: language), next], language: language)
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
