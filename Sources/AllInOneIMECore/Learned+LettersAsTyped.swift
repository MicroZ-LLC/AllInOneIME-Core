import Foundation

struct LettersAsTyped: Codable, Equatable {
    static let firstAfter = 2

    var inARow = 0
    var chineseFirst: Bool
    var last: Date

    static func are(_ text: String, _ letters: String) -> Bool {
        !text.containsHan && EnglishWords.key(text) == EnglishWords.key(letters)
    }

    var comeFirst: Bool? { inARow >= Self.firstAfter ? true : chineseFirst ? false : nil }

    mutating func typedAgain() {
        inARow = min(inARow + 1, Self.firstAfter)
        if inARow == Self.firstAfter { chineseFirst = false }
    }

    mutating func somethingElsePicked() { (inARow, chineseFirst) = (0, true) }
}

extension LearnedStore {
    static let lettersKept = 500

    func asTyped(_ letters: String) -> LettersAsTyped? {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)] }
    }

    func typedAsLetters(_ letters: String, known: Bool, at date: Date = Date()) {
        keep(letters, at: date) { before in
            var kept = (known ? before : nil) ?? LettersAsTyped(chineseFirst: !known, last: date)
            kept.typedAgain()
            return kept
        }
    }

    private func keep(_ letters: String, at date: Date, _ change: (LettersAsTyped?) -> LettersAsTyped) {
        contents.withLock { contents in
            let key = EnglishWords.key(letters)
            contents.lettersAsTyped[key] = change(contents.lettersAsTyped[key])
            contents.lettersAsTyped[key]?.last = date
            let over = contents.lettersAsTyped.count - Self.lettersKept
            guard over > 0 else { return }
            for old in contents.lettersAsTyped.sorted(by: { $0.value.last < $1.value.last }).prefix(over) {
                contents.lettersAsTyped[old.key] = nil
            }
        }
        keepSoon()
    }

    func forgetLetters(_ removed: String) {
        guard !removed.containsHan else { return }
        let forgotten = contents.withLock { $0.lettersAsTyped.removeValue(forKey: EnglishWords.key(removed)) }
        if forgotten != nil { keepSoon() }
    }

    func picked(_ text: String, forLetters letters: String, at date: Date = Date()) {
        guard !LettersAsTyped.are(text, letters) else { return typedAsLetters(letters, known: true, at: date) }
        keep(letters, at: date) { before in
            var kept = before ?? LettersAsTyped(chineseFirst: true, last: date)
            kept.somethingElsePicked()
            return kept
        }
    }
}

extension SettingsStore {
    public func removeEnglishWord(_ word: String, forgottenBy learned: LearnedStore) {
        removeEnglishWord(word)
        learned.forgetLetters(word)
    }
}
