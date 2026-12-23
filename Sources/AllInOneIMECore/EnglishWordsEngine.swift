import Foundation

public final class EnglishWordsEngine: PinyinEngine {
    public let base: PinyinEngine
    public let dictionary: EnglishDictionary
    public var words: [String] {
        get { made.words }
        set {
            guard newValue != made.words else { return }
            made = Words(newValue)
        }
    }
    public var made: Words
    public var keys: Set<String> { made.keys }
    public var removedCandidates: [String] {
        didSet {
            guard removedCandidates != oldValue else { return }
            removed = Set(removedCandidates)
            removedKeys = RemovedCandidates.keys(removedCandidates)
            base.setRemovedCandidates(removedCandidates)
        }
    }
    public private(set) var removedKeys: Set<String>
    public var rawCommitted: ((String) -> Void)?
    public var fuzzyPinyin: [String] = []
    public private(set) var scheme: PinyinScheme = .full
    public var englishBefore = false
    public var spaceBefore = false
    var picksShown = false
    public static let maxPerPage = 3
    public static let maxSkipped = 5
    public static let maxReturned = 10

    var index: [(key: String, word: String)] { made.index }
    private var removed: Set<String>
    enum Entry: Equatable {
        case base(Int)
        case word(String)
    }
    private var cursor: Int?
    var laidOutFor: String?
    private var pagedBack = false
    private var picked: String?
    private var rawBefore: String?

    public init(base: PinyinEngine, dictionary: EnglishDictionary, words: [String] = [], removedCandidates: [String] = []) {
        self.base = base
        self.dictionary = dictionary
        made = Words(words)
        self.removedCandidates = removedCandidates
        removed = Set(removedCandidates)
        removedKeys = RemovedCandidates.keys(removedCandidates)
        base.setRemovedCandidates(removedCandidates)
    }

    public var language: Language { base.language }
    public var rawInput: String { base.rawInput }

    public func selectSchema(_ id: String) -> Bool {
        let selected = base.selectSchema(id)
        if selected { scheme = PinyinScheme(rawValue: id) ?? .full }
        (cursor, laidOutFor, rawBefore) = (nil, nil, nil)
        return selected
    }

    private func layout(_ snap: EngineSnapshot, raw: String) -> [Entry] {
        englishFirst(withWords(snap, raw: raw), snap, raw: raw)
    }

    private func withWords(_ snap: EngineSnapshot, raw: String) -> [Entry] {
        let rime = removed.isEmpty ? snap.candidates.indices.map(Entry.base)
            : snap.candidates.indices.filter { !removed.contains(snap.candidates[$0].text) }.map(Entry.base)
        guard snap.isComposing, !snap.isAsciiMode, snap.pageNumber == 0, !index.isEmpty, scheme.isPinyin else { return rime }
        guard !raw.isEmpty, raw.allSatisfy({ $0.isASCII && $0.isLetter }),
              nothingPicked(snap, raw: raw), !snap.caretInside,
              snap.candidates.enumerated().allSatisfy({ $0.element.label == String(($0.offset + 1) % 10) }),
              snap.candidates.count + Self.maxPerPage <= 10 else { return rime }
        let typed = raw.lowercased()
        let words = matches(typed)
        guard !words.isEmpty else { return rime }
        let shown = Set(snap.candidates.map { $0.text.lowercased() })
        var found: [(key: String, word: String)] = []
        for match in words where !shown.contains(match.word.lowercased()) && !dictionary.contains(match.key)
            && !removedKeys.contains(match.key) {
            found.append(match)
            if found.count == Self.maxPerPage { break }
        }
        guard !found.isEmpty else { return rime }
        let pinyin = Pinyin.isPinyin(typed, fuzzy: fuzzyPinyin, scheme: scheme)
        let maybePinyin = pinyin || Pinyin.endsInASpellingBegun(typed, fuzzy: fuzzyPinyin, scheme: scheme)
        var before = [[Entry]](repeating: [], count: rime.count + 1)
        for match in found {
            let place = match.key == typed ? (pinyin ? 1 : 0) : (maybePinyin ? rime.count : 1)
            before[min(place, rime.count)].append(.word(match.word))
        }
        return rime.indices.flatMap { before[$0] + [rime[$0]] } + before[rime.count]
    }

    func nothingPicked(_ snap: EngineSnapshot, raw: String) -> Bool {
        scheme.isShuangpin ? !snap.preedit.containsHan : snap.preedit.filter { $0 != " " } == raw
    }

