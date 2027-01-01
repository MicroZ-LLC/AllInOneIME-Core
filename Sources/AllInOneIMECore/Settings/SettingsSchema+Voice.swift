import Foundation

public struct VoiceInputSettings: Sendable {
    public var model: LanguagePackSettings
    public var problem: @Sendable () -> String?

    public init(model: LanguagePackSettings, problem: @escaping @Sendable () -> String? = { nil }) {
        (self.model, self.problem) = (model, problem)
    }
}

extension SettingsSchema {
    static let voiceModelField = "voiceModel"

    private var voicePlatforms: [SettingsPlatform] { voiceInput == nil ? [.mac] : [.mac, .windows] }

    mutating func voice(_ fields: inout [Field]) {
        let store = store, windows = platform == .windows
        var on = toggle(
            "voiceInput", windows ? UIText.voiceInputLabelWindows : UIText.voiceInputLabel,
            windows ? UIText.voiceInputHelpWindows : UIText.voiceInputHelp, config.voiceInput, platforms: voicePlatforms)
        if windows, config.voiceInput { on.status = voiceInput?.problem() }
        add(on, to: &fields) { store.config.voiceInput = Self.bool($0) }
        guard config.voiceInput else { return }
        voiceModel(&fields)
        let minutes = Config.clampedVoiceLimit(config.voiceLimitMinutes)
        add(
            choice(
                "voiceLimitMinutes", UIText.voiceLimitLabel, UIText.voiceLimitHelp, value: .number(Double(minutes)),
                choices: config.voiceLimitChoices.map { (Choice(value: .number(Double($0)), label: UIText.voiceLimitChoice($0)), nil) },
                platforms: voicePlatforms), to: &fields
        ) { store.config.voiceLimitMinutes = Config.clampedVoiceLimit(Self.int($0)) }
    }

    private mutating func voiceModel(_ fields: inout [Field]) {
        guard platform == .windows, let model = voiceInput?.model else { return }
        let id = Self.voiceModelField
        let label = tr("语音模型", "Speech model")
        let help = tr("听得懂中文和英文，混着说也行。约 134 MB，只下载一次。", "Hears Chinese and English, also mixed. About 134 MB, downloaded once.")
        downloadField(id, label: label, help: help, removal: SettingsAction.delete, model).map { fields.append($0) }
        guard let remove = model.remove else { return }
        handlers[id] = { action in
            guard action.name == SettingsAction.delete else {
                return .failure(SettingsProblem(.notChangeable, field: id, message: SettingsService.notChangeable))
            }
            return remove().map { .failure(SettingsProblem(.failed, field: id, message: $0)) } ?? .success(SettingsActionOutcome())
        }
    }
}
