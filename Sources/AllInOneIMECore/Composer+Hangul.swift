import Foundation

struct HangulWord: Equatable {
    var letters = ""
    var keys: [Character] = []

    func text(_ tables: HangulTables) -> String {
        var hangul = HangulComposer(tables: tables)
        let jamo = Set(tables.initials + tables.medials + tables.finals)
        return keys.map { jamo.contains($0) ? hangul.feed($0) : hangul.flush() + String($0) }.joined() + hangul.flush()
    }
}

extension Composer {
    var hangulWordShown: String? {
        guard let word = hangulWord, !isLevelTwo, draft == commandTrigger + word.letters, !staysInLetters(word.letters) else {
            return nil
        }
        return word.text(hangul.tables)
    }

    func startsCommandName(_ letters: String) -> Bool {
        let letters = letters.lowercased()
        return commands.contains { $0.name.hasPrefix(letters) }
    }

    private func staysInLetters(_ letters: String) -> Bool { startsCommandName(letters) || isWebAddress(letters) }

    private func isWebAddress(_ letters: String) -> Bool { letters.contains(".") && SearchResult.web(letters) != nil }

    private var typesCommandName: Bool {
        guard draftStartsWithTrigger, draftCommand == nil else { return false }
        let after = String(draft.dropFirst(commandTrigger.count))
        if after.isEmpty || draft == commandTrigger + (hangulWord?.letters ?? "") { return true }
        return after.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } && startsCommandName(after)
    }

    private var typesHangul: Bool {
        inputLanguage == .korean && !isLevelTwo && voice == .off && engine != nil && secondName == nil
            && draftCommand?.typesLatin != true && nestedLatinFrom == nil && !typesCommandName
    }

    private func jamo(of event: KeyEvent) -> Character? {
        let modifiers = event.modifiers.subtracting(.capsLock)
        guard modifiers.isSubset(of: .shift) else { return nil }
        return hangul.tables.jamo(usage: event.usage, shift: modifiers.contains(.shift))
    }

    private func takesBackJamo(_ event: KeyEvent) -> Bool {
        event.key == .backspace && event.modifiers.subtracting(.capsLock).isEmpty && !hangul.isEmpty
    }

    func handleHangulKey(_ event: KeyEvent) -> Response? {
        guard typesHangul else { return nil }
        let back = takesBackJamo(event), jamo = jamo(of: event)
        guard back || jamo != nil else { return nil }
        shiftPressedAt = nil
        optionPressed = nil
        voiceKeys.keyPressed()
        var effects: [Effect] = []
        if back {
            _ = hangul.backspace()
        } else if let jamo {
            let done = hangul.feed(jamo)
            if !done.isEmpty { effects += typeFinished(done) }
        }
        setLevelOnePhase()
        return .consumed(effects + [.updateMarkedText] + (draft.isEmpty ? [] : [.showPanel]))
    }

    func handleHangulWordKey(_ event: KeyEvent) -> Response? {
        guard inputLanguage == .korean, voice == .off, oneAt != nil else {
            hangulWord = nil
            return nil
        }
        let after = String(draft.dropFirst(commandTrigger.count))
        if after != hangulWord?.letters ?? "" || cursorTailCount > 0 { hangulWord = nil }
        if let key = jamo(of: event) ?? otherKeyOfWord(event), after.isEmpty || hangulWord != nil { return typeIntoHangulWord(key, event) }
        guard let word = hangulWord else { return nil }
        if event.key == .backspace, event.modifiers.subtracting(.capsLock).isEmpty { return takeBackFromHangulWord(event) }
        if endsHangulWord(event, word) { settleHangulWord(evenAsName: event.key == .space) }
        return nil
    }

    private func otherKeyOfWord(_ event: KeyEvent) -> Character? {
        guard hangulWord != nil, event.key != .space, event.modifiers.subtracting(.capsLock).isSubset(of: .shift),
            let text = event.printableText,
            text.count == 1, let key = text.first, key.isASCII, key != triggerCharacter
        else { return nil }
        return key
    }

    private func typeIntoHangulWord(_ key: Character, _ event: KeyEvent) -> Response {
        let before = draft, word = hangulWord ?? HangulWord(), response = handleOtherKeyDown(event)
        guard draft.count == before.count + 1, draft.hasPrefix(before) else {
            hangulWord = nil
            return response
        }
        hangulWord = HangulWord(letters: String(draft.dropFirst(commandTrigger.count)), keys: word.keys + [key])
        return response
    }

    private func takeBackFromHangulWord(_ event: KeyEvent) -> Response {
        let before = draft, response = handleOtherKeyDown(event)
        if let word = hangulWord, draft == String(before.dropLast()) {
            hangulWord = HangulWord(letters: String(word.letters.dropLast()), keys: word.keys.dropLast())
        }
        return response
    }

    private func endsHangulWord(_ event: KeyEvent, _ word: HangulWord) -> Bool {
        switch event.key {
        case .space: return !isActionKey(event) && !commands.contains { $0.name == word.letters.lowercased() }
        case .arrow(.left), .arrow(.right), .home, .end, .forwardDelete, .backspace: return true
        default:
            return event.printableText != nil && !isActionKey(event) && event.modifiers.isDisjoint(with: [.option, .command, .control])
        }
    }

    func settleHangulWord(evenAsName: Bool = false) {
        defer { hangulWord = nil }
        guard let word = hangulWord,
            let shown = hangulWordShown ?? (evenAsName && oneAt != nil && !isWebAddress(word.letters) ? word.text(hangul.tables) : nil)
        else {
            return
        }
        draft = commandTrigger + shown
    }

    var composedText: String { engineState.isComposing ? engineState.preedit : hangul.preedit }

    var composesLine: Bool { (engine?.snapshot().isComposing ?? false) || !hangul.isEmpty }

    func clearHangul() {
        _ = hangul.flush()
        hangulWord = nil
    }

    func keepTypedHangul() {
        settleHangulWord()
        if isLevelTwo {
            _ = finishSyllable()
        } else if !draft.isEmpty, !hangul.isEmpty {
            insertIntoDraft(hangul.flush())
        }
    }

    func finishHangul() -> [Effect] {
        settleHangulWord()
        return finishSyllable()
    }

    func finishSyllable() -> [Effect] {
        guard !hangul.isEmpty else { return [] }
        let text = hangul.flush()
        if isLevelTwo {
            if typesRefine { appendRefine(text) }
            return [.showPanel]
        }
        let effects = typeFinished(text)
        setLevelOnePhase()
        return effects + [.updateMarkedText]
    }

    private func typeFinished(_ text: String) -> [Effect] {
        guard !draft.isEmpty || modeCollects(text) else { return asTyped([.commit(text)]) }
        appendTyped(text)
        setLevelOnePhase()
        return []
    }

    func hangulGoesToTheLine(_ event: KeyEvent) -> Bool {
        typesRefine && inputLanguage == .korean && !engineState.isComposing && (takesBackJamo(event) || jamo(of: event) != nil)
    }

    func typeHangulIntoRefine(_ event: KeyEvent) -> [Effect]? {
        guard hangulGoesToTheLine(event) else { return nil }
        if isQuestionChat { highlightOverride = nil }
        if takesBackJamo(event) {
            _ = hangul.backspace()
        } else if let jamo = jamo(of: event) {
            let done = hangul.feed(jamo)
            if !done.isEmpty { appendRefine(done) }
        }
        return [.showPanel]
    }
}
