import Foundation

struct InlineAnswerTaken: Equatable {
    var kind: InlineAnswer.Kind
    var notTakenBefore: Int
}

extension InputSession {
    func inlineAnswerWants(for key: KeyEvent, given context: FieldContext, mayRead: Bool) -> FieldContext.Parts {
        if key.key == .tab, autocomplete.suggestion?.place != nil, mayRead || typingFixMayReadAgain(given: context) {
            return [.selectedRange, .text]
        }
        guard mayRead, autocomplete.active, !composer.isComposing, !(context.field ?? field).textStaysHere else { return [] }
        if let suggestion = autocomplete.suggestion, suggestion.answer != nil,
            Autocomplete.tab(key, shownFor: services.uptime() - suggestion.shownAt) == .accept
        {
            return [.selectedRange, .text]
        }
        guard
            key.modifiers.isDisjoint(with: [.command, .control]), let typed = key.printableText,
            typed == "=" || typed == "＝" || promiseMayClose(with: typed)
                || inlineAnswerMayCome(before: autocomplete.typed.text + typed),
            autocompleteMayShow()
        else { return [] }
        return [.selectedRange, .text]
    }

    func autocompleteTextTold() -> FieldText? {
        guard let context = keyContext, context.read.contains(.text), !composer.isComposing, !currentField.textStaysHere,
            !fieldMayNotBeRead() || typingFixMayReadAgain(given: context)
        else { return nil }
        return context.text
    }

    func autocompleteForgetTyped(by key: KeyEvent? = nil) {
        autocomplete.typed.forget()
        autocomplete.typedFromLineStart = key?.key == .enter || key?.key == .keypadEnter
    }

    func autocompleteBackspace() {
        if autocomplete.typed.text.isEmpty { autocomplete.typedFromLineStart = false }
        autocomplete.typed.backspace()
    }

    func autocompleteTypedLine(_ typed: String, caret: Int?) -> FieldText? {
        let length = typed.utf16.count
        let startsField = caret.map { (length - 1...length).contains($0) } ?? false
        return !typed.isEmpty && (autocomplete.typedFromLineStart || startsField) ? FieldText(before: typed, after: "") : nil
    }

    func inlineAnswerAfterKey(_ inserted: String) -> Bool {
        let mayShow = !inserted.isEmpty && autocompleteMayShow()
        let text = mayShow ? inlineAnswerText(after: inserted) : nil
        let found = text.flatMap { inlineAnswerFound(before: $0.before, after: $0.after) }
        let mayCome = found == nil && mayShow && text == nil
        if mayCome, autocompleteGoesOn(with: inserted) {
            autocompleteSchedulePause()
            autocomplete.readsBesideSuggestion = autocomplete.pause
            return false
        }
        let coming = mayCome ? inlineAnswerToCome(where: autocomplete.told?.before ?? "", then: inserted) : found?.answer.kind
        let waitsForRates = mayShow && text == nil && autocomplete.suggestion?.isAIs == true && currencyWaitsForRates()
        currencyGoesOn(with: inserted, found: found)
        inlineAnswerTakeDown(for: coming ?? (waitsForRates ? .currency : nil), found: found, inserted: inserted)
        if let text, let found {
            let now = services.uptime()
            autocomplete.known = (text, now, now)
            return inlineAnswerShow(found, in: text)
        }
        guard mayShow, text == nil, autocomplete.suggestion == nil else { return false }
        guard coming != nil else {
            guard waitsForRates || inlineAnswerNeedsTheField() else { return false }
            autocompleteSchedulePause()
            autocomplete.readsWithoutAI = autocomplete.pause
            return true
        }
        autocompleteSchedulePause()
        autocomplete.readsWithoutAI = autocomplete.pause
        (autocomplete.reading, autocomplete.readsForAnswer) = (autocomplete.pause, true)
        emit(.readField(id: autocomplete.pause, focus: fieldSession))
        return true
    }

    private func autocompleteGoesOn(with inserted: String) -> Bool {
        guard let suggestion = autocomplete.suggestion, suggestion.isAIs, autocompleteMayRun() else { return false }
        return suggestion.text.hasPrefix(inserted) && suggestion.text != inserted
    }

    private func inlineAnswerTakeDown(for coming: InlineAnswer.Kind?, found: InlineAnswer.Found?, inserted: String) {
        guard let suggestion = autocomplete.suggestion else { return }
        if suggestion.answer != nil { autocomplete.sinceKey.tookDown = (suggestion.text, suggestion.shownAt) }
        if suggestion.answer == .currency, found?.answer.kind != .currency, InlineAnswer.mayNameATarget(inserted), !inserted.isEmpty {
            autocompleteEnded(.unseen)
            autocomplete.typedAfterMoney = inserted
        } else if let kind = suggestion.answer {
            let wordGoesOn = suggestion.mayBeUnfinished && inserted.first.map { $0.isASCII && $0.isLetter } == true
            autocompleteEnded(coming == kind || wordGoesOn ? .unseen : .dismissed)
        } else if coming != nil {
            autocompleteEnded(suggestion.text == inserted ? .typedThrough : suggestion.text.hasPrefix(inserted) ? .unseen : .dismissed)
        }
    }

