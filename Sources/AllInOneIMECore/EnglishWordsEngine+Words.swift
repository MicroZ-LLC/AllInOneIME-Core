import Foundation

extension EnglishWordsEngine {
    public struct Words: Sendable {
        public let words: [String]
        let index: [(key: String, word: String)]
        let keys: Set<String>

        public init(_ words: [String]) {
            var seen = Set<String>()
            self.words = words
            index = words.map { (EnglishWords.key($0), $0) }.filter { !$0.0.isEmpty && seen.insert($0.0).inserted }.sorted {
                $0.key < $1.key
            }
            keys = Set(index.map(\.key))
        }

        public static func prepare(_ config: Config, jargon: [JargonEntry]) {
            let words = Words(EnglishWords.offered(config, jargon: jargon))
            prepared.withLock { $0 = (madeOf(config, jargon: jargon), words) }
        }

        public static func ahead(for madeOf: [String]) -> Words? {
            prepared.withLock { $0.flatMap { $0.madeOf == madeOf ? $0.words : nil } }
        }

        public static func madeOf(_ config: Config, jargon: [JargonEntry]) -> [String] {
            config.englishWords + ["\u{0}"] + jargon.map(\.term)
        }

        private static let prepared = Locked<(madeOf: [String], words: Words)?>(initialState: nil)
    }
}
