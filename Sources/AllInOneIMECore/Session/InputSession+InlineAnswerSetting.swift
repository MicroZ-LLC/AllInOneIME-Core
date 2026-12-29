import Foundation

extension InputSession {
    func inlineAnswerSetting(before: String) -> InlineAnswer.Setting {
        let place = services.inlineAnswerPlace(), now = Platform.current.clock.now, config = services.loadSettings()
        var setting = InlineAnswer.Setting(
            now: now, timeZone: place.timeZone, region: place.region, interfaceLanguage: UIText.language,
            writesChinese: config.inputLanguages.contains(.chinese))
        setting.rates = services.currencyRates.current(now: now)
        if InlineAnswer.asks(for: InlineAnswer.mail, before: before, in: setting), autocompleteShowsOn() {
            setting.mail = services.accountMail()
        }
        let history = services.clipboardHistory
        if config.clipboardHistoryOn, InlineAnswer.asks(for: InlineAnswer.link, before: before, in: setting),
            history.state() == .recording
        {
            setting.link = InlineAnswer.recentLink(in: history.items(), now: history.now())
        }
        return setting
    }

    private func autocompleteShowsOn() -> Bool {
        let signedIn = (autocomplete.fastRoute ?? nil) != nil
        return Autocomplete.switchState(services.loadSettings(), signedIn: signedIn, cloud: services.autocomplete.cloudState()).on
    }

    func inlineAnswerLooksUp(after inserted: String, seen: Date?) {
        currencyRatesFollow(inserted, seen: seen)
        if !inserted.isEmpty { accountMailWanted(before: autocompleteLine(after: inserted)) }
    }

    func inlineAnswerLooksUp(before: String) {
        currencyRatesWanted(before: before, seen: services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt)
        accountMailWanted(before: before)
    }

    private func autocompleteLine(after inserted: String) -> String {
        autocomplete.told.map { $0.before + inserted } ?? autocomplete.typed.text
    }

    func currencyRatesFollow(_ inserted: String, seen: Date?) {
        guard inserted.last?.isLetter == true, autocompleteMayShow() else { return }
        let before = autocompleteLine(after: inserted)
        guard currencyRatesWanted(before: before, seen: seen) else { return }
        if autocomplete.fastRoute == nil, services.loadSettings().cloudAutocompleteAllowed {
            autocomplete.ratesWaitForRoute = (autocomplete.pause, inserted.count, seen)
        }
    }

    @discardableResult
    func currencyRatesWanted(before: String, seen: Date?) -> Bool {
        guard !services.autocomplete.learning.answersStopped(.currency, in: app),
            InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before))
        else { return false }
        let post = tasks.poster(), pause = autocomplete.pause
        let arrived: @Sendable () -> Void = { post(.suggested(.answersArrived(pause: pause))) }
        services.currencyRates.wanted(mayDownload: autocompleteShowsOn(), arrived: arrived)
        if services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt != seen { arrived() }
        return true
    }

    func currencyRatesRouteKnown() {
        guard let waiting = autocomplete.ratesWaitForRoute else { return }
        autocomplete.ratesWaitForRoute = nil
        if waiting.pause == autocomplete.pause {
            let typed = String(autocomplete.typed.text.suffix(waiting.characters))
            currencyRatesFollow(typed, seen: waiting.seen)
        }
    }

    private func accountMailWanted(before: String) {
        let setting = inlineAnswerSetting(before: before)
        guard setting.mail == nil, InlineAnswer.asks(for: InlineAnswer.mail, before: before, in: setting), autocompleteMayShow(),
            autocompleteShowsOn()
        else { return }
        let post = tasks.poster(), pause = autocomplete.pause
        AccountMail.whenFound { post(.suggested(.answersArrived(pause: pause))) }
    }

    func inlineAnswerSignedOut() {
        AccountMail.forget()
        if autocomplete.suggestion?.answer == .mail { autocompleteEnded(.unseen) }
    }

    func inlineAnswerStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        guard suggestion.answer == .mail || suggestion.answer == .link else { return true }
        guard let shown = suggestion.kept else { return false }
        let now = InlineAnswer.found(before: shown.before, after: "", in: inlineAnswerSetting(before: shown.before))
        return now?.answer.text == suggestion.text
    }

    func currencyGoesOn(with inserted: String, found: InlineAnswer.Found?) {
        guard let typed = autocomplete.typedAfterMoney else { return }
        if found?.answer.kind == .currency {
            autocomplete.typedAfterMoney = nil
        } else if !inserted.isEmpty, InlineAnswer.mayNameATarget(typed + inserted) {
            autocomplete.typedAfterMoney = typed + inserted
        } else {
            currencyNotTaken()
        }
    }

    func currencyNotTaken() {
        guard autocomplete.typedAfterMoney != nil else { return }
        autocomplete.typedAfterMoney = nil
        inlineAnswerEnded(.currency, taken: false)
    }

    func caretMayHaveMovedSinceKey() -> Bool { caretMayHaveMoved(within: services.uptime() - autocomplete.keyAt) }

    func ratesMayChange(_ suggestion: AutocompleteField.Suggestion?) -> Bool {
        suggestion.map { $0.isAIs || $0.answer == .currency } ?? true
    }

    func inlineAnswersArrived(_ pause: Int) {
        guard pause == autocomplete.pause, autocomplete.reading == nil, ratesMayChange(autocomplete.suggestion), autocompleteMayShow(),
            !caretMayHaveMovedSinceKey()
        else { return }
        (autocomplete.reading, autocomplete.readsForAnswer) = (pause, true)
        emit(.readField(id: pause, focus: fieldSession))
    }
}
