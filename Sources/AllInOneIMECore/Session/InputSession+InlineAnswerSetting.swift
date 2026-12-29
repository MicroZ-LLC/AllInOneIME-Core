import Foundation

extension InputSession {
    func inlineAnswerSetting(before: String) -> InlineAnswer.Setting {
        let place = services.inlineAnswerPlace(), now = Platform.current.clock.now, config = services.loadSettings()
        var setting = InlineAnswer.Setting(
            now: now, timeZone: place.timeZone, region: place.region, interfaceLanguage: UIText.language,
            writesChinese: config.inputLanguages.contains(.chinese))
        setting.rates = services.currencyRates.current(now: now)
        if InlineAnswer.mayTakeMail(before), !services.autocomplete.cloudState().signedOut { setting.mail = services.accountMail() }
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

    func currencyRatesFollow(_ inserted: String) {
        guard inserted.last?.isLetter == true else { return }
        currencyRatesWanted(before: autocomplete.told.map { $0.before + inserted } ?? autocomplete.typed.text)
    }

    func currencyRatesRouteKnown() {
        guard let waiting = autocomplete.ratesWaitForRoute else { return }
        autocomplete.ratesWaitForRoute = nil
        if waiting.pause == autocomplete.pause { currencyRatesWanted(before: waiting.before) }
    }

    private func currencyRatesWanted(before: String) {
        let pause = autocomplete.pause, routeKnown = autocomplete.fastRoute != nil
        guard autocompleteMayShow(), !routeKnown || autocompleteShowsOn(),
            !services.autocomplete.learning.answersStopped(.currency, in: app),
            InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before))
        else { return }
        guard routeKnown else {
            autocomplete.ratesWaitForRoute = (pause, before)
            return
        }
        let post = tasks.poster()
        services.currencyRates.wanted { post(.suggested(.ratesArrived(pause: pause))) }
    }

    func inlineAnswerSignedOut() {
        AccountMail.forget()
        if autocomplete.suggestion?.answer == .mail { autocompleteEnded(.unseen) }
    }

    func inlineAnswerStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        guard suggestion.answer == .mail else { return true }
        guard !services.autocomplete.cloudState().signedOut, let mail = services.accountMail() else { return false }
        return suggestion.text.hasSuffix(mail)
    }

    func currencyRatesArrived(_ pause: Int) {
        guard pause == autocomplete.pause, autocomplete.reading == nil, autocomplete.suggestion?.isAIs != false,
            autocompleteMayShow()
        else { return }
        (autocomplete.reading, autocomplete.readsForAnswer) = (pause, true)
        emit(.readField(id: pause, focus: fieldSession))
    }
}
