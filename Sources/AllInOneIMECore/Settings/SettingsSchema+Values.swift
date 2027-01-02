import Foundation

extension SettingsSchema {
    static func bool(_ value: JSON) -> Bool { value.bool ?? false }
    static func int(_ value: JSON) -> Int { Int(clamping: value.number ?? 0, rounding: .towardZero) }
    static func strings(_ value: JSON) -> [String] { value.strings ?? [] }
}

extension SettingsService {
    static func keyProvider(_ field: String) -> Provider? {
        guard field.hasSuffix(".key"), let provider = Provider(rawValue: String(field.dropLast(4))),
            [.anthropic, .gemini, .openai].contains(provider)
        else { return nil }
        return provider
    }

    static func shown(_ number: Double) -> String {
        number.rounded() == number ? String(Int(number)) : String(format: "%g", number)
    }
}

extension ActionKey {
    static func named(_ name: String) -> ActionKey? {
        [ActionKey.enter, .optionTap, .optionSpace, .space].first { $0.rawName == name }
    }
}
