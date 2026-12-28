import Foundation

struct LettersAsTyped: Codable, Equatable {
    static let firstAfter = 2

    enum Place { case first, offered, afterTheFirst }

    var inARow: Int
    var last: Date

    var place: Place { inARow >= Self.firstAfter ? .first : inARow > 0 ? .offered : .afterTheFirst }
}

extension LearnedStore {
    static let lettersKept = 500

    func asTyped(_ letters: String) -> LettersAsTyped? {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)] }
    }

    func typedAsLetters(_ letters: String, at date: Date = Date()) {
        change(letters) { LettersAsTyped(inARow: min(($0?.inARow ?? 0) + 1, LettersAsTyped.firstAfter), last: date) }
    }

    func otherPicked(for letters: String, at date: Date = Date()) {
        change(letters) { $0.map { _ in LettersAsTyped(inARow: 0, last: date) } }
    }

    func forgetLetters(_ removed: String) {
        if !removed.containsHan { change(removed) { _ in nil } }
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
            for old in contents.lettersAsTyped.sorted(by: { $0.value.last < $1.value.last }).prefix(max(over, 0)) {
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
        written.lettersAsTyped = lettersAsTyped.filter { $0.value.place == .first }
        return written
    }
}
