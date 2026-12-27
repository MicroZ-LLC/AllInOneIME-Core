import Foundation

struct HangulWord: Equatable {
    var letters = ""
    var jamo: [Character] = []

    func text(_ tables: HangulTables) -> String {
        var hangul = HangulComposer(tables: tables)
        return jamo.map { hangul.feed($0) }.joined() + hangul.flush()
    }
}

extension Composer {
    var hangulWordShown: String? {
        guard let word = hangulWord, !isLevelTwo, draft == commandTrigger + word.letters, !startsCommandName(word.letters) else {
            return nil
        }
        return word.text(hangul.tables)
    }

    func startsCommandName(_ letters: String) -> Bool {
        let letters = letters.lowercased()
        return commands.contains { $0.name.hasPrefix(letters) }
    }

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
        let before = draft, after = String(draft.dropFirst(commandTrigger.count))
        if after != hangulWord?.letters ?? "" || cursorTailCount > 0 { hangulWord = nil }
        if let jamo = jamo(of: event), after.isEmpty || hangulWord != nil {
            let word = hangulWord ?? HangulWord(), response = handleOtherKeyDown(event)
            guard draft.count == before.count + 1, draft.hasPrefix(before) else { return response }
            hangulWord = HangulWord(letters: String(draft.dropFirst(commandTrigger.count)), jamo: word.jamo + [jamo])
            return response
        }
        guard let word = hangulWord else { return nil }
        if event.key == .backspace {
            let response = handleOtherKeyDown(event)
            guard draft == String(before.dropLast()) else { return response }
            hangulWord = HangulWord(letters: String(word.letters.dropLast()), jamo: word.jamo.dropLast())
            return response
        }
        if let text = event.printableText, !isActionKey(event), !endsCommandName(word.letters, with: text) { settleHangulWord() }
        return nil
    }

    private func endsCommandName(_ letters: String, with text: String) -> Bool {
        text == " " ? commands.contains { $0.name == letters.lowercased() } : startsCommandName(letters + text)
    }

    func settleHangulWord() {
        defer { hangulWord = nil }
        guard let shown = hangulWordShown else { return }
        draft = commandTrigger + shown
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