    private func matches(_ typed: String) -> [(key: String, word: String)] {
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

    private func current() -> (snap: EngineSnapshot, entries: [Entry]) {
        let snap = base.snapshot()
        let raw = base.rawInput
        let entries = layout(snap, raw: raw)
        let laidOut = laidOutKey(snap, raw: raw)
        if laidOut != laidOutFor {
            laidOutFor = laidOut
            cursor = entries.first.map(Self.isWord) == true ? 0 : nil
        }
        if let at = cursor, !(entries.indices.contains(at) && Self.isWord(entries[at])) { cursor = nil }
        return (snap, entries)
    }

    private func laidOutKey(_ snap: EngineSnapshot, raw: String) -> String {
        let preedit = scheme.isShuangpin ? String(snap.preedit.unicodeScalars.filter { $0.properties.isIdeographic })
            : snap.preedit.filter { $0 != " " }
        return "\(raw)\u{0}\(snap.pageNumber)\u{0}\(preedit)\u{0}\(snap.caretInside)"
    }

    private static func isWord(_ entry: Entry) -> Bool {
        if case .word = entry { return true }
        return false
    }

    static func text(of entry: Entry, in snap: EngineSnapshot) -> String {
        switch entry {
        case let .base(i): return snap.candidates[i].text
        case let .word(word): return word
        }
    }

    private static func isLibrimes(_ entries: [Entry], of snap: EngineSnapshot) -> Bool {
        entries.count == snap.candidates.count && !entries.contains(where: isWord)
    }

    private func highlighted(_ snap: EngineSnapshot, _ entries: [Entry]) -> Int? {
        if let cursor { return cursor }
        if let at = entries.firstIndex(of: .base(snap.highlighted)) { return at }
        func place(_ entry: Entry) -> Int? { if case let .base(i) = entry { return i } else { return nil } }
        return entries.firstIndex { place($0).map { $0 > snap.highlighted } ?? false }
            ?? entries.lastIndex { place($0) != nil } ?? entries.indices.first
    }

    public func snapshot() -> EngineSnapshot {
        let (shown, entries) = current()
        var snap = shown
        guard !Self.isLibrimes(entries, of: snap) else { return snap }
        let rime = snap.candidates
        snap.candidates = entries.enumerated().map { place, entry in
            let label = String((place + 1) % 10)
            switch entry {
            case let .base(i): return EngineCandidate(label: label, text: rime[i].text, comment: rime[i].comment)
            case let .word(word): return EngineCandidate(label: label, text: word)
            }
        }
        if let cursor {
            snap.highlighted = cursor
            snap.preedit = base.rawInput
            snap.cursor = snap.preedit.count
        } else {
            snap.highlighted = highlighted(shown, entries) ?? 0
        }
        return snap
    }

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        let raw = base.rawInput
        if !raw.isEmpty { rawBefore = raw }
        picksShown = Self.picksShown(keycode, mask: mask)
        if let handled = onPage(keycode, mask: mask) { return handled }
        let arrow = (keycode == RimeKey.up || keycode == RimeKey.down) && mask == 0
        guard arrow, keycode == RimeKey.up else { return changing(arrow: arrow) { base.processKey(keycode, mask: mask) } }
        let page = base.snapshot().pageNumber
        let handled = changing(arrow: true) { base.processKey(keycode, mask: mask) }
        if base.snapshot().pageNumber < page { highlightLastShown() }
        return handled
    }

    private func highlightLastShown() {
        let snap = base.snapshot(), raw = base.rawInput
        let entries = layout(snap, raw: raw)
        laidOutFor = laidOutKey(snap, raw: raw)
        cursor = nil
        guard let last = entries.indices.last else { return }
        switch entries[last] {
        case .word:
            cursor = last
        case let .base(i):
            highlightBase(i)
            laidOutFor = laidOutKey(base.snapshot(), raw: raw)
        }
    }

