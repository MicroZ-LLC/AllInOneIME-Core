import Foundation

public struct PinyinSelection: Equatable, Sendable {
    public static let maxLetters = 100
    public static let commonPinyin: Set<String> = Set(
        ("anguiding baba boke buchu buda bugan buran bushi chandi chufa conger dada dade dailing dali daren daying dele "
            + "duole faming faner fanying fuze ganga ganggang geming guanche guding guige hainan haole haoma helide heping jiner "
            + "jiti jixie kande kending lipin manxing mima mimi nandu nide niming pubian raner reqing sheding shide shimei "
            + "shita sida tabu tade teding tupian tuxing wode yali yiding yiner youer yulan zanting zeling").split(separator: " ").map(
                String.init))
    public let typed: String
    public let syllables: ClosedRange<Int>

    public init?(_ text: String, isEnglish: (String) -> Bool) {
        var letters = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let first = letters.first else { return nil }
        if first.isASCII, first.isUppercase { letters[0] = Character(first.lowercased()) }
        let words = letters.split(separator: " ", omittingEmptySubsequences: false)
        let pieces = words.flatMap { $0.split(separator: "'", omittingEmptySubsequences: false) }.map { String($0) }
        guard pieces.reduce(0, { $0 + $1.count }) <= Self.maxLetters else { return nil }
        var fewest = 0, most = 0
        for piece in pieces {
            guard let count = Self.syllableCount(piece) else { return nil }
            fewest += count.lowerBound
            most += count.upperBound
        }
        guard fewest >= 2, !words.allSatisfy({ isEnglish(String($0.filter { $0 != "'" })) }) else { return nil }
        typed = pieces.joined(separator: "'")
        syllables = fewest...most
    }

    init?(run: [String]) {
        let counts = run.compactMap { Self.syllables(in: $0) }
        guard !run.isEmpty, counts.count == run.count else { return nil }
        typed = run.joined(separator: "'")
        syllables = counts.reduce(0) { $0 + $1.lowerBound }...counts.reduce(0) { $0 + $1.upperBound }
    }

    public func accepts(_ candidate: String) -> Bool {
        syllables.contains(candidate.count) && candidate.unicodeScalars.count == candidate.count
            && candidate.unicodeScalars.allSatisfy(\.properties.isIdeographic)
    }

    public static func isEnglish(_ word: String, dictionary: EnglishDictionary?, known: Set<String> = []) -> Bool {
        if known.contains(word) || Autocomplete.everydayWords.contains(word) || dictionary?.contains(word) == true { return true }
        return (RedactionWords.isEnglish(word) || isInflectedEnglish(word)) && !commonPinyin.contains(word)
    }

    private static func isInflectedEnglish(_ word: String) -> Bool {
        inflections.contains { ending, base in
            word.hasSuffix(ending) && word.count > ending.count + 2 && RedactionWords.english.contains(word.dropLast(ending.count) + base)
        }
    }

    private static let inflections = [
        (ending: "ier", base: "y"), (ending: "iest", base: "y"), (ending: "men", base: "man"),
        (ending: "ise", base: "ize"), (ending: "ises", base: "ize"), (ending: "ised", base: "ize"), (ending: "ising", base: "ize"),
    ]

    public static func keepingBlanks(of selected: String, around chinese: String) -> String {
        let blank: (Character) -> Bool = { $0.unicodeScalars.allSatisfy(CharacterSet.whitespacesAndNewlines.contains) }
        let before = selected.prefix(while: blank)
        let after = selected.dropFirst(before.count).reversed().prefix(while: blank).reversed()
        return before + chinese + String(after)
    }

    static func syllables(in word: String) -> ClosedRange<Int>? {
        let pieces = word.split(separator: "'", omittingEmptySubsequences: false).map { syllableCount(String($0), loneVowels: false) }
        guard pieces.allSatisfy({ $0 != nil }) else { return nil }
        return pieces.compactMap { $0 }.reduce(0...0) { ($0.lowerBound + $1.lowerBound)...($0.upperBound + $1.upperBound) }
    }

    private static let longestSyllable = 6

    private static func syllableCount(_ piece: String, loneVowels: Bool = true) -> ClosedRange<Int>? {
        let letters = Array(piece)
        guard !letters.isEmpty, letters.allSatisfy({ ("a"..."z").contains($0) }) else { return nil }
        var counts: [ClosedRange<Int>?] = [0...0]
        for end in 1...letters.count {
            var found: ClosedRange<Int>?
            for start in max(0, end - longestSyllable)..<end {
                guard let before = counts[start], Pinyin.syllables.contains(String(letters[start..<end])),
                    loneVowels || !isLoneVowel(letters, start..<end)
                else { continue }
                let lower = before.lowerBound + 1, upper = before.upperBound + 1
                found = found.map { min($0.lowerBound, lower)...max($0.upperBound, upper) } ?? lower...upper
            }
            counts.append(found)
        }
        return counts[letters.count]
    }

    private static func isLoneVowel(_ letters: [Character], _ syllable: Range<Int>) -> Bool {
        guard syllable.count == 1, letters.count > 1 else { return false }
        return letters[syllable.lowerBound] == "o"
            || letters[syllable.lowerBound] == "a" && syllable.lowerBound > 0 && syllable.upperBound < letters.count
    }
}
