import Foundation

public struct LettersAsTypedSettings: Sendable {
    var count: @Sendable () -> Int
    var forget: @Sendable () -> Void

    public init(count: @escaping @Sendable () -> Int, forget: @escaping @Sendable () -> Void) {
        (self.count, self.forget) = (count, forget)
    }

    public init(_ learned: LearnedStore) {
        self.init(count: { learned.lettersAsTypedCount }, forget: { learned.forgetLettersAsTyped() })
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
}
