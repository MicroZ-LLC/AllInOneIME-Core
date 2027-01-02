import Foundation

extension SettingsSchema {
    static let removedCandidatesField = "removedCandidates"
    static let removedCandidatesShown = 300

    mutating func removedCandidates(_ fields: inout [Field]) {
        let removed = config.removedCandidates
        guard platform == .windows, !removed.isEmpty else { return }
        let store = store
        var list = Field(
            id: Self.removedCandidatesField, kind: .items, label: tr("删掉的候选词", "Removed candidates"),
            help: tr("\(removed.count) 个，新的在前", "\(removed.count), the newest first"))
        list.items = removed.suffix(Self.removedCandidatesShown).reversed().map {
            SettingsDocument.Item(id: $0, title: $0, actions: [SettingsAction.show])
        }
        add(list, to: &fields)
        handlers[list.id] = { action in
            guard action.name == SettingsAction.show, let text = action.item else {
                return .failure(SettingsProblem(.notChangeable, field: action.field, message: SettingsService.notChangeable))
            }
            store.restoreCandidate(text)
            return store.saveError.map { .failure(SettingsProblem(.failed, field: action.field, message: $0)) }
                ?? .success(SettingsActionOutcome())
        }
    }
}
