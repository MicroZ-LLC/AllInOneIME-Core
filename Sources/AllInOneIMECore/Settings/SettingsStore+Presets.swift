import Foundation

extension SettingsStore {
    public func savePreset(_ preset: PresetCommand, name: String, summary: String, prompt: String) {
        refresh()
        let language = UIText.language
        var entry = config.presetCommands[preset.rawValue] ?? PresetOverride()
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        entry.name = name.isEmpty || name == preset.defaultName ? nil : name
        let summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        entry.summary = summary.isEmpty || summary == preset.defaultSummary(language: language, config: config) ? nil : summary
        let prompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let migrated = preset == .improve ? config.migratedImprovePrompt(language: language) : nil
        entry.prompt = prompt.isEmpty || prompt == preset.defaultPrompt(language: language) && migrated == nil ? nil : prompt
        setPreset(preset, entry)
    }

    public func restorePreset(_ preset: PresetCommand) {
        refresh()
        config.rewriteStyles = RewriteStyle.defaultNames
        setPreset(preset, nil)
    }

    public func setPresetDeleted(_ preset: PresetCommand, _ deleted: Bool) {
        refresh()
        var entry = config.presetCommands[preset.rawValue] ?? PresetOverride()
        entry.deleted = deleted ? true : nil
        setPreset(preset, entry)
    }

    private func setPreset(_ preset: PresetCommand, _ entry: PresetOverride?) {
        if let entry, !entry.isEmpty {
            config.presetCommands[preset.rawValue] = entry
        } else {
            config.presetCommands[preset.rawValue] = nil
        }
        save()
    }
}
