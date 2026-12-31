import Foundation

extension AutocompleteField {
    struct Fix: Equatable {
        var replacement: TypingCorrection.Replacement
    }

    struct Put {
        var shown: String
        var kept: String
        var fix: Fix?
        var isPersonal = false
    }
}

extension InputSession {
    func typingFixPlace(_ text: FieldText?, _ selection: Range<Int>?, isUnsure: Bool) -> Int? {
        guard services.fixesTypedSlips, !isUnsure, let text, let selection, selection.isEmpty,
            withKeysItLacks(text).before == text.before
        else { return nil }
        return selection.lowerBound
    }

    func typingFixPut(_ answer: Autocomplete.Answer) -> AutocompleteField.Put? {
        guard let before = autocomplete.request?.before else { return nil }
        guard !answer.fixes.isEmpty else {
            return answer.value.flatMap { typingFixValue($0, behind: before) }.map {
                AutocompleteField.Put(shown: $0.text, kept: $0.kept, isPersonal: $0.isPersonal)
            }
        }
        guard let caret = autocomplete.caret, let correction = TypingCorrection(answer.fixes, in: before) else { return nil }
        let corrected = correction.corrected
        let known = answer.value == nil ? typingFixKnown(behind: corrected) : answer.value.flatMap { typingFixValue($0, behind: corrected) }
        let added = known?.text ?? answer.text ?? ""
        guard let replacement = correction.replacement(adding: added, caret: caret) else { return nil }
        return AutocompleteField.Put(
            shown: TypingFixLine.shown(answer.fixes, then: added),
            kept: TypingFixLine.shown(answer.fixes, then: known?.kept ?? added),
            fix: .init(replacement: replacement), isPersonal: known?.isPersonal ?? false)
    }

    func typingFixTaken(_ fix: AutocompleteField.Fix, _ suggestion: AutocompleteField.Suggestion) -> Bool {
        let replacement = fix.replacement
        emit(.checkNextReplace(ReplacementCheck(expected: replacement.expected, otherwise: "")))
        emit(.replace(replacement.text, range: replacement.range))
        lastTyped.forget()
        followEnglishInserted(replacement.text)
        autocompleteEnded(.accepted)
        autocompleteForgetTyped()
        autocomplete.taken = .init(at: services.uptime(), characters: suggestion.text.count)
        autocomplete.keyOpen = false
        log.notice("autocomplete: a slip fixed (\(replacement.expected.count) characters put again)")
        if !suggestion.isPersonal { autocompleteSchedulePause() }
        return true
    }

    private struct Value {
        var text: String
        var kept: String
        var isPersonal: Bool
    }

    private func typingFixKnown(behind before: String) -> Value? {
        inlineAnswerFound(before: before).map { value($0.answer, $0.answer.text) }
    }

    private func typingFixValue(_ asked: String, behind before: String) -> Value? {
        let line = Autocomplete.caretLine(before)
        let isWide = Autocomplete.languageText(before).contains(where: \.isWideLetter)
        let form = ["mail": "my email is", "link": "link:"][asked] ?? (isWide ? "是 " : "") + asked
        guard let answer = inlineAnswerFound(before: form)?.answer else { return nil }
        let text = answer.text.trimmingCharacters(in: Self.aroundAValue)
        return text.isEmpty ? nil : value(answer, Self.joint(behind: line, isPersonal: Self.isPersonal(answer)) + text)
    }

    private func value(_ answer: InlineAnswer.Answer, _ text: String) -> Value {
        let isPersonal = Self.isPersonal(answer)
        return Value(text: text, kept: isPersonal ? "\(answer.kind) \(text.hashValue)" : text, isPersonal: isPersonal)
    }

    private static func isPersonal(_ answer: InlineAnswer.Answer) -> Bool { answer.kind == .mail || answer.kind == .link }

    private static let aroundAValue = CharacterSet(charactersIn: " =（）()约")

    private static func joint(behind line: String, isPersonal: Bool) -> String {
        guard let last = line.last, !last.isWhitespace else { return "" }
        if last.isWideLetter { return isPersonal && !"是到为為给給".contains(last) ? "：" : "" }
        return last.isWide || "=(（\"“".contains(last) ? "" : " "
    }
}
