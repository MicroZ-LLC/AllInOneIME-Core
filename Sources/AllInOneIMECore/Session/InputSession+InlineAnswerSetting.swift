import Foundation

extension AutocompleteField {
    struct SinceKey {
        var readsAgain = 0
        var told: String?
        var toldLength: Int?
        var tookDown: (text: String, shownAt: TimeInterval)?

        func shownAt(_ text: String) -> TimeInterval? {
            let isTheSame = tookDown?.text.trimmingCharacters(in: .whitespaces) == text.trimmingCharacters(in: .whitespaces)
            return isTheSame ? tookDown?.shownAt : nil
        }
    }
}

extension InputSession {
    private func impersonalAnswerSetting(_ config: Config) -> InlineAnswer.Setting {
        let place = services.inlineAnswerPlace(), now = Platform.current.clock.now
        var setting = InlineAnswer.Setting(
            now: now, timeZone: place.timeZone, region: place.region, interfaceLanguage: UIText.language,
            writesChinese: config.inputLanguages.contains(.chinese))
        setting.rates = services.currencyRates.current(now: now)
        return setting
    }

    func personalAnswerAsked(before: String) -> InlineAnswer.Kind? {
        let config = services.loadSettings()
        return personalAnswerAsked(before: before, in: impersonalAnswerSetting(config), config)
    }

    private func personalAnswerAsked(before: String, in setting: InlineAnswer.Setting, _ config: Config) -> InlineAnswer.Kind? {
        let finders = config.clipboardHistoryOn ? [InlineAnswer.mail, InlineAnswer.link] : [InlineAnswer.mail]
        let asked = finders.first { InlineAnswer.asks(for: $0, before: before, in: setting) }?.kind
        return asked.flatMap { services.autocomplete.learning.answersStopped($0, in: app) ? nil : $0 }
    }

    func inlineAnswerMayCome(before: String) -> Bool { inlineAnswerToCome(before: before) != nil }

    func inlineAnswerToCome(before: String) -> InlineAnswer.Kind? {
        guard let asked = personalAnswerAsked(before: before) else { return inlineAnswerFound(before: before)?.answer.kind }
        return personalAnswersMayShow() ? asked : nil
    }

    func inlineAnswerSetting(before: String) -> InlineAnswer.Setting {
        let config = services.loadSettings()
        var setting = impersonalAnswerSetting(config)
        let (asked, history) = (personalAnswerAsked(before: before, in: setting, config), services.clipboardHistory)
        guard asked != nil, personalAnswersMayShow() else { return setting }
        if asked == .mail {
            setting.mail = services.accountMail()
        } else if history.state() == .recording {
            setting.link = InlineAnswer.recentLink(in: history.items(), now: history.now())
        }
        return setting
    }

    private func personalAnswersMayShow() -> Bool { autocompleteShowsOn() && autocompleteMayShow() }

    func autocompleteShowsOn() -> Bool {
        let signedIn = (autocomplete.fastRoute ?? nil) != nil
        return Autocomplete.switchState(services.loadSettings(), signedIn: signedIn, cloud: services.autocomplete.cloudState()).on
    }

    func inlineAnswerLooksUp(after inserted: String, seen: Date?) {
        guard !inserted.isEmpty, let text = inlineAnswerText(after: inserted), Autocomplete.isBlankToTheLineEnd(text.after) else { return }
        inlineAnswerLooksUp(before: text.before, seen: seen)
    }

    func inlineAnswerNeedsTheField() -> Bool {
        let routeComes = autocomplete.fastRoute == nil && services.loadSettings().cloudAutocompleteAllowed
        guard !autocompleteMayRun(), routeComes || autocompleteShowsOn() else { return false }
        let typed = autocomplete.typed.text
        if personalAnswerAsked(before: typed) != nil { return true }
        return !services.autocomplete.learning.answersStopped(.currency, in: app)
            && InlineAnswer.mayNeedRates(typed: typed, in: inlineAnswerSetting(before: typed))
    }