    func inlineAnswerText(after inserted: String) -> FieldText? {
        if let told = autocomplete.told {
            let typed = String(autocomplete.typed.text.dropLast(inserted.count))
            switch autocompleteReading(of: told, typed: typed, then: inserted) {
            case let .sure(before): return FieldText(before: before + inserted, after: told.after)
            case .doubtful(showsAll: true) where autocomplete.known?.text.before == told.before + inserted: return autocomplete.known?.text
            case .doubtful, .showsNothing, .anotherText: return nil
            }
        }
        guard let known = autocomplete.known, !caretMayHaveMoved(within: services.uptime() - known.readAt),
            autocompleteReading(of: known.text) == .sure(known.text.before)
        else { return nil }
        return known.text
    }

    func inlineAnswerRead(_ text: FieldText) -> Bool {
        guard !caretMayHaveMovedSinceKey() || personalAnswerAsked(before: text.before) == nil,
            let found = inlineAnswerFound(before: text.before, after: text.after)
        else { return false }
        return inlineAnswerShow(found, in: text)
    }

    func inlineAnswerFound(before: String, after: String = "") -> InlineAnswer.Found? {
        guard Autocomplete.isBlankToTheLineEnd(after),
            let found = InlineAnswer.found(before: before, after: after, in: inlineAnswerSetting(before: before)),
            !services.autocomplete.learning.answersStopped(found.answer.kind, in: app),
            !services.autocomplete.isRejected(inlineAnswerEntry(found, FieldText(before: before, after: after)))
        else { return nil }
        return found
    }

    private func inlineAnswerEntry(_ found: InlineAnswer.Found, _ text: FieldText) -> Autocomplete.Cache.Entry {
        let answer = found.answer, isPersonal = answer.kind == .mail || answer.kind == .link
        var before = String(text.before.suffix(Autocomplete.beforeLimit))
        if before.last?.isWhitespace == true { before.removeLast() }
        let added = answer.text.trimmingCharacters(in: .whitespaces)
        let kept = isPersonal ? "\(answer.kind) \(added.hashValue)" : added
        return Autocomplete.Cache.Entry(kept, for: .init(before: before, after: Autocomplete.following(text.after)), in: app)
    }

    private func inlineAnswerShow(_ found: InlineAnswer.Found, in text: FieldText) -> Bool {
        let leftToTheSystem = found.answer.kind == .sum && services.systemAnswersSums(app)
        if leftToTheSystem {
            autocompleteEnded(.unseen)
            return true
        }
        guard autocomplete.suggestion?.answer != found.answer.kind || autocomplete.suggestion?.text != found.answer.text
        else { return true }
        autocompleteEnded(.unseen)
        if found.answer.kind == .currency { autocomplete.typedAfterMoney = nil }
        autocomplete.suggestion = AutocompleteField.Suggestion(
            text: found.answer.text, shownAt: autocomplete.sinceKey.shownAt(found.answer.text) ?? services.uptime(),
            kept: inlineAnswerEntry(found, text), answer: found.answer.kind, mayBeUnfinished: found.mayBeUnfinished,
            toldLength: autocomplete.sinceKey.toldLength ?? autocomplete.told?.before.count ?? 0)
        log.notice("autocomplete: an inline answer up (\(found.answer.kind.rawValue))")
        emit(.ghost(found.answer.text))
        autocompleteWatchKeys()
        return true
    }

    func inlineAnswerTaken(_ suggestion: AutocompleteField.Suggestion) -> InlineAnswerTaken? {
        guard let kind = suggestion.answer, let app else { return nil }
        return InlineAnswerTaken(kind: kind, notTakenBefore: services.autocomplete.learning.answersNotTaken(kind, in: app))
    }

    func inlineAnswerEnded(_ kind: InlineAnswer.Kind, taken: Bool) {
        guard let app else { return }
        services.autocomplete.learn { $0.setAnswersNotTaken(taken ? 0 : $0.answersNotTaken(kind, in: app) + 1, kind, in: app) }
        if services.autocomplete.learning.answersStopped(kind, in: app) {
            log.notice(
                "autocomplete: inline answers (\(kind.rawValue)) stopped in an app: none of the last \(Autocomplete.Learning.answersInARow) was taken"
            )
        }
    }

    func inlineAnswerTakenBack(_ answer: InlineAnswerTaken) {
        log.notice("autocomplete: ⌘Z right after an inline answer went in: not taken after all")
        guard let app else { return }
        services.autocomplete.learn { $0.setAnswersNotTaken(answer.notTakenBefore + 1, answer.kind, in: app) }
    }

    func autocompleteHeldBack(_ end: SuggestionEnd) {
        guard var suggestion = autocomplete.suggestion, !suggestion.hidden else { return }
        guard suggestion.isAIs else {
            let mayGoOn = suggestion.answer == .currency && end == .dismissed
            autocompleteEnded(mayGoOn ? .unseen : end)
            if mayGoOn { autocomplete.typedAfterMoney = "" }
            return
        }
        suggestion.hidden = true
        autocomplete.suggestion = suggestion
        emit(.ghost(nil))
    }

    func autocompleteSettle() {
        guard let suggestion = autocomplete.suggestion else { return }
        if composer.isComposing { return autocompleteHeldBack(.unseen) }
        let mayStay = suggestion.isAIs ? autocompleteMayRun() : autocompleteMayShow()
        if suggestion.hidden || !mayStay { autocompleteEnded(.unseen) }
    }
}
