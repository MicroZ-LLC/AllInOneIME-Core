import Foundation

struct FieldWrites {
    private var unfollowed = ""
    private var lost = false

    mutating func wrote(_ output: SessionOutput) {
        switch output {
        case let .commit(text), let .commitAfterKey(text): unfollowed += text
        case .replace, .typeOut, .moveCaret, .platform(.pasteImage), .platform(.passPasteKey): lost = true
        default: break
        }
    }

    mutating func followed(_ text: String) {
        if !text.hasPrefix(unfollowed) { lost = true }
        unfollowed = ""
    }

    mutating func takeLost() -> Bool {
        defer { (unfollowed, lost) = ("", false) }
        return lost || !unfollowed.isEmpty
    }
}

extension InputSession {
    func intoField(_ text: String) -> String {
        guard terminal, Composer.actsInTerminal(text) else { return text }
        guard services.pastesInTerminal() else { return Composer.oneLine(text) }
        return text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    func selectionWants(for key: KeyEvent) -> FieldContext.Parts {
        guard composer.input == .language(.chinese), !composer.isComposing, key.printableText != nil,
              let last = knownBefore?.last, last.isLetter || last.isNumber || last == " ",
              services.learned.mixedSpacingUnderWay else { return [] }
        return .selectedRange
    }

    func forgetIfTypingOverSelection(_ context: FieldContext) {
        if !composer.isComposing, context.selectedRange?.isEmpty == false { forgetKnownText() }
    }
}
