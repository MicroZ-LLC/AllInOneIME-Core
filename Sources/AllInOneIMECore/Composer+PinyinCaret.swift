import Foundation

extension Composer {
    enum CandidateKey {
        case send(Key)
        case done([Effect])
    }

    var hasPinyinCaret: Bool {
        guard let engine, engine.language == .chinese else { return false }
        return engineState.isComposing && !isLevelTwo && (oneAt == nil || oneAtTypesWords) && voice == .off
    }

    var browsesCandidates: Bool { engineState.highlighted != 0 || engineState.pageNumber != 0 }

    public var hidesPinyinCaret: Bool { hasPinyinCaret && browsesCandidates }

    func rememberWholePinyin() {
        guard engineState.isComposing, engineState.cursor <= 0 || engineState.cursor >= engineState.preedit.count,
            !browsesCandidates, let engine, engine.language == .chinese, !writesEnglishWord(engine)
        else { return }
        wholePinyinSeen = (engine.rawInput, engineState.preedit)
    }

    private func writesEnglishWord(_ engine: PinyinEngine) -> Bool {
        let state = engineState
        guard state.preedit == engine.rawInput, state.candidates.indices.contains(state.highlighted) else { return false }
        return !state.candidates[state.highlighted].text.containsHan
    }

    var pinyinWhole: PinyinLine.Whole? {
        guard hasPinyinCaret, !pinyinScheme.typesCodes, let engine else { return nil }
        let preedit = engineState.preedit, cursor = engineState.cursor, raw = engine.rawInput
        let all = PinyinCaret.letters(before: preedit.count, in: preedit), atAnEnd = cursor <= 0 || cursor >= preedit.count
        let whole: PinyinLine.Whole
        if atAnEnd, !browsesCandidates {
            guard !writesEnglishWord(engine) else { return nil }
            whole = PinyinLine.Whole(preedit)
        } else if let seen = wholePinyinSeen, seen.raw == raw {
            whole = PinyinLine.Whole(seen.preedit)
        } else if !atAnEnd, !browsesCandidates, pinyinScheme == .full, !preedit.containsHan, all == raw.count,
            let split = PinyinLine.split(raw)
        {
            whole = PinyinLine.Whole(syllables: split.enumerated().map { PinyinLine.Syllable($1, before: $0 == 0 ? "" : " ") })
        } else {
            return nil
        }
        guard PinyinLine.Whole(preedit).picked == whole.picked, PinyinCaret.letters(before: cursor, in: preedit) <= whole.letters,
            pinyinScheme != .full || all == whole.letters
        else { return nil }
        return whole
    }

    var pinyinLine: (text: String, caret: Int) {
        let line = pinyinLetters
        let text = apartInDraft(line.text)
        return (text, line.caret + text.count - line.text.count)
    }

    func lettersPutIn(_ engine: PinyinEngine) -> String {
        let raw = engine.rawInput
        if let words = (engine as? TextReplacementsEngine)?.base,
            EnglishWords.isAbbreviation(raw, fuzzy: words.fuzzyPinyin, scheme: words.scheme)
        {
            words.rawCommitted?(raw)
        }
        return apartInDraft(raw)
    }

    func apartInDraft(_ letters: String) -> String {
        guard !draft.isEmpty || typesRefine, let engine else { return letters }
        return engine.apart(letters)
    }

    private var pinyinLetters: (text: String, caret: Int) {
        let preedit = engineState.preedit, cursor = min(max(engineState.cursor, 0), preedit.count)
        guard let whole = pinyinWhole else { return (preedit, cursor) }
        let letters = browsesCandidates ? whole.letters : PinyinCaret.letters(before: cursor, in: preedit)
        return whole.line(caretAfter: letters, apart: pinyinScheme == .full)
    }

    func candidateKey(_ key: Key, _ engine: PinyinEngine, inARow: Bool) -> CandidateKey? {
        let page: (Key) -> CandidateKey = { engine.language == .hindi ? .done([]) : .send($0) }
        if inARow, let taken = candidateRowsKey(key, engine) { return taken }
        let movesCaret = inARow && hasPinyinCaret && !browsesCandidates && !candidatesExpanded
        switch key {
        case .arrow(.left):
            if movesCaret { return .done(engineState.cursor > 0 ? moveCaret(back: true, engine) ?? [] : []) }
            return inARow ? .send(.arrow(.up)) : page(.pageUp)
        case .arrow(.right):
            if movesCaret, engineState.cursor < engineState.preedit.count, let moved = moveCaret(back: false, engine) {
                return .done(moved)
            }
            return inARow ? .send(.arrow(.down)) : page(.pageDown)
        case .arrow(.up): return inARow ? page(.pageUp) : nil
        case .arrow(.down): return inARow ? page(.pageDown) : nil
        default: return nil
        }
    }

    private func moveCaret(back: Bool, _ engine: PinyinEngine) -> [Effect]? {
        func letters() -> Int { let state = engine.snapshot(); return PinyinCaret.letters(before: state.cursor, in: state.preedit) }
        let before = letters()
        if pinyinScheme.typesCodes {
            guard engine.placeCaret(atLetter: before + (back ? -1 : 1)) else { return nil }
        } else if !back {
            let was = engine.snapshot()
            _ = engine.processKey(RimeKey.right, mask: 0)
            let now = engine.snapshot()
            guard now.cursor != was.cursor || now.preedit != was.preedit else { return nil }
        } else if let start = pinyinWhole?.syllableStart(before: before) {
            guard engine.placeCaret(atLetter: start) else { return nil }
        } else {
            _ = engine.processKey(RimeKey.left, mask: RimeKey.altMask)
            if letters() > before { _ = engine.processKey(RimeKey.home, mask: 0) }
        }
        return afterEngineChange(engine, effects: [])
    }

    func pinyinLineEdge(_ event: KeyEvent) -> Response? {
        guard let edge = modifierRoles.lineEdge, event.modifiers.subtracting(.capsLock) == Modifiers.kind(edge),
            event.key == .arrow(.left) || event.key == .arrow(.right), hasPinyinCaret, let engine
        else { return nil }
        var key = event.replacingKey(event.key == .arrow(.left) ? .home : .end)
        key.modifiers = []
        if browsesCandidates { _ = engine.processKey(event.key == .arrow(.left) ? RimeKey.home : RimeKey.end, mask: 0) }
        return handleLevelOne(key)
    }

    public func placeCaret(atIndex index: Int) -> [Effect] {
        if let effects = placeLineCaret(index) { return effects }
        guard hasPinyinCaret, let engine else { return [] }
        let line = pinyinLine
        let start = markedCursor - line.caret
        let offset = min(max(index.saturatingSubtracting(start), 0), line.text.count)
        guard engine.placeCaret(atLetter: PinyinCaret.letters(before: offset, in: line.text)) else { return [] }
        return forField(afterEngineChange(engine, effects: []))
    }
}
