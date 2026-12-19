import Foundation

extension InputSession {
    /// Where a stale host's field may tell text no longer there (`SessionServices.staleAfterBackspace`), the shell is asked
    /// how many characters its Accessibility says are before the caret (`SessionOutput.readCaretOffset`), off the key's path:
    /// after a key the app took that typed nothing (once it is answered: `lastTypedAnswered`), after a click, and as a field
    /// takes the focus (`passwordFieldFocused`). At most once per event, never during secure input, in a field told to be a
    /// password field, or where the field's text stays here: after a key or a click only where secure input is known to be
    /// off (`CaretOffsetRead.secureOff`: a key or modifier change told so since the focus, or the field was told to be no
    /// password field, which the shell does only where secure input isn't on); as a field takes the focus nothing is told
    /// of it yet, and the read is only a number. The ask records whether a paste was just seen (`CaretOffsetRead.pasteJustSeen`): the
    /// answer is then never used, as the host's Accessibility may lag the paste for longer than the window. Nothing waits for
    /// the answer (`LastTyped.caretOffsetRead`).
    func askCaretOffset(click: Bool = false, atFocus: Bool = false) {
        guard services.staleAfterBackspace(currentField.app), !fieldTextStaysHere, !secureInputActive(), passwordField != .yes,
              atFocus || passwordField == .no || lastTyped.caretOffsetRead.secureOff else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let id = lastTyped.caretOffsetRead.ask(focus: fieldSession, at: now, click: click, atFocus: atFocus,
                                               atPaste: lastTyped.caretOffsetRead.pasteJustSeen(now: now))
        emit(.readCaretOffset(id: id, focus: fieldSession))
    }

    /// The shell's answer to `readCaretOffset` (`SessionEvent.caretOffset`): kept where the field it was asked in has the
    /// focus still and no key came since (`CaretOffsetRead.answer`); the magic key reads it where it is current.
    func caretOffsetTold(_ offset: Int?, id: Int, focus: Int) {
        guard focus == fieldSession else { return }
        lastTyped.caretOffsetRead.answer(offset, id: id, focus: focus)
    }

    /// A commit, a cancel or a click (`SessionEvent`) left the field's composing (`left`); the record of what was typed
    /// goes with it, a click's keeping what ⌫ took out where the host stays behind it (`LastTyped.pointed`); a click is
    /// asked about, as the caret may be elsewhere (`askCaretOffset`).
    func leftByCommitCancelOrClick(_ event: SessionEvent) {
        left(event)
        guard case .pointerDown = event else { return lastTyped.forget() }
        lastTyped.pointed(staleHost: services.staleAfterBackspace(field.app))
        askCaretOffset(click: true)
    }
}
