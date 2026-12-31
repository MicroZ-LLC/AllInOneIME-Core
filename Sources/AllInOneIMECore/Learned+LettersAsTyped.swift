import Foundation

struct LettersAsTyped: Codable, Equatable {
    static let firstAfter = 2

    enum Place { case first, offered, afterTheFirst, never }

    var inARow: Int
    var last: Date
    var removed = false
    var otherPicked = false

    var place: Place {
        if removed { return .never }
        if inARow >= Self.firstAfter { return .first }
        return inARow > 0 && !otherPicked ? .offered : .afterTheFirst
    }

    func count(_ inARow: Int, at date: Date) -> Self {
        guard !removed else { return self }
        let inARow = min(inARow, Self.firstAfter)
        return Self(inARow: inARow, last: date, otherPicked: inARow == 0 || otherPicked && inARow < Self.firstAfter)
    }
}

extension LettersAsTyped {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inARow = try c.decode(Int.self, forKey: .inARow)
        last = try c.decode(Date.self, forKey: .last)
        removed = try c.decodeIfPresent(Bool.self, forKey: .removed) ?? false
        otherPicked = try c.decodeIfPresent(Bool.self, forKey: .otherPicked) ?? false
    }
}

extension LearnedStore {
    static let lettersKept = 500

    func asTyped(_ letters: String) -> LettersAsTyped? {
        contents.withLock { $0.lettersAsTyped[EnglishWords.key(letters)] }
    }

    func typedAsLetters(_ letters: String, at date: Date = Date()) {
        change(letters) { kept in
            kept.map { $0.count(min($0.inARow, LettersAsTyped.firstAfter) + 1, at: date) } ?? LettersAsTyped(inARow: 1, last: date)
        }
    }

    func otherPicked(for letters: String, at date: Date = Date()) {
        change(letters) { ($0 ?? LettersAsTyped(inARow: 0, last: date)).count(0, at: date) }
    }

    func forgetLetters(_ letters: String) {
        change(letters) { $0?.removed == true && letters != EnglishWords.key(letters) ? $0 : nil }
    }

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
            for removed in [false, true] {
                let alike = contents.lettersAsTyped.filter { $0.value.removed == removed }
                guard alike.count > Self.lettersKept else { continue }
                for old in alike.sorted(by: { $0.value.last < $1.value.last }).prefix(alike.count - Self.lettersKept) {
                    contents.lettersAsTyped[old.key] = nil
                }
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
