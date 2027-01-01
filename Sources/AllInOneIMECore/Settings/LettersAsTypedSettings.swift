import Foundation

public struct LettersAsTypedSettings: Sendable {
    var count: @Sendable () -> Int
    var forget: @Sendable () -> Void
    var habits: @Sendable (Config) -> [LearnedItem] = { _ in [] }
    var forgetHabit: @Sendable (LearnedItem) -> Void = { _ in }

    public init(count: @escaping @Sendable () -> Int, forget: @escaping @Sendable () -> Void) {
        (self.count, self.forget) = (count, forget)
    }

    public init(_ learned: LearnedStore) {
        self.init(count: { learned.lettersAsTypedCount }, forget: { learned.forgetLettersAsTyped() })
        habits = { learned.habits(chinese: $0.typedChinese) }
        forgetHabit = { learned.forget($0) }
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
        return lettersAsTyped.habits(config).map { item in
            var field = Field(id: Self.learnedHabitField + item.kind.settingsID, kind: .button, label: item.text)
            field.actions = [SettingsAction.remove]
            handlers[field.id] = { _ in
                lettersAsTyped.forgetHabit(item)
                return .success(SettingsActionOutcome())
            }
            return field
        }
    }
}

extension LearnedStore {
    func habits(chinese: ChineseCharacters) -> [LearnedItem] {
        items(appName: { SettingsSchema.appName($0) }, chinese: chinese).filter { item in
            switch item.kind {
            case .startingInput, .spacesMixedText, .noTemperature: true
            default: false
            }
        }
    }
}

extension LearnedItem.Kind {
    fileprivate var settingsID: String {
        switch self {
        case let .startingInput(app, _): "startsIn." + app.lowercased()
        case let .noTemperature(provider, model): "noTemperature." + provider.rawValue + "." + model
        default: "spaces"
        }
    }
}
