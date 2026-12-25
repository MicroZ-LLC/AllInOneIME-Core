import Foundation

extension InputSession {
    private static let firstLook: TimeInterval = 0.3, slowestLook: TimeInterval = 2, stillOnItsWay: TimeInterval = 0.15

    func autocompleteWatchKeys() {
        guard let suggestion = autocomplete.suggestion else { return }
        autocomplete.keyWatch += 1
        let shownFor = services.uptime() - suggestion.shownAt
        emit(.startTimer(.autocompleteKeys(autocomplete.keyWatch), after: min(max(Self.firstLook, shownFor / 10), Self.slowestLook)))
    }

    func autocompleteLookForKeys(_ watch: Int) {
        guard watch == autocomplete.keyWatch, let suggestion = autocomplete.suggestion else { return }
        let sinceSeen = services.uptime() - max(suggestion.shownAt, autocomplete.keyAt) - AutocompleteField.keyMargin
        guard sinceSeen > 0, services.keyPressedWithin(sinceSeen), !services.keyPressedWithin(Self.stillOnItsWay) else {
            return autocompleteWatchKeys()
        }
        log.notice("autocomplete: a key only the app saw; the suggestion taken down")
        autocompleteLeft(.unseen)
    }
}
