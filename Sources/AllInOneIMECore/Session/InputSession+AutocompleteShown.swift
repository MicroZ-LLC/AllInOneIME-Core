import Foundation

extension InputSession {
    func autocompleteShow(_ text: String, kept: Autocomplete.Cache.Entry, fromCache: Bool, put: AutocompleteField.Put? = nil) {
        let now = services.uptime()
        autocomplete.suggestion = AutocompleteField.Suggestion(
            text: text, shownAt: now, kept: kept, place: put?.place, fix: put?.fix, personal: put?.personal)
        let waited = now - autocomplete.pauseStarted
        services.autocomplete.count { $0.shown(text, after: waited, fromCache: fromCache) }
        emit(.ghost(text))
        autocompleteWatchKeys()
    }

    func autocompleteNotShown(_ text: String) {
        guard let suggestion = autocomplete.suggestion, !suggestion.hidden, suggestion.text == text else { return }
        log.notice("autocomplete: no room to show the suggestion")
        autocompleteEnded(.unseen)
    }
}
