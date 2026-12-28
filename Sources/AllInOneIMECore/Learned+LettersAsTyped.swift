import Foundation

struct LettersAsTyped: Codable, Equatable {
    static let firstAfter = 2

    var inARow = 0
    var chineseFirst: Bool
    var last: Date

    var comeFirst: Bool? { inARow >= Self.firstAfter ? true : chineseFirst ? false : nil }

    mutating func typedAgain() {
        inARow = min(inARow + 1, Self.firstAfter)
        if inARow == Self.firstAfter { chineseFirst = false }
    }

    mutating func somethingElsePicked() { (inARow, chineseFirst) = (0, true) }
}

extension LearnedStore {
    static let lettersKept = 500

    func lettersComeFirst(_ letters: String) -> Bool? {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)]?.comeFirst }
    }

    func remembers(_ letters: String) -> Bool {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)] != nil }
    }

    func typedAsLetters(_ letters: String, known: Bool, at date: Date = Date()) {
        contents.withLock { contents in
            let key = EnglishWords.key(letters)
            var kept = known ? contents.lettersAsTyped[key] : nil
            kept = kept ?? LettersAsTyped(chineseFirst: !known, last: date)
            kept?.typedAgain()
            kept?.last = date
            contents.lettersAsTyped[key] = kept
            let over = contents.lettersAsTyped.count - Self.lettersKept
            guard over > 0 else { return }
            for old in contents.lettersAsTyped.sorted(by: { $0.value.last < $1.value.last }).prefix(over) {
                contents.lettersAsTyped[old.key] = nil
            }
        }
        keepSoon()
    }

    func picked(_ text: String, forLetters letters: String, at date: Date = Date()) {
        let key = EnglishWords.key(letters)
        let asTyped = !text.containsHan && EnglishWords.key(text) == key
        let changed = contents.withLock { contents -> Bool in
            guard let before = contents.lettersAsTyped[key] else { return false }
            var after = before
            if asTyped { after.typedAgain() } else { after.somethingElsePicked() }
            guard after != before else { return false }
            after.last = date
            contents.lettersAsTyped[key] = after
            return true
        }
        if changed { keepSoon() }
    }
}
