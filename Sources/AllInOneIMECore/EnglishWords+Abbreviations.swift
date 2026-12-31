import Foundation

extension EnglishWords {
    static let abbreviationLengths = 2...5

    static func isAbbreviation(_ typed: String, fuzzy: [String] = [], scheme: PinyinScheme = .full) -> Bool {
        let letters = typed.lowercased()
        guard scheme == .full, abbreviationLengths.contains(letters.count), letters.allSatisfy({ $0.isASCII && $0.isLetter }),
            !Pinyin.isWholeSyllables(letters, fuzzy: fuzzy, scheme: scheme)
        else { return false }
        return Pinyin.isPinyin(letters, fuzzy: fuzzy, scheme: scheme) || !letters.contains { "aeiou".contains($0) }
    }

    static func remembersLetters(_ typed: String, config: Config, removed: Set<String>) -> Bool {
        config.learnsEnglishWords && isAbbreviation(typed, fuzzy: config.fuzzyPinyin, scheme: config.typedPinyin)
            && !removed.contains(key(typed)) && !holdsSecret(typed, hidden: config.redaction.customWords)
    }
}
