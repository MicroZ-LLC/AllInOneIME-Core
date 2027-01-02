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

    public func standing(in textBefore: String, isAllOfIt: Bool = true) -> TypedPinyin? {
        let text = Self.plain(textBefore.suffix(PinyinSelection.maxLetters + 1))
        let typed = zip(text.reversed(), letters.reversed()).prefix { $0.lowercased() == $1.lowercased() }.count
        guard typed > 0, typed < letters.count || Self.kind(of: text.dropLast(typed).last) != .text else { return nil }
        var read = Self.withoutCapitals(atStartsOf: text.dropLast(typed)) + letters.suffix(typed)
        if !isAllOfIt || text.count < textBefore.count { read = String(read.drop { Self.isOfAWord($0) || $0 == "'" }) }
        var standing = TypedPinyin()
        standing.typed(read)
        return standing.letters.isEmpty ? nil : standing
    }

    private static func withoutCapitals(atStartsOf text: Substring) -> String {
        var written = "", starts = true
        for character in text {
            written += starts ? character.lowercased() : String(character)
            if character != " " { starts = ".!?".contains(character) || character.isNewline }
        }
        return written
    }

    static func plain(_ text: some StringProtocol) -> String { String(text.map { $0 == "\u{A0}" ? " " : $0 }) }

    private static func kind(of last: Character?) -> Before {
        guard let last, !last.isNewline else { return .nothing }
        return last.isWhitespace || Composer.isCJK(last) ? .blank : .text
    }

    public var sinceEnglish: TypedPinyin {
        let pinyin = words.reversed().prefix { Self.syllables(in: $0) != nil }.count
        guard pinyin < words.count else { return self }
        return lastWords(pinyin)
    }

    public var sinceFirstPinyin: TypedPinyin {
        let english = words.prefix { Self.syllables(in: $0) == nil || PinyinSelection.isEnglish($0, dictionary: nil) }.count
        return english == 0 ? self : lastWords(words.count - english)
    }

    private func lastWords(_ count: Int) -> TypedPinyin {
        var run = TypedPinyin()
        (run.letters, run.before) = (words.suffix(count).joined(separator: " ") + (count > 0 ? blank : ""), .blank)
        return run
    }

    public var sinceOtherText: TypedPinyin? {
        guard let last = words.last, last.first?.isLowercase == true, Self.syllables(in: last) == nil,
            !PinyinSelection.isEnglish(last, dictionary: nil)
        else { return nil }
        let pinyin = last.indices.lazy.dropFirst().map { String(last[$0...]) }.first {
            (Self.syllables(in: $0)?.lowerBound ?? 0) >= Self.fewestSyllables
        }
        guard let pinyin else { return nil }
        var run = TypedPinyin()
        (run.letters, run.before) = (pinyin + blank, .blank)
        return run
    }

    var blank: String { letters.last == " " ? " " : "" }
    var words: [String] {
        letters.dropLast(blank.count).split(separator: " ", omittingEmptySubsequences: false).map { String($0) }
    }

    public func isWholePinyin(isEnglish: (String) -> Bool) -> Bool { before != .blank && Self.isOneSentence(words, isEnglish) }

    public func pinyin(isEnglish: (String) -> Bool) -> String? {
        let run = sinceEnglish
        return run == self ? pinyinAlone(isEnglish) : run.pinyinAlone(isEnglish)
    }

    private func pinyinAlone(_ isEnglish: (String) -> Bool) -> String? {
        let whole = isWholePinyin(isEnglish: isEnglish)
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
            guard let syllables = syllables(in: word) else { return false }
            guard syllables.lowerBound > 1, !everydayPinyin.contains(word) else { continue }
            guard !isClearlyEnglish(word, syllables.lowerBound, isEnglish) else { return false }
            if isEnglish(word) { doubtful += syllables.lowerBound } else { pinyin += syllables.lowerBound }
        }
        return everyday.count * 2 <= words.count && (doubtful == 0 || doubtful < pinyin)
    }

    static func isClearlyEnglish(_ word: String, _ syllables: Int, _ isEnglish: (String) -> Bool) -> Bool {
        usuallyEnglish.contains(word) || syllables >= fewestSyllables && isEnglish(word)
    }

    private static func isPinyinAlone(_ word: String, _ isEnglish: (String) -> Bool) -> Bool {
        guard let syllables = syllables(in: word), !everydayPinyin.contains(word),
            !Autocomplete.everydayWords.contains(word)
        else { return false }
        return !usuallyEnglish.contains(word) && (syllables.lowerBound == 1 || !isEnglish(word))
    }

    static func syllables(in word: String) -> ClosedRange<Int>? {
        hasDrawnOutVowels(word) ? nil : PinyinSelection.syllables(in: word)
    }

    private static func hasDrawnOutVowels(_ word: String) -> Bool {
        word.contains("ee") && !word.contains("eer") || word.contains("oo") || word.contains("aaa")
    }

    static func isDrawnOut(_ words: [String]) -> Bool {
        let letters = words.joined()
        return words.contains(where: hasDrawnOutVowels)
            || (1...2).contains { size in zip(letters, letters.dropFirst(size)).allSatisfy { $0 == $1 } }
    }

    private mutating func add(_ character: Character) {
        if Self.isOfAWord(character) || character == "'" && letters.last.map({ $0 != " " && $0 != "'" }) == true {
            guard before != .text else { return }
            letters.append(character)
            if letters.count > PinyinSelection.maxLetters { forgetTheFirstWords() }
        } else if character == " " {
            endWord()
        } else {
            (letters, before) = ("", Self.kind(of: character))
        }
    }

    private static func isOfAWord(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }

    private mutating func forgetTheFirstWords() {
        let kept = letters.suffix(PinyinSelection.maxLetters)
        guard let space = kept.firstIndex(of: " "), kept.index(after: space) < kept.endIndex else {
            (letters, before) = ("", .text)
            return
        }
        (letters, before) = (String(kept[kept.index(after: space)...]), .blank)
    }

    private mutating func endWord() {
        if letters.isEmpty || letters.last == " " {
            (letters, before) = ("", .blank)
        } else {
            letters.append(" ")
        }
    }
}
