import Foundation

struct InlineAnswerWays: Equatable {
    var typed: String
    var added: String
    var alone: String?
    var replaces: Bool

    init(_ found: InlineAnswer.Found, typed line: String, caret: Int?) {
        let expression = String(line.suffix(found.length))
        typed = expression
        added = found.answer.text
        alone = caret.map { $0 >= expression.utf16.count } == true ? found.answer.alone : nil
        replaces = alone != nil && found.answer.replaces
    }

    var shown: String { alone.map { replaces ? "→ " + $0 : added } ?? added }
}

extension InputSession {
    var inlineAnswerMayReplace: Bool { services.inlineAnswersReplace && !currentField.terminal }

    func inlineAnswerWantsCaret(for key: KeyEvent) -> Bool {
        key.key == .tab && autocomplete.suggestion?.ways?.alone != nil
    }

    func autocompleteTabUse(_ event: KeyEvent, _ suggestion: AutocompleteField.Suggestion) -> Autocomplete.TabUse? {
        let shownFor = services.uptime() - suggestion.shownAt
        let other = event.key == .tab && event.modifiers.subtracting(.capsLock).subtracting(.sides) == .shift
        guard other, let ways = suggestion.ways, ways.alone != nil, inlineAnswerPlace(ways) != nil, shownFor >= Autocomplete.tabGrace
        else { return Autocomplete.tab(event, shownFor: shownFor) }
        return .accept
    }

    func autocompleteTake(_ suggestion: AutocompleteField.Suggestion, with event: KeyEvent) {
        let now = services.uptime()
        let ways = suggestion.ways, other = event.modifiers.contains(.shift)
        if let ways, let alone = ways.alone, ways.replaces != other, let range = inlineAnswerPlace(ways) {
            inlineAnswerReplace(ways, with: alone, at: range)
        } else {
            let text = ways?.added ?? suggestion.text
            perform([.commit(text)])
            suggestionsGhostTaken(text)
            autocomplete.typed.add(text)
        }
        let answer = inlineAnswerTaken(suggestion)
        autocompleteEnded(.accepted)
        log.notice("autocomplete: suggestion taken (\(suggestion.text.count) characters)")
        autocomplete.typedAt = now
        autocomplete.taken = .init(at: now, characters: suggestion.typed + suggestion.text.count, answer: answer)
        autocomplete.keyOpen = false
        autocompleteSchedulePause()
    }

    private func inlineAnswerPlace(_ ways: InlineAnswerWays) -> Range<Int>? {
        guard inlineAnswerMayReplace, let selection = keyContext?.selectedRange, selection.isEmpty else { return nil }
        let start = selection.lowerBound - ways.typed.utf16.count
        return start >= 0 ? start..<selection.lowerBound : nil
    }

    private func inlineAnswerReplace(_ ways: InlineAnswerWays, with alone: String, at range: Range<Int>) {
        emit(.checkNextReplace(ReplacementCheck(expected: ways.typed, otherwise: ways.added)))
        emit(.replace(alone, range: range))
        lastTyped.forget()
        followEnglishInserted(alone)
        suggestionsBoundary()
        suggestionsUpdate()
        let typed = autocomplete.typed.text
        autocomplete.typed.forget()
        if typed.hasSuffix(ways.typed) { autocomplete.typed.add(typed.dropLast(ways.typed.count) + alone) }
    }

    func inlineAnswerSetting(before: String) -> InlineAnswer.Setting {
        let place = services.inlineAnswerPlace(), now = Platform.current.clock.now, config = services.loadSettings()
        var setting = InlineAnswer.Setting(
            now: now, timeZone: place.timeZone, region: place.region, interfaceLanguage: UIText.language,
            writesChinese: config.inputLanguages.contains(.chinese))
        setting.rates = services.currencyRates.current(now: now)
        if InlineAnswer.mayTakeMail(before) { setting.mail = services.accountMail() }
        let history = services.clipboardHistory
        if InlineAnswer.mayTakeLink(before), config.clipboardHistoryOn, history.state() == .recording {
            setting.link = InlineAnswer.recentLink(in: history.items(), now: history.now())
        }
        return setting
    }

    func currencyRatesFollow(_ inserted: String) {
        guard inserted.last?.isLetter == true, autocompleteMayShow(), !services.autocomplete.learning.answersStopped(.currency, in: app)
        else { return }
        let before = autocomplete.told.map { $0.before + inserted } ?? autocomplete.typed.text
        guard InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before)) else { return }
        let deliver = tasks.deliver, pause = autocomplete.pause
        autocomplete.waitsForRates = pause
        services.currencyRates.wanted { deliver(.timer(.autocomplete(pause))) }
    }
}
