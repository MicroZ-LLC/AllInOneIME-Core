import Foundation

public enum AutocompleteUpdate: Sendable {
    case answered(Result<Autocomplete.Answer, any Error>, request: Int)
    case routed(Autocomplete.Route?, lookup: Int)
}

extension InputSession {
    func autocompleteRoute(_ config: Config) -> Autocomplete.Route? {
        guard case .cli = config.ai else { return Autocomplete.route(config) }
        return autocomplete.fastRoute ?? nil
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
        guard autocomplete.active, case .cli = config.ai else {
            autocomplete.fastRoute = nil
            return
        }
        let (converter, app, lookup) = (services.converter, self.app, autocomplete.routeLookup)
        tasks.start(nil) { post in
            let fast = try? converter.fastSettings(app: app)
            post(.suggested(.routed(fast.flatMap { $0.slow ? nil : Autocomplete.route($0.config) }, lookup: lookup)))
        }
    }

    func autocompleteUpdate(_ update: AutocompleteUpdate) {
        switch update {
        case let .answered(result, request):
            autocompleteAnswered(result, request: request)
        case let .routed(route, lookup):
            guard lookup == autocomplete.routeLookup else { return }
            autocomplete.fastRoute = .some(route)
            if route == nil {
                log.notice("autocomplete: no faster AI than the CLI chosen; off")
            } else if route == .onDevice, autocompleteMayRun(), services.autocomplete.prewarmDue(at: services.uptime()) {
                services.converter.prewarmOnDevice()
            }
        }
    }
}
