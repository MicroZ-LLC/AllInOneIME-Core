import Foundation

extension InputSession {
    func askCaretOffset(click: Bool = false, atFocus: Bool = false) {
        guard services.staleAfterBackspace(currentField.app), !fieldTextStaysHere, !secureInputActive(), passwordField != .yes,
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

    func leftByCommitCancelOrClick(_ event: SessionEvent) {
        left(event)
        guard case .pointerDown = event else { return lastTyped.forget() }
        lastTyped.pointed(staleHost: services.staleAfterBackspace(field.app))
        askCaretOffset(click: true)
    }
}
