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
    }

    struct Fix: Equatable {
        var replacement: TypingCorrection.Replacement
        var place: Place

        func isStillFor(_ told: FieldText, selection: Range<Int>?) -> Bool {
            Place(told, caret: place.caret) == place && (selection.map { $0 == place.caret..<place.caret } ?? true)
        }
    }

    struct Personal: Equatable {
        var kind: InlineAnswer.Kind
        var askedWith: String
        var text: String
    }

    struct Put {
        var shown: String
        var kept: String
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
        guard let context = autocomplete.request else { return nil }
        guard !answer.fixes.isEmpty else {
            return answer.value.flatMap { typingFixValue($0, behind: context.before) }.map {
                AutocompleteField.Put(shown: $0.text, kept: $0.kept, personal: $0.personal)
            }
        }
        guard let place = autocomplete.place, let correction = TypingCorrection(answer.fixes, in: context.before) else { return nil }
        let corrected = correction.corrected
        let known = answer.value.map { typingFixValue($0, behind: corrected) } ?? typingFixKnown(behind: corrected)
        let added = known?.text ?? answer.text ?? ""
        guard let replacement = correction.replacement(adding: added, caret: place.caret) else { return nil }
        return AutocompleteField.Put(
            shown: TypingFixLine.shown(correction.fixes, then: added), kept: TypingFixLine.shown(correction.fixes, then: ""),
            fix: .init(replacement: replacement, place: place), personal: known?.personal)
    }

    func typingFixStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        if let personal = suggestion.personal, inlineAnswerFound(before: personal.askedWith).map({ Self.bare($0.answer) }) != personal.text
        {
            return false
        }
        guard let fix = suggestion.fix else { return true }
        guard let told = autocomplete.told else { return false }
        return fix.isStillFor(told, selection: keyContext.flatMap { $0.read.contains(.selectedRange) ? $0.selectedRange : nil })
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

    private struct Value {
        var text: String
        var kept: String
        var personal: AutocompleteField.Personal?

        init(_ answer: InlineAnswer.Answer, askedWith: String, text: String) {
            self.text = text
            personal =
                InputSession.isPersonal(answer.kind)
                ? .init(kind: answer.kind, askedWith: askedWith, text: InputSession.bare(answer)) : nil
            kept = personal == nil ? text : "\(answer.kind) \(text.hashValue)"
        }
    }

    private func typingFixKnown(behind before: String) -> Value? {
        inlineAnswerFound(before: before).map { Value($0.answer, askedWith: before, text: $0.answer.text) }
    }

    private func typingFixValue(_ asked: String, behind before: String) -> Value? {
        let line = Autocomplete.caretLine(before)
        let isWide = Autocomplete.languageText(before).contains(where: \.isWideLetter)
        let told = ToldValue(asked: asked, line: line, now: Platform.current.clock.now, ownZone: services.inlineAnswerPlace().timeZone)
        let form = ["mail": "my email is", "link": "link:"][asked] ?? (isWide ? "是 " : "") + told.inSeason
        guard let answer = inlineAnswerFound(before: form)?.answer else {
            if currencyWaitsForRates(before: form) { services.currencyRates.wanted(mayDownload: autocompleteShowsOn()) {} }
            return nil
        }
        guard told.mayAnswer(answer.kind) else { return nil }
        let text = answer.kind == .sum ? ToldValue.rounded(Self.bare(answer)) : Self.bare(answer)
        return text.isEmpty ? nil : Value(answer, askedWith: form, text: Self.joint(behind: line, answer.kind) + text)
    }

    private static func bare(_ answer: InlineAnswer.Answer) -> String {
        answer.text.trimmingCharacters(in: isPersonal(answer.kind) ? CharacterSet(charactersIn: " ：") : aroundAValue)
    }

    private static func isPersonal(_ kind: InlineAnswer.Kind) -> Bool { kind == .mail || kind == .link }

    private static let aroundAValue = CharacterSet(charactersIn: " =：:（）()约")

    private static func joint(behind line: String, _ kind: InlineAnswer.Kind) -> String {
        guard let last = line.last, !last.isWhitespace else { return "" }
        if last.isWideLetter { return isPersonal(kind) ? ("是到为為给給".contains(last) ? "" : "：") : "" }
        return last.isWide || "=(（\"“".contains(last) ? "" : " "
    }
}
