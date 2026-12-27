import Foundation

public struct AutocompleteSettings: Sendable {
    public var cloudState: @Sendable () -> Autocomplete.CloudState
    public var accountChanged: @Sendable () -> Void

    public init(store: AutocompleteStore) {
        cloudState = { store.cloudState() }
        accountChanged = { store.cloudAccountChanged() }
    }
}

extension SettingsSchema {
    static let autocompleteField = "autocomplete"

    mutating func autocompleteFields() -> [Field] {
        guard let autocomplete, hosted != nil else { return [] }
        let state = Autocomplete.switchState(config, signedIn: keySource(.hosted) != .none, cloud: autocomplete.cloudState())
        let words = Autocomplete.Words(language: UIText.language)
        var told = config
        told.agentPageContext = false
        let help = [
            tr("停一下，光标后出现灰字，按 Tab 接受", "Pause, and the rest of the sentence shows in gray after the caret; Tab takes it"),
            words.destination(told),
        ].joined(separator: "\n")
        var field = toggle(Self.autocompleteField, AIConfig.Text(language: UIText.language).autocompleteLabel, help, state.on)
        field.status = state.reason.map(words.reason)
        if state.reason == .signIn { field.actions = [SettingsAction.signIn] }
        var fields: [Field] = []
        let (store, needsSignIn) = (store, state.reason == .signIn)
        add(field, to: &fields) { value in
            if needsSignIn, Self.bool(value) {
                throw SettingsProblem(.failed, field: Self.autocompleteField, message: words.reason(.signIn))
            }
            store.config.turnAutocomplete(Self.bool(value))
        }
        return fields
    }
}

extension SettingsService {
    public var autocomplete: AutocompleteSettings? {
        get { hooks.withLock { $0.autocomplete } }
        set { hooks.withLock { $0.autocomplete = newValue } }
    }

    func account(_ action: SettingsAction) async -> String? {
        let failure = await hosted?.perform(action) ?? nil
        guard action.name == SettingsAction.signIn, failure == nil, !Task.isCancelled else {
            if failure == nil { autocomplete?.accountChanged() }
            return failure
        }
        let unsaved = changing { () -> String? in
            let turnsOn = action.field == SettingsSchema.autocompleteField
            guard turnsOn || store.config.cloudAutocompleteMac != nil else { return nil }
            if let broken = store.loadError { return broken }
            if turnsOn { store.config.turnAutocomplete(true) } else { store.config.cloudAutocompleteMac = nil }
            let failures = store.failedSaves
            store.save()
            return store.failedSaves == failures ? nil : store.saveError ?? ""
        }
        autocomplete?.accountChanged()
        return unsaved
    }

    func accountNow(_ action: SettingsAction) -> String? {
        let failure = hosted?.performNow(action) ?? nil
        if action.name == SettingsAction.signOut, failure == nil { autocomplete?.accountChanged() }
        return failure
    }
}
