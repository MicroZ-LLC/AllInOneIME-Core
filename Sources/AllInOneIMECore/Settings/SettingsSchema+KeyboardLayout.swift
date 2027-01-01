import Foundation

public struct KeyboardLayoutChoice: Equatable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) { (self.id, self.name) = (id, name) }

    public static let windowsFrench = "0000040c"
}

extension SettingsSchema {
    static let frenchLayoutField = "keyboardLayout.fr"

    mutating func frenchKeyboardLayout(_ fields: inout [Field]) {
        let (french, store) = (Language.french.rawValue, store)
        guard config.inputLanguages.contains(.french) else { return }
        let layouts = keyboardLayouts()
        guard !layouts.isEmpty else { return }
        let picked = config.keyboardLayouts[french].flatMap { id in layouts.first { $0.id == id }?.id }
        add(
            choice(
                Self.frenchLayoutField, tr("法语的键盘布局", "French keyboard layout"),
                tr("切到法语时按这个布局打字；死键（^、¨、´）也按它组合", "French types with this layout, its dead keys (^, ¨, ´) too"),
                value: .string(picked ?? KeyboardLayoutChoice.windowsFrench),
                choices: layouts.map { (Choice($0.id, $0.name), nil) }),
            to: &fields
        ) { value in
            store.config.keyboardLayouts[french] = value.string
        }
    }

    mutating func switchKey(_ fields: inout [Field]) {
        let store = store
        add(
            choice(
                "switchKey", UIText.switchKeyLabel, UIText.switchKeyHelp(config.switchKey), value: .string(config.switchKey.rawValue),
                choices: SwitchKey.allCases.map { (Choice($0.rawValue, UIText.name($0)), nil) }, platforms: [.mac]),
            to: &fields
        ) { value in
            store.config.switchKey = value.string.flatMap(SwitchKey.init(rawValue:)) ?? store.config.switchKey
        }
    }
}
