import Foundation

extension SettingsSchema {
    mutating func voice(_ fields: inout [Field]) {
        let store = store
        add(
            toggle("voiceInput", UIText.voiceInputLabel, UIText.voiceInputHelp, config.voiceInput, platforms: [.mac]),
            to: &fields
        ) { store.config.voiceInput = Self.bool($0) }
        guard config.voiceInput else { return }
        let minutes = Config.clampedVoiceLimit(config.voiceLimitMinutes)
        add(
            choice(
                "voiceLimitMinutes", UIText.voiceLimitLabel, UIText.voiceLimitHelp, value: .number(Double(minutes)),
                choices: config.voiceLimitChoices.map { (Choice(value: .number(Double($0)), label: UIText.voiceLimitChoice($0)), nil) },
                platforms: [.mac]), to: &fields
        ) { store.config.voiceLimitMinutes = Config.clampedVoiceLimit(Self.int($0)) }
    }
}