    func currencyWaitsForRates(before text: String? = nil) -> Bool {
        let typed = text ?? autocomplete.typed.text
        return !services.autocomplete.learning.answersStopped(.currency, in: app)
            && InlineAnswer.wantsRates(before: typed, in: impersonalAnswerSetting(services.loadSettings()))
    }

    func inlineAnswerLooksUp(before: String, seen: Date?) {
        guard autocompleteMayShow() else { return }
        let (rates, personal) = (currencyRatesWanted(before: before, seen: seen), personalAnswerWanted(before: before))
        if rates || personal, autocomplete.fastRoute == nil, services.loadSettings().cloudAutocompleteAllowed {
            autocomplete.answersWaitForRoute = (autocomplete.pause, before, seen)
        }
    }

    func inlineAnswerRouteKnown() {
        guard let waiting = autocomplete.answersWaitForRoute else { return }
        autocomplete.answersWaitForRoute = nil
        if waiting.pause == autocomplete.pause { inlineAnswerLooksUp(before: waiting.before, seen: waiting.seen) }
    }

    private func currencyRatesWanted(before: String, seen: Date?) -> Bool {
        guard !services.autocomplete.learning.answersStopped(.currency, in: app),
            InlineAnswer.wantsRates(before: before, in: inlineAnswerSetting(before: before))
        else { return false }
        let post = tasks.poster(), pause = autocomplete.pause
        let arrived: @Sendable () -> Void = { post(.suggested(.answersArrived(pause: pause))) }
        services.currencyRates.wanted(mayDownload: autocompleteShowsOn(), arrived: arrived)
        if services.currencyRates.current(now: Platform.current.clock.now)?.fetchedAt != seen { arrived() }
        return true
    }

    private func personalAnswerWanted(before: String) -> Bool {
        let setting = inlineAnswerSetting(before: before)
        let asksForMail = InlineAnswer.asks(for: InlineAnswer.mail, before: before, in: setting)
        guard asksForMail || InlineAnswer.asks(for: InlineAnswer.link, before: before, in: setting) else { return false }
        guard autocompleteShowsOn() else { return true }
        let post = tasks.poster(), pause = autocomplete.pause
        let arrived: @Sendable () -> Void = { post(.suggested(.answersArrived(pause: pause))) }
        if let found = inlineAnswerFound(before: before) {
            if autocomplete.suggestion?.answer != found.answer.kind { arrived() }
        } else if asksForMail, setting.mail == nil {
            AccountMail.whenFound(arrived)
        }
        return true
    }

    func inlineAnswerSignedOut() {
        if autocomplete.suggestion?.answer == .mail || autocomplete.suggestion?.personal?.kind == .mail { autocompleteEnded(.unseen) }
    }

