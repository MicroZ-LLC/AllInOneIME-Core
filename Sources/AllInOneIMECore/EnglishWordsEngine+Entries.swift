import Foundation

extension EnglishWordsEngine {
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

    func clearForOwnWord(_ word: String) {
        base.otherWordPicked(word)
        base.clearComposition()
    }

    public func otherWordPicked(_ text: String) {
        if !base.rawInput.isEmpty { candidatePicked?(text, base.rawInput) }
        base.otherWordPicked(text)
    }

    static func isWord(_ entry: Entry) -> Bool {
        if case .word = entry { return true }
        return false
    }

    static func text(of entry: Entry, in snap: EngineSnapshot) -> String {
        switch entry {
        case let .base(i): return snap.candidates[i].text
        case let .word(word): return word
        }
    }

    static func isLibrimes(_ entries: [Entry], of snap: EngineSnapshot) -> Bool {
        entries.count == snap.candidates.count && !entries.contains(where: isWord)
    }
}
