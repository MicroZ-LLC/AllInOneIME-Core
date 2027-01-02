import Foundation

extension TypedPinyin {
    public func standing(in textBefore: String, isAllOfIt: Bool = true, earlier: TypedEarlier = TypedEarlier()) -> TypedPinyin? {
        var text = Self.plain(textBefore.suffix(PinyinSelection.maxLetters + 1))
        let joined = isJoined(to: text)
        guard !letters.isEmpty, !joined || earlier.count > 0 else { return nil }
        if !isAllOfIt || text.count < textBefore.count { text = String(text.drop { Self.isOfAWord($0) || $0 == "'" }) }
        var field = TypedPinyin()
        field.typed(text)
        guard !field.letters.isEmpty, field.blank == blank else { return nil }
        let own = ownWords(of: field, earlier.words(before: self))
        guard !own.isEmpty, !joined || own.count >= words.count else { return nil }
        return TypedPinyin(words: own, blank: blank, before: own.count == field.words.count ? field.before : .blank)
    }

    private func isJoined(to text: String) -> Bool {
        text.lowercased().hasSuffix(letters.lowercased()) && Self.kind(of: text.dropLast(letters.count).last) == .text
    }

    private func ownWords(of field: TypedPinyin, _ earlier: [String]) -> [String] {
        var run = words[...], others = earlier, own: [String] = []
        for (at, word) in field.words.enumerated().reversed() {
            let begins = at == 0 && field.before != .blank
            func isIt(_ typed: String) -> Bool { Self.isTyped(word, as: typed, begins: begins) }
            if let found = run.lastIndex(where: isIt) {
                own.append(Self.cased(word, as: run[found]))
                run = run[..<found]
            } else if let found = others.lastIndex(where: isIt),
                field.words.filter({ $0.lowercased() == word.lowercased() }).count <= (words + earlier).filter(isIt).count
            {
                own.append(Self.cased(word, as: others.remove(at: found)))
            } else {
                break
            }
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