    private func onPage(_ keycode: Int32, mask: Int32) -> Bool? {
        guard mask & ~RimeKey.shiftMask == 0 else { return nil }
        if scheme == .zhuyin, mask != 0 || keycode != RimeKey.up && keycode != RimeKey.down { return nil }
        if scheme.typesWith(keycode, mask: mask) { return nil }
        let (snap, entries) = current()
        if let at = highlighted(snap, entries), case let .base(i) = entries[at],
           Self.putsInWhole(snap.candidates[i].text, before: keycode, mask: mask, scheme: scheme) {
            highlightBase(i)
            let text = base.commitComposition() ?? ""
            return pick(text, then: keycode, mask: mask)
        }
        guard !Self.isLibrimes(entries, of: snap) else { return nil }
        guard let at = highlighted(snap, entries) else { return nothingShown(keycode, mask: mask) }
        let word: String? = cursor.flatMap { if case let .word(word) = entries[$0] { return word } else { return nil } }
        if mask == RimeKey.shiftMask {
            guard keycode == RimeKey.space || Self.isPunctuation(keycode) else { return nil }
            guard let word else { return toLibrime(highlighting: entries[at]) }
            if keycode == RimeKey.space { return pick(word) }
            return pick(word, then: keycode, mask: mask)
        }
        switch keycode {
        case RimeKey.down: return move(to: at + 1, in: entries, snap)
        case RimeKey.up: return move(to: at - 1, in: entries, snap)
        case RimeKey.space:
            guard let word else { return toLibrime(highlighting: entries[at]) }
            return pick(word)
        case 0x30...0x39:
            let place = keycode == 0x30 ? 9 : Int(keycode - 0x31)
            if entries.indices.contains(place) { return select(entries[place]) }
            return place >= snap.candidates.count ? toLibrime(highlighting: entries[at]) : true
        default:
            guard Self.isPunctuation(keycode) || Self.isBracket(keycode) else { return nil }
            guard let word else { return toLibrime(highlighting: entries[at]) }
            return pick(word, then: keycode, mask: mask)
        }
    }

    private func toLibrime(highlighting entry: Entry) -> Bool? {
        if case let .base(i) = entry { highlightBase(i) }
        return nil
    }

    private func nothingShown(_ keycode: Int32, mask: Int32) -> Bool? {
        if keycode == RimeKey.space { return base.processKey(RimeKey.returnKey, mask: 0) }
        if Self.isPunctuation(keycode) {
            _ = base.processKey(RimeKey.returnKey, mask: 0)
            return base.processKey(keycode, mask: mask)
        }
        return mask == 0 && ((0x30...0x39).contains(keycode) || Self.isBracket(keycode)) ? true : nil
    }

    private func move(to place: Int, in entries: [Entry], _ snap: EngineSnapshot) -> Bool? {
        if place < 0 {
            guard snap.pageNumber > 0 else { return cursor == nil && entries.first == .base(snap.highlighted) ? nil : true }
            cursor = nil
            highlightBase(0)
            return nil
        }
        guard place < entries.count else {
            cursor = nil
            if !snap.candidates.isEmpty { highlightBase(snap.candidates.count - 1) }
            return nil
        }
        switch entries[place] {
        case .word:
            cursor = place
        case let .base(i):
            cursor = nil
            highlightBase(i)
        }
        return true
    }

    private func highlightBase(_ i: Int) {
        for _ in 0..<10 {
            let now = base.snapshot().highlighted
            guard now != i else { return }
            _ = base.processKey(now < i ? RimeKey.down : RimeKey.up, mask: 0)
        }
    }

    func changing(arrow: Bool = false, _ change: () -> Bool) -> Bool {
        guard !removed.isEmpty else { return change() }
        let page = base.snapshot().pageNumber
        let done = change()
        skipEmptyPages(from: page, arrow: arrow)
        return done
    }

    private func skipEmptyPages(from before: Int, arrow: Bool = false) {
        var snap = base.snapshot()
        if snap.pageNumber != before { pagedBack = snap.pageNumber < before }
        var skipped = false
        var lowest = snap.pageNumber
        func empty() -> Bool { snap.isComposing && !snap.candidates.isEmpty && layout(snap, raw: base.rawInput).isEmpty }
        func turn(back: Bool) -> Bool {
            _ = base.processKey(back ? RimeKey.pageUp : RimeKey.pageDown, mask: 0)
            let next = base.snapshot()
            guard next.pageNumber != snap.pageNumber else { return false }
            snap = next
            lowest = min(lowest, snap.pageNumber)
            skipped = true
            return true
        }
        for _ in 0..<Self.maxSkipped {
            guard empty() else { break }
            if snap.pageNumber == 0 { pagedBack = false }
            guard pagedBack || !snap.isLastPage else { break }
            guard turn(back: pagedBack) else { break }
        }
        if empty(), !pagedBack, snap.isLastPage, lowest > 0 {
            pagedBack = true
            for _ in 0..<(snap.pageNumber - lowest + Self.maxSkipped) {
                guard turn(back: true), empty(), snap.pageNumber > 0 else { break }
            }
        }
        guard arrow, skipped, !snap.candidates.isEmpty else { return }
        highlightBase(pagedBack ? snap.candidates.count - 1 : 0)
    }