    func inlineAnswerStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        guard typingFixStillStands(suggestion), personalAnswerStillStands(suggestion) else { return false }
        guard suggestion.answer != nil else { return true }
        guard !textIsSelectedNow() else { return false }
        guard let told = autocomplete.told else { return true }
        let personal = suggestion.answer == .mail || suggestion.answer == .link ? suggestion.answer : nil
        let readings = autocomplete.typed.readings(of: told.before, answeredFor: suggestion.kept?.before)
        return (told.before.count < suggestion.toldLength ? [told.before] : readings).contains {
            personalAnswerAsked(before: $0) == personal
                && inlineAnswerFound(before: $0, after: told.after)?.answer.text == suggestion.text
        }
    }

    private func textIsSelectedNow() -> Bool { keyContext?.selectedRange?.isEmpty == false }

    private func personalAnswerStillStands(_ suggestion: AutocompleteField.Suggestion) -> Bool {
        guard suggestion.answer == .mail || suggestion.answer == .link else { return true }
        guard let shown = suggestion.kept else { return false }
        let now = InlineAnswer.found(before: shown.before, after: "", in: inlineAnswerSetting(before: shown.before))
        return now?.answer.text.trimmingCharacters(in: .whitespaces) == suggestion.text.trimmingCharacters(in: .whitespaces)
    }

    func inlineAnswerGivesWay(_ suggestion: AutocompleteField.Suggestion) -> Bool? {
        autocompleteEnded(.unseen)
        guard suggestion.answer != nil else { return nil }
        guard personalAnswerStillStands(suggestion), !textIsSelectedNow(), let told = autocomplete.told else { return nil }
        if told.before.count < suggestion.toldLength { autocompleteForgetTyped() }
        if personalAnswerAsked(before: told.before) == nil, autocompleteReading(of: told) == .sure(told.before) {
            guard inlineAnswerRead(told), autocomplete.suggestion != nil else { return nil }
        } else {
            autocompleteSchedulePause()
            autocomplete.readsWithoutAI = autocomplete.pause
        }
        autocomplete.keyOpen = false
        return true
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

    func autocompleteReadCounts(_ id: Int, forAnswer: Bool, beside suggested: AutocompleteField.Suggestion?) -> Bool {
        if forAnswer { return ratesMayChange(suggested) && !caretMayHaveMovedSinceKey() }
        return id == autocomplete.readsBesideSuggestion ? ratesMayChange(suggested) : suggested == nil
    }

    func autocompleteKnows(_ text: FieldText?, _ selection: Range<Int>?, atAPause: Bool) {
        let now = services.uptime()
        if atAPause { autocomplete.sinceKey.told = text?.before }
        autocomplete.sinceKey.toldLength = text?.before.count
        autocomplete.known = text.flatMap { selection?.isEmpty == false ? nil : (withKeysItLacks($0), now, now) }
    }

    func inlineAnswerMayBeWrong(_ told: FieldText?, _ selection: Range<Int>?) -> Bool {
        guard let told, selection?.isEmpty != false, !caretMayHaveMoved(within: services.uptime() - autocomplete.typedAt)
        else { return false }
        switch autocompleteReading(of: told) {
        case .sure, .anotherText: return false
        case let .doubtful(showsAll): return !showsAll || autocomplete.sinceKey.told != told.before
        case .showsNothing:
            return Autocomplete.isBlankToTheLineEnd(told.after)
                && autocomplete.typed.readings(after: told.before).contains {
                    inlineAnswerToCome(before: $0) != nil || currencyWaitsForRates(before: $0)
                }
        }
    }

    func inlineAnswerToCome(where told: String, then inserted: String = "") -> InlineAnswer.Kind? {
        let typed = autocomplete.typed.text
        return [typed, told + inserted, told + typed].lazy.compactMap { self.inlineAnswerToCome(before: $0) }.first
    }

    func inlineAnswerReadsAgain(_ told: FieldText?, forAnswer: Bool, beside suggested: AutocompleteField.Suggestion?) -> Bool {
        guard autocomplete.sinceKey.readsAgain < AutocompleteField.mostReadsAgain else { return false }
        autocomplete.known = nil
        autocomplete.sinceKey.readsAgain += 1
        autocomplete.sinceKey.told = forAnswer ? nil : told?.before
        log.notice("autocomplete: the field doesn't tell what was typed yet; read again")
        autocompleteSchedulePause()
        let pause = autocomplete.pause
        if suggested == nil { autocomplete.readsWithoutAI = pause } else { autocomplete.readsBesideSuggestion = pause }
        return true
    }

    func autocompleteReading(of told: FieldText, typed: String? = nil, then inserted: String = "") -> Autocomplete.Typed.Reading {
        let typed = typed.map(Autocomplete.Typed.init) ?? autocomplete.typed
        return typed.reading(of: told.before) { inlineAnswerToCompare(before: $0 + inserted, after: told.after) }
    }

    private func inlineAnswerToCompare(before: String, after: String) -> String? {
        guard Autocomplete.isBlankToTheLineEnd(after) else { return nil }
        guard let asked = personalAnswerAsked(before: before) else { return inlineAnswerFound(before: before, after: after)?.answer.text }
        return before.last?.isWhitespace == true ? asked.rawValue : " " + asked.rawValue
    }

    func withKeysItLacks(_ told: FieldText) -> FieldText {
        guard !caretMayHaveMoved(within: services.uptime() - autocomplete.typedAt), case let .sure(before) = autocompleteReading(of: told)
        else { return told }
        return FieldText(before: before, after: told.after)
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
