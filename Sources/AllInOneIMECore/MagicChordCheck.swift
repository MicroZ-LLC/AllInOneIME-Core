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

    public static func primary(_ takers: [MagicChordTaker]) -> MagicChordTaker? {
        takers.first { !$0.canTurnOff } ?? takers.first
    }

    public func reason(_ chord: KeyShortcut, language: String) -> String {
        let t = InterfaceWords(language: language)
        if case .app = kind {
            let shown = MagicChord.name(chord, language: language)
            let before = MagicKeyText.chineseSpaced(name, leading: false, trailing: true)
            let after = MagicKeyText.chineseSpaced(name, leading: true, trailing: true)
            return t.tr("\(before)占用了 \(shown)。请在\(after)里改掉，或换一个。",
                        "\(t.chinese ? before : name) uses \(shown). Change it in \(t.chinese ? after : name), or pick another.")
        }
        return MagicKeyText.sentences([MagicKeyText.takenBy(self, chord: chord, language: language), next(language: language)], language: language)
    }

    private func next(language: String) -> String {
        let t = InterfaceWords(language: language)
        switch kind {
        case .systemHotkey:
            return t.tr("选「仍然使用」会关闭该快捷键。", "“Use anyway” turns that shortcut off.")
        case .app, .system, .unknownApp:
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
