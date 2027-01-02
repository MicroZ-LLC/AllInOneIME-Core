import Foundation

extension TypedPinyin {
    public func standing(in textBefore: String, isAllOfIt: Bool = true) -> TypedPinyin? {
        var text = Self.plain(textBefore.suffix(PinyinSelection.maxLetters + 1))
        guard !letters.isEmpty, !isJoined(to: text) else { return nil }
        if !isAllOfIt || text.count < textBefore.count { text = String(text.drop { Self.isOfAWord($0) || $0 == "'" }) }
        var field = TypedPinyin()
        field.typed(text)
        guard !field.letters.isEmpty, field.blank == blank else { return nil }
        let own = ownWords(of: field)
        guard !own.isEmpty else { return nil }
        return TypedPinyin(words: own, blank: blank, before: own.count == field.words.count ? field.before : .blank)
    }

    private func isJoined(to text: String) -> Bool {
        text.lowercased().hasSuffix(letters.lowercased()) && Self.kind(of: text.dropLast(letters.count).last) == .text
    }

    private func ownWords(of field: TypedPinyin) -> [String] {
        var earlier = words[...], own: [String] = []
        for (at, word) in field.words.enumerated().reversed() {
            let begins = at == 0 && field.before != .blank
            guard let found = earlier.lastIndex(where: { Self.isTyped(word, as: $0, begins: begins) }) else { break }
            own.append(Self.cased(word, as: earlier[found]))
            earlier = earlier[..<found]
        }
        return own.reversed()
    }

    private static func isTyped(_ word: String, as typed: String, begins: Bool) -> Bool {
        let (word, typed) = (word.lowercased(), typed.lowercased())
        return word == typed || begins && word.count > 1 && typed.hasSuffix(word) || isCorrected(word, from: typed)
    }

    private static func isCorrected(_ word: String, from typed: String) -> Bool {
        guard min(word.count, typed.count) >= shortestCorrected, abs(word.count - typed.count) <= 1, word.first == typed.first
        else { return false }
        let start = zip(word, typed).prefix { $0 == $1 }.count
        let end = zip(word.reversed(), typed.reversed()).prefix { $0 == $1 }.count
        return start + end >= max(word.count, typed.count) - mostLettersCorrected
    }

    private static let shortestCorrected = 4
    private static let mostLettersCorrected = 2

    private static func cased(_ word: String, as typed: String) -> String {
        if word.lowercased() == typed.lowercased() { return typed }
        return typed == typed.lowercased() ? word.lowercased() : word
    }
}
