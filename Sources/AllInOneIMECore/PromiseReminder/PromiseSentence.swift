import Foundation

struct PromiseSentence {
    private(set) var clauses: [String] = []
    private(set) var offsets: [Int] = []
    let isClosed: Bool
    private let characters: [Character]
    private let end: Int

    static let closers: Set<Character> = Set("。.！!；;…")
    private static let questionMarks: Set<Character> = Set("?？⁇⁈")
    private static let endings = closers.union(questionMarks)
    private static let commas: Set<Character> = Set("，,—–")
    private static let quotes: [(open: Character, close: Character)] = [("“", "”"), ("「", "」"), ("『", "』"), ("\"", "\"")]
    private static let abbreviations: Set<String> = ["a.m", "p.m", "mr", "mrs", "ms", "dr", "no", "st", "vs", "e.g", "i.e", "approx"]
    private static let halvesOfDay: Set<String> = ["a.m", "p.m"]
    private static let quotedLine: Set<Character> = Set(">＞|/#")

    init?(endOf line: String, scanning limit: Int) {
        let characters = Array(line)
        guard let first = characters.first(where: { !$0.isWhitespace }), !Self.quotedLine.contains(first),
            let end = Self.lastWordEnd(in: characters)
        else { return nil }
        let start = Self.sentenceStart(in: characters, before: end)
        guard end - start <= limit else { return nil }
        (self.characters, self.end) = (characters, end)
        isClosed = characters.last.map(Self.closers.contains) ?? false
        split(from: start)
    }

    func text(from index: Int) -> String { String(characters[offsets[index]..<end]) }

    func isQuoted(at index: Int) -> Bool {
        let before = characters[..<offsets[index]]
        return Self.quotes.contains { quote in
            let opened = before.filter { $0 == quote.open }.count
            return quote.open == quote.close ? !opened.isMultiple(of: 2) : opened > before.filter { $0 == quote.close }.count
        }
    }

    private static func lastWordEnd(in characters: [Character]) -> Int? {
        guard let last = characters.lastIndex(where: { $0.isLetter || $0.isNumber }) else { return nil }
        let end = last + 1, tail = characters[end...]
        guard !tail.contains(where: questionMarks.contains) else { return nil }
        return tail.first == "." && halvesOfDay.contains(word(in: characters, endingAt: end)) ? end + 1 : end
    }

    private static func sentenceStart(in characters: [Character], before end: Int) -> Int {
        let ending = characters[..<end].indices.last { index in
            guard endings.contains(characters[index]), index + 1 < end else { return false }
            guard characters[index] == "." else { return true }
            return characters[index + 1].isWhitespace && !abbreviations.contains(word(in: characters, endingAt: index))
        }
        return ending.map { $0 + 1 } ?? 0
    }

    private static func word(in characters: [Character], endingAt end: Int) -> String {
        let letters = characters[..<end].reversed().prefix { $0.isASCII && ($0.isLetter || $0 == ".") }
        return String(letters.reversed()).lowercased()
    }

    private mutating func split(from start: Int) {
        var clauseStart = start
        for index in start..<end {
            let isComma = Self.commas.contains(characters[index]) && !isInsideNumber(index)
            guard isComma || startsAnew(at: index) else { continue }
            add(clauseStart..<index)
            clauseStart = isComma ? index + 1 : index
        }
        add(clauseStart..<end)
    }

    private func isInsideNumber(_ index: Int) -> Bool {
        index > 0 && index + 1 < end && characters[index - 1].isNumber && characters[index + 1].isNumber
    }

    private func startsAnew(at index: Int) -> Bool {
        guard characters[index].isWhitespace, index > 0, index + 1 < end else { return false }
        if characters[index + 1] == "我" { return characters[index - 1].isWide || !characters[index - 1].isLetter }
        let rest = String(characters[(index + 1)..<min(end, index + 24)])
        return PromiseLanguage.all.contains { $0.startsWithJoinedSubject(rest) }
    }

    private mutating func add(_ range: Range<Int>) {
        guard let first = characters[range].firstIndex(where: { !$0.isWhitespace }) else { return }
        clauses.append(String(characters[first..<range.upperBound]).trimmingCharacters(in: .whitespaces))
        offsets.append(first)
    }
}
