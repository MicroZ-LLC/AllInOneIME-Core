import Foundation

extension InputSession {
    func inlineAnswerSetting(before: String) -> InlineAnswer.Setting {
        let place = services.inlineAnswerPlace(), now = Platform.current.clock.now, config = services.loadSettings()
        var setting = InlineAnswer.Setting(
            now: now, timeZone: place.timeZone, region: place.region, interfaceLanguage: UIText.language,
            writesChinese: config.inputLanguages.contains(.chinese))
        setting.rates = services.currencyRates.current(now: now)
        if InlineAnswer.mayTakeMail(before), autocompleteShowsOn() { setting.mail = services.accountMail() }
        let history = services.clipboardHistory
        if InlineAnswer.mayTakeLink(before), config.clipboardHistoryOn, history.state() == .recording {
            setting.link = InlineAnswer.recentLink(in: history.items(), now: history.now())
        }
        return setting
    }

    private func autocompleteShowsOn() -> Bool {
        let signedIn = (autocomplete.fastRoute ?? nil) != nil
        return Autocomplete.switchState(services.loadSettings(), signedIn: signedIn, cloud: services.autocomplete.cloudState()).on
    }

    func currencyRatesFollow(_ inserted: String, seen: Date?) {
        let pause = autocomplete.pause, routeKnown = autocomplete.fastRoute != nil
        guard inserted.last?.isLetter == true, autocompleteMayShow(),
            routeKnown ? autocompleteShowsOn() : services.loadSettings().cloudAutocompleteAllowed,
            !services.autocomplete.learning.answersStopped(.currency, in: app)
        else { return }
        let before = autocomplete.told.map { $0.before + inserted } ?? autocomplete.typed.text
        guard InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before)) else { return }
        guard routeKnown else {
            autocomplete.ratesWaitForRoute = (pause, inserted.count, seen)
            return
        }
        let post = tasks.poster()
        let arrived: @Sendable () -> Void = { post(.suggested(.ratesArrived(pause: pause))) }
        services.currencyRates.wanted(arrived: arrived)
        if services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt != seen { arrived() }
    }

    func currencyRatesRouteKnown() {
        guard let waiting = autocomplete.ratesWaitForRoute else { return }
        autocomplete.ratesWaitForRoute = nil
        if waiting.pause == autocomplete.pause {
            let typed = String(autocomplete.typed.text.suffix(waiting.characters))
            currencyRatesFollow(typed, seen: waiting.seen)
        }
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

    func currencyRatesArrived(_ pause: Int) {
        guard pause == autocomplete.pause, autocomplete.reading == nil, ratesMayChange(autocomplete.suggestion), autocompleteMayShow(),
            !caretMayHaveMovedSinceKey()
        else { return }
        (autocomplete.reading, autocomplete.readsForAnswer) = (pause, true)
        emit(.readField(id: pause, focus: fieldSession))
    }
}
