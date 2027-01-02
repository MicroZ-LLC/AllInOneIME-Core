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

    static func caretBack(_ back: Int, in text: (given: String, put: String)) -> Int {
        guard text.put != text.given, !Composer.actsInTerminal(text.put) else { return back }
        return Composer.oneLine("|" + String(decoding: text.given.utf16.suffix(back), as: UTF16.self)).utf16.count - 1
    }

    func caretTextWants(for key: KeyEvent, given context: FieldContext, mayRead: Bool) -> FieldContext.Parts {
        guard composer.input == .language(.chinese), !composer.isComposing, let typed = key.printableText,
            services.learned.mixedSpacingUnderWay, mixedSpacingApplies
        else { return [] }
        if Self.startsWord(typed) {
            return mayRead && !(context.field ?? field).textStaysHere ? [.selectedRange, .text] : .selectedRange
        }
        guard let last = knownBefore?.last, last.isLetter || last.isNumber || last == " " else { return [] }
        return .selectedRange
    }

    private static func startsWord(_ typed: String) -> Bool { typed.first.map { $0.isASCII && $0.isLetter } ?? false }

    func readsTextOnlyForSpacing(_ key: KeyEvent, _ context: FieldContext) -> Bool {
        caretTextWants(for: key, given: context, mayRead: true).contains(.text)
            || inlineAnswerWants(for: key, given: context, mayRead: true).contains(.text)
    }

    func fieldBeforeKey(_ event: KeyEvent, _ context: FieldContext) {
        endSwitchHint()
        prepareKeyField(context, keepsText: !readsTextOnlyForSpacing(event, context))
        lastTypedBeforeKey(context)
        followFieldBeforeKey(context)
        countResultTakenBack(by: event)
    }

    func followFieldBeforeKey(_ context: FieldContext) {
        guard !composer.isComposing else { return }
        if context.selectedRange?.isEmpty == false { forgetKnownText() }
        autoLanguage.caretText.wordEnded()
        guard mixedSpacingApplies, !context.secure else { return }
        let readable = context.read.contains(.text) && !currentField.textStaysHere && !fieldMayNotBeRead()
        let caret = context.read.contains(.selectedRange) ? context.selectedRange?.lowerBound : nil
        let text = readable ? context.text?.before : nil
        if !autoLanguage.caretText.saw(text: text, caret: caret) { autoLanguage.mixed.moved() }
        guard let text, !text.isEmpty || caret == 0 && autoLanguage.typed else { return }
        setBefore(text)
        followBefore()
    }

    func followOurInsert() {
        forgetKnownText()
        autoLanguage.caretText.ourInsertCame()
    }

    func dropCaretTextAfterWord() {
        if !composer.isComposing { autoLanguage.caretText.wordEnded() }
    }
}
