import Foundation

public enum AutocompleteUpdate: Sendable {
    case answered(Result<Autocomplete.Answer, any Error>, request: Int)
    case routed(Autocomplete.Route?, lookup: Int)
    case answersArrived(pause: Int)
}

extension InputSession {
    func autocompleteRoute(_ config: Config) -> Autocomplete.Route? {
        guard config.cloudAutocompleteAllowed, let route = autocomplete.fastRoute ?? nil,
            services.autocomplete.cloudIsOpen(uptime: services.uptime())
        else { return nil }
        return route
    }

    func autocompleteTakesMessages() -> Bool { autocompleteMessagesSource() != nil }

    func autocompleteMessagesReader() -> Autocomplete.MessagesReader? {
        guard autocompleteMayRun(), passwordField == .no, !fieldTextStaysHere, !secureInputActive(),
            !caretMayHaveMoved(within: max(AutocompleteField.stillBeforeRead, services.uptime() - autocomplete.keyAt))
        else { return nil }
        return autocompleteMessagesSource()
    }

    private func autocompleteMessagesSource() -> Autocomplete.MessagesReader? {
        let config = services.loadSettings()
        guard config.autocomplete, config.agentPageContext, Features.frontContext, case .cloud = autocompleteRoute(config),
            AppClass(app: app) == .chat, !currentField.tellsNoField, passwordField != .unknown
        else { return nil }
        return services.recentMessages(app)
    }

    func autocompleteKept(for request: Autocomplete.Context) -> (rest: String, entry: Autocomplete.Cache.Entry)? {
        guard let kept = services.autocomplete.kept(for: request, in: app), !autocompleteTakesMessages() else { return nil }
        return kept
    }

    func autocompleteUserMoved(within seconds: TimeInterval) -> Bool {
        caretMayHaveMoved(within: seconds) || services.keyPressedWithin(seconds)
    }

    func autocompleteLookUpRoute(_ config: Config) {
        autocomplete.routeLookup += 1
        guard autocomplete.active, config.cloudAutocompleteAllowed else {
            autocomplete.fastRoute = nil
            return
        }
        let (converter, app, lookup) = (services.converter, self.app, autocomplete.routeLookup)
        tasks.start(nil) { post in
            post(.suggested(.routed(converter.autocompleteRoute(app: app), lookup: lookup)))
        }
    }

    func autocompleteUpdate(_ update: AutocompleteUpdate) {
        switch update {
        case let .answered(result, request):
            if case let .failure(error) = result {
                services.autocomplete.cloudFailed(error, uptime: services.uptime())
                if case ProviderError.signedOut = error { inlineAnswerSignedOut() }
            }
            autocompleteAnswered(result, request: request)
        case let .answersArrived(pause): inlineAnswersArrived(pause)
        case let .routed(route, lookup):
            guard lookup == autocomplete.routeLookup else { return }
            autocomplete.fastRoute = .some(route)
            if route == nil {
                log.notice("autocomplete: not signed in to AllInOneIME; off")
            }
            inlineAnswerRouteKnown()
        }
    }

    func autocompleteTakeSettings(_ config: Config) {
        let info = FieldInfo(app: app, terminal: terminal, secure: field.secure)
        autocomplete.active =
            Autocomplete.isOn(in: app, config: config, stopped: false)
            && Autocomplete.blocker(in: info, secureInput: false, config: config, composing: false, translating: false) == nil
        if !autocomplete.active { (autocomplete.known, autocomplete.sinceKey) = (nil, .init()) }
        autocompleteLookUpRoute(config)
    }
}
