import Foundation

extension EnglishWordsEngine {
    public static let maxPerPage = 3
    public static let maxSkipped = 5
    public static let maxReturned = 10

    func englishFirst(_ entries: [Entry], _ snap: EngineSnapshot, raw: String) -> [Entry] {
        guard scheme == .full, snap.isComposing, !snap.isAsciiMode, snap.pageNumber == 0, !raw.isEmpty,
            raw.allSatisfy({ $0.isASCII && $0.isLetter }), nothingPicked(snap, raw: raw), !snap.caretInside
        else { return entries }
        let typed = raw.lowercased()
        func isTyped(_ entry: Entry) -> Bool {
            let text = Self.text(of: entry, in: snap)
            return text.allSatisfy(\.isASCII) && EnglishWords.key(text) == typed
        }
        guard !removedKeys.contains(typed), let first = entries.first, !isTyped(first) else { return entries }
        let ordered = typedFirst(entries, snap, raw: raw, isTyped)
        guard lettersAsTyped?(typed) != nil, isWord(typed), ordered.count < 10, !ordered.contains(where: isTyped) else {
            return ordered
        }
        return [first, .word(wordTyped(raw))] + ordered.dropFirst()
    }

    private func isWord(_ typed: String) -> Bool { made.keys.contains(typed) || dictionary.contains(typed) }

    private func wordTyped(_ raw: String) -> String { index.first { $0.key == raw.lowercased() }?.word ?? raw }

    private func typedFirst(_ entries: [Entry], _ snap: EngineSnapshot, raw: String, _ isTyped: (Entry) -> Bool) -> [Entry] {
        let typed = raw.lowercased()
        guard let first = entries.first else { return entries }
        let settled = settledOrder(typed)
        guard settled != false else { return entries }
        let pinyin = !englishBefore && Pinyin.isPinyin(typed, fuzzy: fuzzyPinyin, scheme: scheme)
        guard settled == true || !pinyin || outweighs(Self.text(of: first, in: snap), typed: typed) else { return entries }
        if let at = entries.firstIndex(where: isTyped) {
            var rest = entries
            let word = Self.text(of: rest.remove(at: at), in: snap)
            return [.word(word)] + rest
        }
        guard settled == true || englishBefore || pinyin, entries.count < 10, isWord(typed) else { return entries }
        return [.word(wordTyped(raw))] + entries
    }

    private func outweighs(_ guess: String, typed: String) -> Bool {
        guess.count >= 3 && guess.unicodeScalars.allSatisfy(\.properties.isIdeographic)
            && typed.contains(where: { "aeiou".contains($0) }) && dictionary.contains(typed)
            && !Pinyin.isWholeSyllables(typed, fuzzy: fuzzyPinyin, scheme: scheme)
    }

    func spaced(_ committed: String) -> String {
        let picked = picksShown
        picksShown = false
        let parted = picked ? apart(committed) : committed
        if parted != committed {
            mixed.committed(committed, picked: true, spaced: false)
            return parted
        }
        let spaced = picked && scheme.isPinyin && mixed.wants?(committed) == true
        mixed.committed(committed, picked: picked, spaced: spaced)
        return spaced ? " " + committed : committed
    }

    public func apart(_ text: String) -> String {
        guard spaceBefore, scheme == .full, let first = text.first, first.isASCII, first.isLetter, !text.containsHan else { return text }
        return " " + text
    }

    static func picksShown(_ keycode: Int32, mask: Int32) -> Bool {
        guard mask & ~RimeKey.shiftMask == 0 else { return false }
        return keycode == RimeKey.space || (0x30...0x39).contains(keycode) || isPunctuation(keycode)
            || mask == 0 && isBracket(keycode)
    }
}

extension Pinyin {
    static func isWholeSyllables(_ letters: String, fuzzy: [String], scheme: PinyinScheme) -> Bool {
        let reading = reading(fuzzy: fuzzy, scheme: scheme)
        return splits(Array(letters), reading, allowing: { reading.spellings.contains($0) })
    }
}
