import Foundation

extension Composer {
    func handleDigitPunctuation(_ event: KeyEvent, composing: Bool) -> Response? {
        guard !composing, !isLevelTwo, voice == .off,
              input == .language(.chinese), !typesZhuyin,
              event.modifiers.subtracting([.capsLock, .shift]).subtracting(.sides).isEmpty,
              let mark = event.printableText, [".", ",", ":"].contains(mark) else { return nil }
        guard let before = draft.isEmpty ? characterBeforeCaret() : beforeCursor.last, before >= "0", before <= "9" else {
            if tellsBeforeCaret() { engine?.forgetTypedDigit() }
            return nil
        }
        return draft.isEmpty ? .consumed([.commit(mark)]) : nil
    }
}
