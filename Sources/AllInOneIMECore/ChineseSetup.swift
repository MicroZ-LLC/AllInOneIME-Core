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

    public var way: TypingWay { TypingWay(scheme) }

    public func name(in language: String) -> String {
        scheme.isShuangpin ? scheme.name(in: language) : way.name(in: language)
    }

    public func changed(to scheme: PinyinScheme) -> ChineseTyping {
        ChineseTyping(scheme: scheme, characters: scheme == .zhuyin && !characters.isTraditional ? .taiwan : characters)
    }
}

public enum ChineseSetup: Equatable, Sendable {
    case none
    case chosen(ChineseTyping)
    case ask([ChineseTyping])

    public static func propose(
        sources: [EnabledInputSource], systemLanguages: [String],
        shuangpin: PinyinScheme? = nil, ours: String
    ) -> ChineseSetup {
        let system = ChineseSystem(systemLanguages)
        let found = sources.compactMap { source -> ChineseSourceFamily? in
            source.id.lowercased().hasPrefix(ours.lowercased()) ? nil : ChineseSourceFamily(source)
        }
        if found.isEmpty { return system.proposal(shuangpin: shuangpin) }
        var typings = Set<ChineseTyping>()
        var picks = false, unreadShuangpin = Set<ChineseCharacters>()
        for family in found {
            if shuangpin == nil, family == .shuangpin || family == .traditionalShuangpin {
                unreadShuangpin.insert(system.characters(traditional: family == .traditionalShuangpin))
            } else if let typing = family.typing(system: system, shuangpin: shuangpin) {
                typings.insert(typing)
            } else {
                picks = true
            }
        }
        for characters in unreadShuangpin {
            typings.formUnion(PinyinScheme.shuangpin.map { ChineseTyping(scheme: $0, characters: characters) })
        }
        let ordered = typings.sorted(by: ChineseTyping.listedBefore)
        if picks { return .ask(system.allWays(first: ordered, shuangpin: shuangpin)) }
        if let only = ordered.first, ordered.count == 1 { return .chosen(only) }
        return .ask(ordered)
    }

    public static func isFresh(started: Bool, configFile: URL, rimeUserFolder: URL) -> Bool {
        started && !FileManager.default.fileExists(atPath: configFile.path)
            && !LanguagePackMigration.hasDeployed(rimeUserFolder)
    }
}

extension Config {
    public mutating func setChinese(_ typing: ChineseTyping) {
        setOrder([Language.chinese, .english])
        pinyinScheme = typing.scheme.setting
        chineseCharacters = typing.characters
    }
}

extension ChineseTyping {
    static func listedBefore(_ first: ChineseTyping, _ second: ChineseTyping) -> Bool {
        first.listingKey.lexicographicallyPrecedes(second.listingKey)
    }

    private var listingKey: [Int] {
        [
            TypingWay.allCases.firstIndex(of: way) ?? 0, PinyinScheme.allCases.firstIndex(of: scheme) ?? 0,
            ChineseCharacters.allCases.firstIndex(of: characters) ?? 0,
        ]
    }
}
