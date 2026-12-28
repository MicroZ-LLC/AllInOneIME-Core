import Foundation

extension EnglishWordsEngine {
    func lettersInPlace(_ entries: [Entry], _ typed: String, _ snap: EngineSnapshot, raw: String, placed: Bool) -> [Entry] {
        guard let place = lettersPlace(typed), place != .never || !words.contains(raw) else {
            if snap.pageNumber == 0 {
                lettersPlaced?.first = !englishBefore && entries.first.map { Self.text(of: $0, in: snap) } == raw
            }
            return entries
        }
        let at = entries.firstIndex { Self.text(of: $0, in: snap) == raw }
        var rest = entries
        if let at { rest.remove(at: at) }
        if place == .never { return rest }
        if !placed || at == 0 && place == .offered && snap.pageNumber == 0 { return entries }
        if snap.pageNumber > 0 { return rest }
        let librimes = Set(snap.candidates.map(\.text))
        if rest.count >= 10, let longer = rest.lastIndex(where: { !librimes.contains(Self.text(of: $0, in: snap)) }) {
            rest.remove(at: longer)
        }
        if place == .afterTheFirst, rest.count > 1, isTyped(rest[0], typed, snap) {
            rest.insert(.word(Self.text(of: rest.remove(at: 0), in: snap)), at: 1)
        }
        rest.insert(.word(raw), at: place == .first ? 0 : min(1, rest.count))
        return rest
    }

    func cameFirst(_ letters: String) -> Bool {
        lettersPlaced.map { $0.first && $0.typed == EnglishWords.key(letters) } == true
    }

    func leaveOut(_ text: String) {
        if isOfferedAsLetters?(text) == true {
            lettersPlaced = (EnglishWords.key(text), .never, false)
        } else {
            removedCandidates = RemovedCandidates.adding(text, to: removedCandidates)
        }
    }

    public func commitComposition() -> String? {
        let raw = base.rawInput
        guard let committed = commitHighlighted() else { return nil }
        if !raw.isEmpty, scheme.isPinyin, !base.snapshot().isComposing {
            otherPicked?(committed.trimmingCharacters(in: .whitespaces), raw)
        }
        return committed
    }

    func withoutTypedMark(_ committed: String) -> String {
        guard markTyped, let mark = committed.last, !mark.isLetter, !mark.isNumber else { return committed }
        let rest = committed.dropLast()
        return String("…—".contains(mark) && rest.last == mark ? rest.dropLast() : rest)
    }

    private func lettersPlace(_ typed: String) -> LettersAsTyped.Place? {
        if let placed = lettersPlaced, placed.typed == typed { return placed.place }
        let place = lettersAsTyped?(typed)?.place
        lettersPlaced = (typed, place, false)
        return place
    }

    func matches(_ typed: String) -> [(key: String, word: String)] {
        var low = 0, high = index.count
        while low < high {
            let middle = (low + high) / 2
            if index[middle].key < typed { low = middle + 1 } else { high = middle }
        }
        var out: [(key: String, word: String)] = []
        for item in index[low...] {
            guard item.key.hasPrefix(typed) else { break }
            if item.key == typed || typed.count >= EnglishWords.minPrefix { out.append(item) }
        }
        return out.sorted { $0.key.count != $1.key.count ? $0.key.count < $1.key.count : $0.key < $1.key }
    }
}
