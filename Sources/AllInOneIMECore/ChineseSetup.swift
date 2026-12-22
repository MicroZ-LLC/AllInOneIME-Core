import Foundation

public struct EnabledInputSource: Equatable, Sendable {
    public var id: String
    public var mode: String?
    public var languages: [String]

    public init(id: String, mode: String? = nil, languages: [String] = []) {
        (self.id, self.mode, self.languages) = (id, mode, languages)
    }
}

public struct ChineseTyping: Hashable, Sendable {
    public var scheme: PinyinScheme
    public var characters: ChineseCharacters

    public init(scheme: PinyinScheme, characters: ChineseCharacters) {
        (self.scheme, self.characters) = (scheme, characters)
    }

    public var way: TypingWay { .fullPinyin }

    public func name(in language: String) -> String { "" }
}

public enum ChineseSetup: Equatable, Sendable {
    case none
    case chosen(ChineseTyping)
    case ask([ChineseTyping])

    public static func propose(sources: [EnabledInputSource], systemLanguages: [String],
                               shuangpin: PinyinScheme? = nil, ours: String) -> ChineseSetup {
        ChineseSetup.none
    }

    public static func isFresh(started: Bool, configFile: URL, rimeUserFolder: URL) -> Bool { false }
}

extension Config {
    public mutating func setChinese(_ typing: ChineseTyping) {}
}
