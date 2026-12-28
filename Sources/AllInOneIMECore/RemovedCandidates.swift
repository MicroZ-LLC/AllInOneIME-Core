import Foundation

public enum RemovedCandidates {
    public static let maxCount = 5000

    public static let property = "allinoneime_removed"
    public static let luaFilter = "allinoneime_removed"
    public static let askedProperty = "allinoneime_delete_asked"
    public static let derivedProperty = "allinoneime_derived"

    public static func mayBeAWord(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                .decimalNumber, .letterNumber, .otherNumber, .unassigned, .privateUse:
                return true
            default:
                return false
            }
        }
    }

    public static func adding(_ text: String, to list: [String]) -> [String] {
        guard !text.isEmpty, !list.contains(text) else { return list }
        return Array((list + [text]).suffix(maxCount))
    }

    public static func restoring(_ text: String, from list: [String]) -> [String] {
        list.filter { $0 != text }
    }

    public static func restoring(words: [String], from list: [String]) -> [String] {
        let added = Set(words.map(EnglishWords.key))
        return list.filter { keys([$0]).isDisjoint(with: added) }
    }

    public static func keys(_ list: [String]) -> Set<String> {
        Set(
            list.compactMap { text in
                guard text.first?.isASCII == true, EnglishWords.word(text) != nil else { return nil }
                return EnglishWords.key(text)
            })
    }

    public static func remove(_ text: String, from config: inout Config) {
        config.removedCandidates = adding(text, to: config.removedCandidates)
    }

    @discardableResult
    public static func remove(_ text: String, at url: URL) throws -> Bool {
        try EnglishWords.write([.remove(text)], at: url)
    }

    public struct Given: Equatable, Sendable {
        private var listed: [String]?
        private var pending: [String] = []

        public init() {}

        public mutating func removed(_ text: String) {
            pending = adding(text, to: pending)
        }

        mutating func givesTheListAgain() { listed = nil }

        public mutating func taking(_ listed: [String], unwritten: [String]? = nil) -> [String]? {
            let caughtUp = Set(listed), told = unwritten.map(Set.init)
            var adds = pending.filter { !caughtUp.contains($0) && told?.contains($0) != false }
            for text in unwritten ?? [] where !caughtUp.contains(text) { adds = adding(text, to: adds) }
            guard listed != self.listed || adds != pending else { return nil }
            (self.listed, pending) = (listed, adds)
            return listed + adds
        }
    }
}
