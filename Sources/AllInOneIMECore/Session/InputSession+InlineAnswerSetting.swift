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
        guard inserted.last?.isLetter == true, autocompleteMayShow(), autocompleteShowsOn(),
            !services.autocomplete.learning.answersStopped(.currency, in: app)
        else { return }
        let before = autocomplete.told.map { $0.before + inserted } ?? autocomplete.typed.text
        guard InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before)) else { return }
        let post = tasks.poster(), pause = autocomplete.pause
        services.currencyRates.wanted { post(.suggested(.ratesArrived(pause: pause))) }
    }

    func currencyRatesArrived(_ pause: Int) {
        guard pause == autocomplete.pause, autocomplete.reading == nil, autocomplete.suggestion?.isAIs != false,
            autocompleteMayShow()
        else { return }
        (autocomplete.reading, autocomplete.readsForAnswer) = (pause, true)
        emit(.readField(id: pause, focus: fieldSession))
    }
}
