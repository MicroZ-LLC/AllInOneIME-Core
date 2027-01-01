import Foundation

extension AutocompleteField {
    struct Place: Equatable {
        var caret: Int
        var before: String
        var after: String

        init(_ text: FieldText, caret: Int) {
            self.caret = caret
            before = String(text.before.suffix(Autocomplete.beforeLimit))
            after = String(text.after.filter { !Composer.zeroWidthFillers.contains($0) }.prefix(Autocomplete.afterLimit))
        }

        func isStillFor(_ told: FieldText, selection: Range<Int>?) -> Bool {
            Place(told, caret: caret) == self && (selection.map { $0 == caret..<caret } ?? true)
        }

        mutating func typed(_ inserted: String) {
            caret += inserted.utf16.count
            before = String((before + inserted).suffix(Autocomplete.beforeLimit))
        }
    }

    struct Fix: Equatable {
        var replacement: TypingCorrection.Replacement
    }

    struct Personal: Equatable {
        var kind: InlineAnswer.Kind
        var askedWith: String
        var text: String

        init?(_ answer: InlineAnswer.Answer, askedWith: String) {
            guard answer.kind == .mail || answer.kind == .link else { return nil }
            (kind, text, self.askedWith) = (answer.kind, answer.text, askedWith)
        }
    }

    struct Put {
        var shown: String
        var kept: String
        var place: Place
        var fix: Fix?
        var personal: Personal?
    }
}

extension InputSession {
    func typingFixPlace(_ text: FieldText?, _ selection: Range<Int>?, isUnsure: Bool) -> AutocompleteField.Place? {
        guard services.fixesTypedSlips, !isUnsure, let text, let selection, selection.isEmpty, withKeysItLacks(text).before == text.before
        else { return nil }
        return AutocompleteField.Place(text, caret: selection.lowerBound)
    }

    func typingFixPut(_ answer: Autocomplete.Answer) -> AutocompleteField.Put? {
        guard let context = autocomplete.request, let place = autocomplete.place,
            let correction = TypingCorrection(answer.fixes, in: context.before)
        else { return nil }
        let corrected = correction.corrected
        let found = inlineAnswerFound(before: corrected)?.answer
        let goesOn = answer.value == nil && found == nil ? answer.text : nil
        let added = found.flatMap { Self.isADayOrATime($0.kind) ? nil : $0.text } ?? goesOn ?? ""
        guard let replacement = correction.replacement(adding: added, caret: place.caret) else { return nil }
        return AutocompleteField.Put(
            shown: TypingFixLine.shown(correction.fixes, then: added), kept: TypingFixLine.shown(correction.fixes, then: ""),
            place: place, fix: .init(replacement: replacement), personal: found.flatMap { .init($0, askedWith: corrected) })
    }

    private static func isADayOrATime(_ kind: InlineAnswer.Kind) -> Bool { [.date, .timeZone, .duration, .timestamp].contains(kind) }

    func typingFixMayReadAgain(given context: FieldContext) -> Bool {
        guard autocomplete.suggestion?.place != nil, !secureInputActive(), !context.secure, context.field?.secure != true else {
            return false
        }
        return passwordField(for: context) == .unknown
    }

    func typingFixStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        if let personal = suggestion.personal,
            inlineAnswerFound(before: personal.askedWith)?.answer.text != personal.text
        {
            return false
        }
        guard let place = suggestion.place else { return true }
        guard let told = autocomplete.told else { return false }
        return place.isStillFor(told, selection: keyContext.flatMap { $0.read.contains(.selectedRange) ? $0.selectedRange : nil })
    }

    func typingFixTaken(_ fix: AutocompleteField.Fix, _ suggestion: AutocompleteField.Suggestion) -> Bool {
        let replacement = fix.replacement
        emit(.checkNextReplace(ReplacementCheck(expected: replacement.expected, otherwise: "")))
        emit(.replace(replacement.text, range: replacement.range))
        lastTyped.forget()
        followEnglishInserted(replacement.text)
        suggestionsBoundary()
        autocompleteEnded(.accepted)
        autocompleteForgetTyped()
        autocomplete.taken = .init(at: services.uptime(), characters: suggestion.text.count)
        autocomplete.keyOpen = false
        log.notice("autocomplete: a slip fixed (\(replacement.expected.count) characters put again)")
        if suggestion.personal == nil { autocompleteSchedulePause() }
        return true
    }
}
