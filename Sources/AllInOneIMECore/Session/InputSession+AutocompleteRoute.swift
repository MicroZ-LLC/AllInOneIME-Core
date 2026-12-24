import Foundation

public enum AutocompleteUpdate: Sendable {
    case answered(Result<Autocomplete.Answer, any Error>, request: Int)
    case routed(Autocomplete.Route?, lookup: Int)
}

extension InputSession {
    func autocompleteRoute(_ config: Config) -> Autocomplete.Route? {
        guard Self.autocompleteRouteIsLookedUp(config) else { return Autocomplete.route(config) }
        guard let route = autocomplete.fastRoute ?? nil else { return nil }
        guard route == .cloud(.hosted) else { return route }
        return config.cloudAutocompleteAllowed && services.autocomplete.cloudIsOpen(uptime: services.uptime()) ? route : nil
    }

    private static func autocompleteRouteIsLookedUp(_ config: Config) -> Bool {
        if case .cli = config.ai { return true }
        return config.provider == .hosted
    }

    func autocompleteTakesMessages() -> Bool { autocompleteMessagesSource() != nil }

    func autocompleteMessagesReader() -> Autocomplete.MessagesReader? {
        guard autocompleteMayRun(), passwordField == .no, !fieldTextStaysHere, !secureInputActive(),
              !caretMayHaveMoved(within: max(AutocompleteField.stillBeforeRead, services.uptime() - autocomplete.keyAt)) else { return nil }
        return autocompleteMessagesSource()
    }

    private func autocompleteMessagesSource() -> Autocomplete.MessagesReader? {
        let config = services.loadSettings()
        guard config.autocomplete, config.agentPageContext, Features.frontContext, case .cloud = autocompleteRoute(config),
              AppClass(app: app) == .chat, !currentField.tellsNoField, passwordField != .unknown else { return nil }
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
        guard autocomplete.active, Self.autocompleteRouteIsLookedUp(config) else {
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
            if case let .failure(error) = result, services.loadSettings().provider == .hosted {
                services.autocomplete.cloudFailed(error, uptime: services.uptime())
            }
            autocompleteAnswered(result, request: request)
        case let .routed(route, lookup):
            guard lookup == autocomplete.routeLookup else { return }
            autocomplete.fastRoute = .some(route)
            if route == nil {
                log.notice("autocomplete: no AI ready for it (none faster than the CLI chosen, or not signed in); off")
            } else if route == .onDevice, autocompleteMayRun(), services.autocomplete.prewarmDue(at: services.uptime()) {
                services.converter.prewarmOnDevice()
            }
        }
    }
}
