import Foundation

public struct TypedPinyin: Equatable, Sendable {
    public enum Before: Equatable, Sendable { case unknown, nothing, blank, text }

    public static let fewestSyllables = 3
    static let everydayPinyin: Set<String> = ["women", "he", "you", "name"]

    public private(set) var letters = ""
    public private(set) var before = Before.unknown

    public init() {}

    public mutating func typed(_ text: String) {
        for character in text { add(character) }
    }

    public mutating func backspace() {
        guard !letters.isEmpty else { return moved() }
        letters.removeLast()
    }

    public mutating func moved() { self = TypedPinyin() }

    public func standing(in textBefore: String) -> TypedPinyin? {
        guard !letters.isEmpty, Self.plain(textBefore.suffix(letters.count)).lowercased() == letters else { return nil }
        var standing = self
        standing.before = Self.kind(of: textBefore.dropLast(letters.count).last)
        return standing.before == .text ? nil : standing
    }

    static func plain(_ text: some StringProtocol) -> String { String(text.map { $0 == "\u{A0}" ? " " : $0 }) }

    private static func kind(of last: Character?) -> Before {
        guard let last, !last.isNewline else { return .nothing }
        return last.isWhitespace || Composer.isCJK(last) ? .blank : .text
    }

    public func pinyin(isEnglish: (String) -> Bool) -> String? {
        let blank = letters.last == " " ? " " : ""
        let words = letters.dropLast(blank.count).split(separator: " ", omittingEmptySubsequences: false).map { String($0) }
        let whole = before != .blank && Self.isOneSentence(words, isEnglish)
        let tail = whole ? words : Array(words.reversed().prefix { Self.isPinyinAlone($0, isEnglish) }.reversed())
        let run = tail.joined(separator: " ")
        guard !tail.isEmpty, !Self.isDrawnOut(tail), let found = PinyinSelection(run, isEnglish: isEnglish),
            found.syllables.lowerBound >= Self.fewestSyllables
        else { return nil }
        return run + blank
    }

    private static func isOneSentence(_ words: [String], _ isEnglish: (String) -> Bool) -> Bool {
        let everyday = words.filter { Autocomplete.everydayWords.contains($0) }
        var pinyin = 0, doubtful = 0
        for word in words {
            guard let syllables = PinyinSelection.syllables(in: word) else { return false }
            guard syllables.lowerBound > 1, !everydayPinyin.contains(word) else { continue }
            if isEnglish(word) { doubtful += syllables.lowerBound } else { pinyin += syllables.lowerBound }
        }
        return everyday.count * 2 <= words.count && (doubtful == 0 || doubtful < pinyin)
    }

    private static func isPinyinAlone(_ word: String, _ isEnglish: (String) -> Bool) -> Bool {
        guard let syllables = PinyinSelection.syllables(in: word), !everydayPinyin.contains(word),
            !Autocomplete.everydayWords.contains(word)
        else { return false }
        return syllables.lowerBound == 1 || !isEnglish(word)
    }

    private static func isDrawnOut(_ words: [String]) -> Bool {
        let letters = words.joined()
        return words.contains { $0.contains("ee") && !$0.contains("eer") || $0.contains("oo") || $0.contains("aaa") }
            || (1...2).contains { size in zip(letters, letters.dropFirst(size)).allSatisfy { $0 == $1 } }
    }

    private mutating func add(_ character: Character) {
        if ("a"..."z").contains(character) || character == "'" && letters.last.map({ $0 != " " && $0 != "'" }) == true {
            guard before != .text else { return }
            letters.append(character)
            if letters.count > PinyinSelection.maxLetters { (letters, before) = ("", .text) }
        } else if character == " " {
            endWord()
        } else {
            (letters, before) = ("", Self.kind(of: character))
        }
    }

    private mutating func endWord() {
        let word = letters.last == " " ? "" : letters.split(separator: " ").last.map { String($0) } ?? ""
        if !word.isEmpty, PinyinSelection.syllables(in: word) != nil {
            letters.append(" ")
        } else {
            (letters, before) = ("", .blank)
        }
    }
}
