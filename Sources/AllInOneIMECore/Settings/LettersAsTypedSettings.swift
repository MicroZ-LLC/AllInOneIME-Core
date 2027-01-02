import Foundation

public struct LettersAsTypedSettings: Sendable {
    var count: @Sendable () -> Int
    var forget: @Sendable () -> Void
    var habits: @Sendable (Config) -> [LearnedItem] = { _ in [] }
    var forgetHabit: @Sendable (LearnedItem) -> Void = { _ in }
    var selectionOff: @Sendable () -> [String] = { [] }
    var forgetSelectionOff: @Sendable (_ app: String) -> Void = { _ in }
    var forgetAll: @Sendable () -> Void = {}
    public var countsWeek: @Sendable () -> Bool = { false }
    public var forgetWeek: @Sendable () -> Void = {}

    public init(count: @escaping @Sendable () -> Int, forget: @escaping @Sendable () -> Void) {
        (self.count, self.forget) = (count, forget)
    }

    public init(_ learned: LearnedStore) {
        self.init(count: { learned.lettersAsTypedCount }, forget: { learned.forgetLettersAsTyped() })
        habits = { learned.items(appName: { SettingsSchema.appName($0) }, chinese: $0.typedChinese) }
        forgetHabit = { learned.forget($0) }
        (selectionOff, forgetSelectionOff) = ({ learned.selectionOffApps }, { learned.forgetSelectionOff(in: $0) })
        forgetAll = { learned.forgetAll() }
    }
}

extension SettingsSchema {
    static let lettersAsTypedField = "lettersAsTyped"

    mutating func lettersAsTypedFields() -> [Field] {
        guard config.inputLanguages.contains(.chinese), let lettersAsTyped, lettersAsTyped.count() > 0 else { return [] }
        var field = Field(id: Self.lettersAsTypedField, kind: .button, label: LearnedStore.lettersAsTypedText(lettersAsTyped.count()))
        field.actions = [SettingsAction.remove]
        handlers[field.id] = { _ in
            lettersAsTyped.forget()
            return .success(SettingsActionOutcome())
        }
        return [field]
    }

    static let learnedHabitField = "learnedHabit."

    mutating func learnedHabitFields() -> [Field] {
        guard let lettersAsTyped else { return [] }
        var fields = lettersAsTyped.habits(config).map { item in
            forgettable(item.kind.settingsID, item.text) { lettersAsTyped.forgetHabit(item) }
        }
        for app in lettersAsTyped.selectionOff() {
            let text = LearnedStore.selectionOffText(app) { SettingsSchema.appName($0) }
            fields.append(forgettable("selection." + app.lowercased(), text) { lettersAsTyped.forgetSelectionOff(app) })
        }
        if lettersAsTyped.countsWeek() {
            fields.append(forgettable("week", WeekStatsText.learnedRow(language: UIText.language), forget: lettersAsTyped.forgetWeek))
        }
        guard fields.count > 1 else { return fields }
        fields.append(
            forgettable("all", tr("学到的所有内容", "Everything learned")) {
                lettersAsTyped.forgetAll()
                lettersAsTyped.forgetWeek()
            })
        return fields
    }

    private mutating func forgettable(_ id: String, _ text: String, forget: @escaping @Sendable () -> Void) -> Field {
        var field = Field(id: Self.learnedHabitField + id, kind: .button, label: text)
        field.actions = [SettingsAction.remove]
        handlers[field.id] = { _ in
            forget()
            return .success(SettingsActionOutcome())
        }
        return field
    }
}

extension LearnedItem.Kind {
    fileprivate var settingsID: String {
        switch self {
        case let .startingInput(app, _): "startsIn." + app.lowercased()
        case let .noTemperature(provider, model): "noTemperature." + provider.rawValue + "." + model
        case let .autocompleteStopped(app): "autocomplete." + app.lowercased()
        case let .typosOff(app): "typos." + app.lowercased()
        case .pickedRows: "picks"
        case .spacesMixedText: "spaces"
        }
    }
}