    private func select(_ entry: Entry) -> Bool {
        switch entry {
        case let .word(word): return pick(word)
        case let .base(i): return changing { base.selectCandidate(onPage: i) }
        }
    }

    private func pick(_ word: String, then keycode: Int32? = nil, mask: Int32 = 0) -> Bool {
        base.clearComposition()
        picked = (picked ?? "") + word
        cursor = nil
        rawBefore = nil
        guard let keycode else { return true }
        return base.processKey(keycode, mask: mask)
    }

    public func takeCommit() -> String? {
        let committed = base.takeCommit()
        if let word = picked {
            picked = nil
            return spaced(word + (committed ?? ""))
        }
        if let committed, let before = rawBefore, committed == before, !base.snapshot().isComposing, scheme.isPinyin {
            rawCommitted?(committed)
        }
        if committed != nil { rawBefore = nil }
        return committed.map(spaced)
    }

    public func selectCandidate(onPage index: Int) -> Bool {
        picksShown = true
        let raw = base.rawInput
        if !raw.isEmpty { rawBefore = raw }
        let (snap, entries) = current()
        guard !Self.isLibrimes(entries, of: snap) else { return changing { base.selectCandidate(onPage: index) } }
        guard entries.indices.contains(index) else { return false }
        return select(entries[index])
    }

    public func deleteCandidate(onPage index: Int) -> Bool {
        let (snap, entries) = current()
        guard entries.indices.contains(index) else { return false }
        let shown = entries.map { Self.text(of: $0, in: snap) }
        let at = highlighted(snap, entries) ?? index
        if case let .base(i) = entries[index] { _ = base.deleteCandidate(onPage: i) }
        removedCandidates = RemovedCandidates.adding(shown[index], to: removedCandidates)
        let page = returnToPage(snap.pageNumber)
        pagedBack = false
        skipEmptyPages(from: page)
        let near = Array(shown[(index + 1)...]) + shown[..<index].reversed()
        let now = base.snapshot().pageNumber
        highlight(at == index ? near : [shown[at]] + near, row: at == index && now == snap.pageNumber ? index : nil,
                  orLast: now < snap.pageNumber)
        return true
    }

    private func returnToPage(_ page: Int) -> Int {
        var snap = base.snapshot()
        for _ in 0..<min(page, Self.maxReturned) {
            guard snap.isComposing, snap.pageNumber < page, !snap.isLastPage else { break }
            _ = base.processKey(RimeKey.pageDown, mask: 0)
            let next = base.snapshot()
            guard next.pageNumber != snap.pageNumber else { break }
            snap = next
        }
        return snap.pageNumber
    }

    private func highlight(_ texts: [String], row: Int? = nil, orLast last: Bool) {
        let snap = base.snapshot(), raw = base.rawInput
        let entries = layout(snap, raw: raw)
        laidOutFor = laidOutKey(snap, raw: raw)
        cursor = entries.first.map(Self.isWord) == true ? 0 : nil
        let shown = entries.map { Self.text(of: $0, in: snap) }
        guard let place = row.flatMap({ shown.indices.contains($0) ? $0 : nil })
            ?? texts.lazy.compactMap({ shown.firstIndex(of: $0) }).first ?? (last ? shown.indices.last : nil)
        else { return }
        switch entries[place] {
        case .word:
            cursor = place
        case let .base(i):
            cursor = nil
            guard highlighted(snap, entries) != place else { return }
            highlightBase(i)
            laidOutFor = laidOutKey(base.snapshot(), raw: raw)
        }
    }

    public func commitComposition() -> String? {
        let (snap, entries) = current()
        if let cursor, case let .word(word) = entries[cursor] {
            _ = pick(word)
            return takeCommit().map(apart)
        }
        rawBefore = nil
        if !Self.isLibrimes(entries, of: snap) {
            guard let at = highlighted(snap, entries) else {
                _ = base.processKey(RimeKey.returnKey, mask: 0)
                return takeCommit().map(apart)
            }
            _ = toLibrime(highlighting: entries[at])
        }
        return base.commitComposition().map(apart)
    }

    public func clearComposition() {
        cursor = nil
        rawBefore = nil
        base.clearComposition()
    }

    public func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
}
