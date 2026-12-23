import Foundation

extension InputSession {
    var caretOffsetIsAsked: Bool { services.staleAfterBackspace(currentField.app) || services.emptiedUnseen(currentField.app) }

    func askCaretOffset(after key: KeyEvent) {
        guard key.key == .enter || key.key == .keypadEnter || services.staleAfterBackspace(currentField.app) else { return }
        askCaretOffset()
    }

    func askCaretOffset(click: Bool = false, atFocus: Bool = false) {
        guard caretOffsetIsAsked, !fieldTextStaysHere, !secureInputActive(), passwordField != .yes,
              atFocus || passwordField == .no || lastTyped.caretOffsetRead.secureOff else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let id = lastTyped.caretOffsetRead.ask(focus: fieldSession, at: now, click: click, atFocus: atFocus,
                                               atPaste: lastTyped.caretOffsetRead.pasteJustSeen(now: now))
        emit(.readCaretOffset(id: id, focus: fieldSession))
    }

    func caretOffsetTold(_ offset: Int?, id: Int, focus: Int) {
        guard focus == fieldSession else { return }
        lastTyped.caretOffsetRead.answer(offset, id: id, focus: focus)
    }

    func caretOffsetNow(keyCounted: Bool = true) -> Int? {
        guard caretOffsetIsAsked else { return nil }
        return lastTyped.caretOffsetRead.current(focus: fieldSession, now: ProcessInfo.processInfo.systemUptime,
                                                 keyCounted: keyCounted, moved: mouseMovedCaret)
    }

    func withoutDeletedText(_ context: FieldContext) -> FieldContext {
        guard services.staleAfterBackspace((context.field ?? field).app) else { return context }
        let offset = caretOffsetNow(keyCounted: false)
        var context = context
        if let told = context.selectedRange, !told.isEmpty,
           offset != nil || lastTyped.deletedJustNow(now: ProcessInfo.processInfo.systemUptime, moved: mouseMovedCaret) {
            (context.selectedRange, context.selection) = (told.lowerBound..<told.lowerBound, nil)
        }
        if offset == 0, let text = context.text { context.text = FieldText(before: "", after: text.after) }
        return context
    }

    private func mouseMovedCaret(within seconds: TimeInterval) -> Bool {
        services.buttonUsedWithin?(seconds) ?? caretMayHaveMoved(within: seconds)
    }

    func leftByCommitCancelOrClick(_ event: SessionEvent) {
        left(event)
        guard case .pointerDown = event else { return lastTyped.forget() }
        lastTyped.pointed(staleHost: services.staleAfterBackspace(field.app))
        askCaretOffset(click: true)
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
