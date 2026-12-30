import Foundation

extension Composer {
    func handleDigitPunctuation(_ event: KeyEvent, composing: Bool) -> Response? {
        if let response = handleKeypadInZhuyin(event, composing: composing) { return response }
        guard !composing, !isLevelTwo, voice == .off, let mark = markAfterADigit(event) else { return nil }
        guard let before = draft.isEmpty ? characterBeforeCaret() : beforeCursor.last, before >= "0", before <= "9" else {
            if tellsBeforeCaret() { engine?.forgetTypedDigit() }
            return nil
        }
        return draft.isEmpty ? .consumed([.commit(mark)]) : nil
    }

    func forgetDigitNotBeforeTheMark(_ event: KeyEvent) {
        guard !engineState.isComposing, markAfterADigit(event) != nil else { return }
        if let before = textBeforeTyping?.last, before >= "0", before <= "9" { return }
        engine?.forgetTypedDigit()
    }

    private func markAfterADigit(_ event: KeyEvent) -> String? {
        guard input == .language(.chinese), !typesZhuyin, event.modifiers.subtracting([.capsLock, .shift]).subtracting(.sides).isEmpty,
            let mark = event.printableText, [".", ",", ":"].contains(mark)
        else { return nil }
        return mark
    }
}
