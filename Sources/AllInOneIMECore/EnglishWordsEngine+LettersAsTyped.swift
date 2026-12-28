import Foundation

extension EnglishWordsEngine {
    func lettersInPlace(_ entries: [Entry], _ typed: String, _ snap: EngineSnapshot, raw: String) -> [Entry] {
        guard let place = lettersAsTyped?(typed)?.place else { return entries }
        let at = entries.firstIndex { isTyped($0, typed, snap) }
        if at == 0, place != .afterTheFirst { return entries }
        guard at != nil || entries.count < 10 else { return entries }
        var rest = entries
        let word = at.map { Self.text(of: rest.remove(at: $0), in: snap) } ?? raw
        rest.insert(.word(word), at: place == .first ? 0 : min(1, rest.count))
        return rest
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
