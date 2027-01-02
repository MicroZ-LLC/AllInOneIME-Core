import Foundation

extension Composer {
    public var canRefine: Bool { phase == .choosing && refineRequest != nil }

    var hasInstruction: Bool { refineLine?.contains { !$0.isWhitespace } ?? false }

    func handleRefineKey(_ event: KeyEvent) -> Response? {
        guard typesRefine else { return nil }
        let modifiers = event.modifiers.subtracting(.capsLock)
        let optionTyped = modifiers.contains(.option) && modifiers.isSubset(of: [.option, .shift]) && event.printableText != nil
        guard modifiers.isSubset(of: .shift) || optionTyped else { return nil }
        let isReturn = event.key == .enter || event.key == .keypadEnter
        if isReturn, modifiers != .shift, !hasInstruction { return nil }
        if isRefining, event.key == .escape { return nil }
        if let typed = typeHangulIntoRefine(event) { return .consumed(typed) }
        if let engine, engine.snapshot().isComposing {
            if isReturn { return .consumed(runRefine()) }
            if event.key == .escape {
                engine.clearComposition()
                engineState = engine.snapshot()
                return .consumed([.showPanel])
            }
            if event.key == .arrow(.up) || event.key == .arrow(.down), modifiers.isEmpty { return nil }
            return .consumed(typeIntoRefine(event))
        }
        if refineText.isEmpty {
            guard let text = event.printableText, text.count == 1, let c = text.first,
                c.isLetter || typesZhuyin && PinyinScheme.zhuyinInitials.contains(c) || chatIsAnswering && c.isNumber
                    || isQuestionChat && (c.isPunctuation || c.isSymbol) && String(c) != triggerWhileOn
            else { return nil }
            return .consumed(typeIntoRefine(event))
        }
        switch event.key {
        case .enter, .keypadEnter:
            return .consumed(runRefine())
        case .escape:
            (refineText, replyState.linePasted) = ("", false)
            return .consumed([.showPanel])
        case .backspace:
            let deleted = refineEditor.selection == nil ? textBeforeTyping?.last : nil
            refineEditor.deleteBackward()
            noteDeleted(deleted)
            return .consumed([.showPanel])
        case .forwardDelete:
            let deleted = refineEditor.selection == nil ? refineText.dropFirst(refineEditor.caret).first : nil
            if refineEditor.deleteForward() { noteDeleted(deleted) }
            return .consumed([.showPanel])
        case .tab, .arrow(.up), .arrow(.down), .pageUp, .pageDown:
            return nil
        default:
            return event.printableText == nil ? .consumed() : .consumed(typeIntoRefine(event))
        }
    }

    func putLettersIntoRefine(_ event: KeyEvent) -> [Effect] {
        var plain = event
        plain.modifiers.remove(.capsLock)
        return typeIntoRefine(plain)
    }

    func typeIntoRefine(_ event: KeyEvent) -> [Effect] {
        if isQuestionChat { highlightOverride = nil }
        var event = event
        if let engine, engineState.isComposing, !engineState.candidates.isEmpty, event.modifiers.subtracting(.capsLock).isEmpty,
            case let .send(key)? = candidateKey(event.key, engine, inARow: true)
        {
            event = event.replacingKey(key)
        }
        guard let engine, let key = RimeKey.map(event) else {
            if let text = event.printableText { appendRefine(text) }
            return [.showPanel]
        }
        forgetDigitNotBeforeTheMark(event)
        let handled = engine.processKey(key.keycode, mask: key.mask)
        if let committed = engine.takeCommit(), !committed.isEmpty { appendRefine(apartInDraft(committed)) }
        engineState = engine.snapshot()
        if !handled, !engineState.isComposing, let text = event.printableText { appendRefine(text) }
        return [.showPanel]
    }

    func appendRefine(_ text: String) {
        wordCut = nil
        refineEditor.insert(text, as: .typing, limit: refineLimit)
    }

    var refineLimit: Int { isQuestionChat ? QuestionChat.maxFollowUpLength : Refinement.maxInstructionLength }

}
