import Foundation

struct LettersAsTyped: Codable, Equatable {
    static let firstAfter = 2

    enum Place { case first, offered, afterTheFirst, never }

    var inARow: Int
    var last: Date
    var removed = false

    var place: Place {
        if removed { return .never }
        return inARow >= Self.firstAfter ? .first : inARow > 0 ? .offered : .afterTheFirst
    }

    func count(_ inARow: Int, at date: Date) -> Self {
        Self(inARow: min(inARow, Self.firstAfter), last: date, removed: removed)
    }
}

extension LearnedStore {
    static let lettersKept = 500

    func asTyped(_ letters: String) -> LettersAsTyped? {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)] }
    }

    func typedAsLetters(_ letters: String, at date: Date = Date()) {
        change(letters) { kept in
            kept.map { $0.count($0.inARow + 1, at: date) } ?? LettersAsTyped(inARow: 1, last: date)
        }
    }

    func otherPicked(for letters: String, at date: Date = Date()) {
        change(letters) { $0?.count(0, at: date) }
    }

    func forgetLetters(_ letters: String) { change(letters) { _ in nil } }

    func neverOffer(_ letters: String, at date: Date = Date()) {
        change(letters) { _ in LettersAsTyped(inARow: 0, last: date, removed: true) }
    }

    public var lettersAsTypedCount: Int { contents.withLock { $0.lettersAsTyped.count } }

    public func forgetLettersAsTyped() {
        contents.withLock { $0.lettersAsTyped = [:] }
        keepSoon()
    }

    public static func lettersAsTypedText(_ count: Int) -> String {
        tr("按回车原样上屏的字母（如 xswl）：\(count)", "Letters you put in as typed (such as xswl): \(count)")
    }

    private func change(_ letters: String, _ change: (LettersAsTyped?) -> LettersAsTyped?) {
        let key = EnglishWords.key(letters)
        let onDisk = contents.withLock { contents -> Bool in
            let before = contents.written.lettersAsTyped
            contents.lettersAsTyped[key] = change(contents.lettersAsTyped[key])
            let over = contents.lettersAsTyped.count - Self.lettersKept
            let oldest = contents.lettersAsTyped.sorted {
                $0.value.removed == $1.value.removed ? $0.value.last < $1.value.last : $1.value.removed
            }
            for old in oldest.prefix(max(over, 0)) {
                contents.lettersAsTyped[old.key] = nil
            }
            return contents.written.lettersAsTyped != before
        }
        if onDisk { keepSoon() }
    }
}

extension LearnedStore.Contents {
    var written: Self {
        var written = self
        written.lettersAsTyped = lettersAsTyped.filter { $0.value.place == .first || $0.value.place == .never }
        return written
    }
}
