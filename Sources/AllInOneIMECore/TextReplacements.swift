import Foundation

public struct TextReplacements: Sendable {
    private struct Entry: Sendable {
        let shortcut: String
        let phrase: String
    }

    private let byLetters: [String: [Entry]]

    public init(_ list: [String: String]) {
        var byLetters: [String: [Entry]] = [:]
        for (shortcut, phrase) in list where Self.offers(shortcut, phrase) {
            byLetters[shortcut.lowercased(), default: []].append(Entry(shortcut: shortcut, phrase: phrase))
        }
        self.byLetters = byLetters.mapValues { $0.sorted { $0.shortcut < $1.shortcut } }
    }

    static func offers(_ shortcut: String, _ phrase: String) -> Bool {
        !shortcut.isEmpty && shortcut.allSatisfy { $0.isASCII && $0.isLetter }
            && !phrase.isEmpty && phrase != shortcut && phrase.count <= Composer.maxNoteLength
    }

    public func phrase(for typed: String) -> String? {
        guard !byLetters.isEmpty, let entries = byLetters[typed.lowercased()] else { return nil }
        return (entries.first { $0.shortcut == typed } ?? entries.first)?.phrase
    }
}

public final class TextReplacementsEngine: PinyinEngine {
    public let base: EnglishWordsEngine
    private let read: () -> [String: String]
    private var list: TextReplacements?
    private var chosen = false
    private var picked: String?

    init(base: EnglishWordsEngine, read: @escaping () -> [String: String]) {
        self.base = base
        self.read = read
    }

    public var language: Language { base.language }
    public var rawInput: String { base.rawInput }
    public func apart(_ text: String) -> String { base.apart(text) }

    private struct Shown {
        let phrase: String
        let place: Int
        let snap: EngineSnapshot
        let keys: PickKeys
        func highlighted(_ chosen: Bool) -> Bool { chosen || place == 0 }
    }

    private func shown() -> Shown? { shown(on: base.snapshot()) }

    private func shown(on snap: EngineSnapshot) -> Shown? {
        guard let phrase = list?.phrase(for: base.rawInput) else { return nil }
        guard snap.isComposing, !snap.isAsciiMode, snap.pageNumber == 0, !snap.caretInside, !snap.preedit.containsHan
        else { return nil }
        return Shown(
            phrase: phrase, place: snap.candidates.isEmpty ? 0 : 1, snap: snap,
            keys: PickKeys(snap.candidates, zhuyin: base.scheme == .zhuyin))
    }

    public func candidatePage(_ number: Int) -> EngineSnapshot? {
        guard let page = base.candidatePage(number) else { return nil }
        guard let shown = shown(on: page) else { return page }
        var added = adding(shown)
        added.highlighted = 0
        return added
    }

    public func snapshot() -> EngineSnapshot {
        guard let shown = shown() else { return base.snapshot() }
        var snap = adding(shown)
        let at = shown.snap.highlighted
        snap.highlighted = shown.highlighted(chosen) ? shown.place : at < shown.place ? at : at + 1
        return snap
    }

    private func adding(_ shown: Shown) -> EngineSnapshot {
        var snap = shown.snap
        snap.candidates.insert(EngineCandidate(label: "", text: SessionText.selectionPreview(shown.phrase)), at: shown.place)
        if shown.keys != .own {
            snap.candidates = snap.candidates.enumerated().map { place, row in
                EngineCandidate(label: shown.keys.label(place), text: row.text, comment: row.comment)
            }
        }
        return snap
    }

    public func processKey(_ keycode: Int32, mask: Int32) -> Bool {
        if base.rawInput.isEmpty { (list, chosen) = (nil, false) }
        if let shown = shown(), let handled = onPage(keycode, mask: mask, shown) { return handled }
        chosen = false
        let handled = base.processKey(keycode, mask: mask)
        if list == nil, !base.rawInput.isEmpty { list = TextReplacements(read()) }
        return handled
    }

    private func onPage(_ keycode: Int32, mask: Int32, _ shown: Shown) -> Bool? {
        if let place = shown.keys.place(of: keycode, mask: mask) {
            if place == shown.place { return pick(shown.phrase) }
            guard place > shown.place, place - 1 < shown.snap.candidates.count,
                let key = shown.keys.key(for: place - 1)
            else { return nil }
            chosen = false
            return base.processKey(key, mask: mask)
        }
        if chosen, Self.putsInBeforeItsMark(keycode, mask: mask, scheme: base.scheme) {
            if let character = Self.character(of: shown.phrase, for: keycode, mask: mask, scheme: base.scheme) {
                return pick(character)
            }
            return pick(shown.phrase, then: keycode, mask: mask)
        }
        guard mask == 0 else { return nil }
        switch keycode {
        case RimeKey.returnKey, RimeKey.tab:
            return shown.highlighted(chosen) ? pick(shown.phrase) : nil
        case RimeKey.space:
            return shown.highlighted(chosen) && base.scheme != .zhuyin ? pick(shown.phrase) : nil
        case RimeKey.down, RimeKey.up:
            return move(down: keycode == RimeKey.down, shown)
        default:
            return nil
        }
    }

