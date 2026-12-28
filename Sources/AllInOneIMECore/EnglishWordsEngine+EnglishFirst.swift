import Foundation

extension EnglishWordsEngine {
    public static let maxPerPage = 3
    public static let maxSkipped = 5
    public static let maxReturned = 10

    func englishFirst(_ entries: [Entry], _ snap: EngineSnapshot, raw: String) -> [Entry] {
        if raw.isEmpty { lettersPlaced = nil }
        guard scheme == .full, snap.isComposing, !snap.isAsciiMode, !raw.isEmpty,
            raw.allSatisfy({ $0.isASCII && $0.isLetter }), nothingPicked(snap, raw: raw)
        else { return entries }
        let typed = raw.lowercased()
        let placed = !snap.caretInside && !removedKeys.contains(typed)
        guard placed, snap.pageNumber == 0 else { return lettersInPlace(entries, typed, snap, raw: raw, placed: placed) }
        let shown = typedFirst(entries, typed, snap, raw: raw, afterEnglish: englishBefore)
        let alone = englishBefore ? typedFirst(entries, typed, snap, raw: raw, afterEnglish: false) : shown
        let rows = lettersInPlace(shown, typed, snap, raw: raw, placed: placed)
        lettersPlaced?.first = alone.first.map { Self.text(of: $0, in: snap) } == raw
        return rows
    }

    private func typedFirst(
        _ entries: [Entry], _ typed: String, _ snap: EngineSnapshot, raw: String, afterEnglish: Bool
    ) -> [Entry] {
        guard let first = entries.first, !isTyped(first, typed, snap) else { return entries }
        let pinyin = !afterEnglish && Pinyin.isPinyin(typed, fuzzy: fuzzyPinyin, scheme: scheme)
        guard !pinyin || outweighs(Self.text(of: first, in: snap), typed: typed) else { return entries }
        if let at = entries.firstIndex(where: { isTyped($0, typed, snap) }) {
            var rest = entries
            let word = Self.text(of: rest.remove(at: at), in: snap)
            return [.word(word)] + rest
        }
        guard afterEnglish || pinyin, entries.count < 10, made.keys.contains(typed) || dictionary.contains(typed) else { return entries }
        let offered = index.first { $0.key == typed }?.word
        return [.word(offered ?? raw)] + entries
    }

    func isTyped(_ entry: Entry, _ typed: String, _ snap: EngineSnapshot) -> Bool {
        let text = Self.text(of: entry, in: snap)
        return text.allSatisfy(\.isASCII) && EnglishWords.key(text) == typed
    }

    func clearForOwnWord() {
        base.otherWordPicked()
        base.clearComposition()
    }

    public func otherWordPicked() { replacementPicked("") }

    func replacementPicked(_ phrase: String) {
        if !base.rawInput.isEmpty { otherPicked?(phrase, base.rawInput) }
        base.otherWordPicked()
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
