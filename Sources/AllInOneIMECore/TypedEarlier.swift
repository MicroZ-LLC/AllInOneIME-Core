public struct TypedEarlier: Equatable, Sendable {
    private static let mostRuns = 8

    private var kept: [TypedPinyin] = []
    private var focus: Int?

    public init() {}

    var count: Int { kept.reduce(0) { $0 + $1.letters.count } }

    mutating func keep(_ typed: TypedPinyin) {
        guard !typed.letters.isEmpty else { return }
        kept = (kept + [typed]).suffix(Self.mostRuns)
    }

    mutating func typed(_ text: String) {
        if !text.allSatisfy({ TypedPinyin.isOfAWord($0) || $0 == "'" || $0 == " " }) { kept = [] }
    }

    mutating func follow(focus: Int) {
        if self.focus != focus { (kept, self.focus) = ([], focus) }
    }

    func goesOn(in typed: TypedPinyin) -> Bool {
        guard !kept.isEmpty, !typed.letters.isEmpty else { return false }
        let all = words(before: typed) + typed.words
        let pinyin = all.filter { !PinyinSelection.isEnglish($0, dictionary: nil) }.compactMap { TypedPinyin.syllables(in: $0)?.lowerBound }
        let syllables = pinyin.reduce(0, +)
        return syllables >= TypedPinyin.fewestSyllables && all.count - pinyin.count <= syllables
    }

    func words(before typed: TypedPinyin) -> [String] {
        let joined = zip(kept, kept.dropFirst() + [typed]).compactMap { run, next in
            run.blank.isEmpty && next.before != .blank ? run.words.last.flatMap { last in next.words.first.map { last + $0 } } : nil
        }
        return joined + kept.flatMap(\.words)
    }
}