    private func move(down: Bool, _ shown: Shown) -> Bool? {
        guard shown.place > 0 else { return true }
        if chosen {
            if !down { chosen = false }
            guard down, shown.snap.candidates.count > 1 || !shown.snap.isLastPage else { return true }
            chosen = false
            return base.processKey(RimeKey.down, mask: 0)
        }
        switch (down, shown.snap.highlighted) {
        case (true, 0):
            chosen = true
            return true
        case (false, 1):
            let handled = base.processKey(RimeKey.up, mask: 0)
            chosen = base.snapshot().highlighted == 0
            return handled
        default:
            return nil
        }
    }

    static func putsInBeforeItsMark(_ keycode: Int32, mask: Int32, scheme: PinyinScheme) -> Bool {
        guard mask & ~RimeKey.shiftMask == 0 else { return false }
        return (EnglishWordsEngine.isPunctuation(keycode) || mask == 0 && EnglishWordsEngine.isBracket(keycode))
            && !scheme.typesWith(keycode, mask: mask)
    }

    static func character(of phrase: String, for keycode: Int32, mask: Int32, scheme: PinyinScheme) -> String? {
        guard mask == 0, EnglishWordsEngine.isBracket(keycode), scheme.isPinyin, phrase.containsHan else { return nil }
        let text = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        return (keycode == 0x5B ? text.first : text.last).map(String.init)
    }

    private func pick(_ phrase: String, then keycode: Int32? = nil, mask: Int32 = 0) -> Bool {
        base.replacementPicked(phrase)
        base.clearComposition()
        (picked, chosen) = ((base.takeCommit() ?? "") + phrase, false)
        guard let keycode else { return true }
        return base.processKey(keycode, mask: mask)
    }

    public func takeCommit() -> String? {
        guard let phrase = picked else { return base.takeCommit() }
        picked = nil
        return phrase + (base.takeCommit() ?? "")
    }

    public func selectCandidate(onPage index: Int) -> Bool {
        guard let shown = shown() else { return base.selectCandidate(onPage: index) }
        if index == shown.place { return pick(shown.phrase) }
        chosen = false
        return base.selectCandidate(onPage: index > shown.place ? index - 1 : index)
    }

    public func deleteCandidate(onPage index: Int) -> Bool {
        guard let shown = shown() else { return base.deleteCandidate(onPage: index) }
        guard index != shown.place else { return false }
        chosen = false
        return base.deleteCandidate(onPage: index > shown.place ? index - 1 : index)
    }

    public func commitComposition() -> String? {
        if chosen, let shown = shown() {
            _ = pick(shown.phrase)
            return takeCommit()
        }
        chosen = false
        return base.commitComposition()
    }

    public func placeCaret(atLetter letter: Int) -> Bool {
        chosen = false
        return base.placeCaret(atLetter: letter)
    }

    public func clearComposition() {
        chosen = false
        base.clearComposition()
    }

    public func selectSchema(_ id: String) -> Bool {
        chosen = false
        return base.selectSchema(id)
    }

    public func setRemovedCandidates(_ texts: [String]) { base.setRemovedCandidates(texts) }
    public func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
    public func forgetTypedDigit() { base.forgetTypedDigit() }
    public func otherWordPicked() { base.otherWordPicked() }
}

enum PickKeys: Equatable {
    case digits, shiftedDigits, own

    private static let shifted = Array("@#$%")

    init(_ rows: [EngineCandidate], zhuyin: Bool) {
        let keys: PickKeys = zhuyin ? .shiftedDigits : .digits
        let numbered = rows.count < 10 && rows.enumerated().allSatisfy { $0.element.label == keys.label($0.offset) }
        self = numbered ? keys : .own
    }

    func label(_ place: Int) -> String {
        let digit = String((place + 1) % 10), picks = (1...Self.shifted.count).contains(place)
        switch self {
        case .digits: return digit
        case .shiftedDigits: return picks ? "⇧" + digit : ""
        case .own: return ""
        }
    }

    func place(of keycode: Int32, mask: Int32) -> Int? {
        switch self {
        case .digits:
            guard mask == 0, (0x30...0x39).contains(keycode) else { return nil }
            return keycode == 0x30 ? 9 : Int(keycode - 0x31)
        case .shiftedDigits:
            guard mask == RimeKey.shiftMask, let scalar = Unicode.Scalar(UInt32(keycode)) else { return nil }
            return Self.shifted.firstIndex(of: Character(scalar)).map { $0 + 1 }
        case .own:
            return nil
        }
    }

    func key(for place: Int) -> Int32? {
        guard (0..<10).contains(place) else { return nil }
        switch self {
        case .digits: return place == 9 ? 0x30 : 0x31 + Int32(place)
        case .shiftedDigits:
            guard (1...Self.shifted.count).contains(place) else { return nil }
            return Self.shifted[place - 1].unicodeScalars.first.map { Int32($0.value) }
        case .own: return nil
        }
    }
}

extension Composer {
    func shown(_ engine: PinyinEngine?) -> PinyinEngine? {
        if let level = engine as? EnglishWordsEngine {
            let own = Set(level.removedCandidates)
            level.removedCandidates += removedKept.filter { !own.contains($0) }
            removedKept = level.removedCandidates
            return replacing(level)
        }
        guard let engine, !(engine is LatinEngine), !(engine is TextReplacementsEngine) else { return engine }
        return replacing(EnglishWordsEngine(base: engine, dictionary: EnglishDictionary([]), removedCandidates: removedKept))
    }

    private func replacing(_ level: EnglishWordsEngine) -> TextReplacementsEngine {
        TextReplacementsEngine(base: level) { [weak self] in self?.textReplacements() ?? [:] }
    }
}
