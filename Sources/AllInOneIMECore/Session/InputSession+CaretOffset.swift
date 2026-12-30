import Foundation

extension InputSession {
    var caretOffsetIsAsked: Bool { services.staleAfterBackspace(currentField.app) || services.emptiedUnseen(currentField.app) }

    func askCaretOffset(after key: KeyEvent) {
        guard
            key.key == .enter || key.key == .keypadEnter || lastTyped.caretOffsetRead.asksOn
                || services.staleAfterBackspace(currentField.app)
        else { return }
        askCaretOffset()
    }

    func askCaretOffset(click: Bool = false, atFocus: Bool = false) {
        guard caretOffsetIsAsked, !fieldTextStaysHere, !secureInputActive(), passwordField != .yes,
            atFocus || passwordField == .no || lastTyped.caretOffsetRead.secureOff
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let id = lastTyped.caretOffsetRead.ask(
            focus: fieldSession, at: now, click: click, atFocus: atFocus,
            atPaste: lastTyped.caretOffsetRead.pasteJustSeen(now: now))
        emit(.readCaretOffset(id: id, focus: fieldSession))
    }

    func caretOffsetTold(_ offset: Int?, id: Int, focus: Int) {
        guard focus == fieldSession else { return }
        lastTyped.caretOffsetRead.answer(offset, id: id, focus: focus)
    }

    func textPutInWithoutKey() {
        followOurInsert()
        lastTyped.forget()
        lastTyped.caretOffsetRead.textPutIn()
        askCaretOffset(atFocus: true)
    }

    func caretOffsetNow(keyCounted: Bool = true, sinceAnswer: Bool = false) -> Int? {
        guard caretOffsetIsAsked else { return nil }
        return lastTyped.caretOffsetRead.current(
            focus: fieldSession, now: ProcessInfo.processInfo.systemUptime,
            keyCounted: keyCounted, sinceAnswer: sinceAnswer, moved: mouseMovedCaret)
    }

    func withoutDeletedText(_ context: FieldContext) -> FieldContext {
        var context = context
        if services.staleAfterBackspace((context.field ?? field).app), let told = context.selectedRange, !told.isEmpty,
            caretOffsetNow(keyCounted: false, sinceAnswer: true) != nil
                || lastTyped.deletedJustNow(now: ProcessInfo.processInfo.systemUptime, moved: mouseMovedCaret)
        {
            (context.selectedRange, context.selection) = (told.lowerBound..<told.lowerBound, nil)
        }
        if let text = context.text, caretOffsetNow(keyCounted: false) == 0 || tellsSentText(text.before.last, in: context) {
            context.text = FieldText(before: "", after: text.after)
        }
        return context
    }

    func followPerformed(_ effects: [Composer.Effect]) {
        if effects.contains(where: \.changesField) { lastTyped.caretOffsetRead.textPutIn() }
        if !composer.isComposing { replyWithPage = nil }
    }

    func mouseMovedCaret(within seconds: TimeInterval) -> Bool {
        services.buttonUsedWithin?(seconds) ?? caretMayHaveMoved(within: seconds)
    }

    func leftByCommitCancelOrClick(_ event: SessionEvent) {
        left(event)
        guard case .pointerDown = event else { return lastTyped.forget() }
        lastTyped.pointed(staleHost: services.staleAfterBackspace(field.app))
        askCaretOffset(click: true)
    }

    func pointerUsedSince(now: TimeInterval) -> (TimeInterval) -> Bool {
        { self.caretMayHaveMoved(within: now - $0) }
    }

    func caretMayHaveMoved(within seconds: TimeInterval) -> Bool {
        services.buttonUsedWithin?(seconds) == true
            || services.pointerUsedWithin(panelWheelAt.map { min(seconds, services.uptime() - $0) } ?? seconds)
    }
}

extension Composer.Effect {
    var changesField: Bool {
        switch self {
        case .commit, .commitAfterKey, .replaceSelection, .typeOut, .moveCaret: true
        default: false
        }
    }
}
