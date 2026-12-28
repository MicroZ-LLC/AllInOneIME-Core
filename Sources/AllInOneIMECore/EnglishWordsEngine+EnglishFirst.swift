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
        guard !removedKeys.contains(typed), !entries.isEmpty else { return entries }
        let ordered = orderedByUse(entries, typed, snap, raw: raw)
        lettersPutFirst = isTyped(ordered[0], typed, snap) ? typed : nil
        return ordered
    }

    private func orderedByUse(_ entries: [Entry], _ typed: String, _ snap: EngineSnapshot, raw: String) -> [Entry] {
        let at = entries.firstIndex { isTyped($0, typed, snap) }
        let ordered = at == 0 ? entries : typedFirst(entries, at: at, snap, raw: raw)
        guard let kept = lettersAsTyped?(typed), at != nil || isWord(typed) && entries.count < 10,
            kept.comeFirst != nil || !isTyped(ordered[0], typed, snap)
        else { return ordered }
        var rest = entries
        let word = at.map { Self.text(of: rest.remove(at: $0), in: snap) } ?? wordTyped(raw)
        rest.insert(.word(word), at: kept.comeFirst == true ? 0 : min(1, rest.count))
        return rest
    }

    private func isTyped(_ entry: Entry, _ typed: String, _ snap: EngineSnapshot) -> Bool {
        let text = Self.text(of: entry, in: snap)
        return text.allSatisfy(\.isASCII) && EnglishWords.key(text) == typed
    }

    private func isWord(_ typed: String) -> Bool { made.keys.contains(typed) || dictionary.contains(typed) }

    private func wordTyped(_ raw: String) -> String { index.first { $0.key == raw.lowercased() }?.word ?? raw }

    private func typedFirst(_ entries: [Entry], at: Int?, _ snap: EngineSnapshot, raw: String) -> [Entry] {
        let typed = raw.lowercased()
        let pinyin = !englishBefore && Pinyin.isPinyin(typed, fuzzy: fuzzyPinyin, scheme: scheme)
        guard !pinyin || outweighs(Self.text(of: entries[0], in: snap), typed: typed) else { return entries }
        if let at {
            var rest = entries
            let word = Self.text(of: rest.remove(at: at), in: snap)
            return [.word(word)] + rest
        }
        guard englishBefore || pinyin, entries.count < 10, isWord(typed) else { return entries }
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
