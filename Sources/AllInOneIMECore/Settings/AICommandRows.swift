import Foundation

public struct AICommandRow: Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var prompt: String
    public var preset: ResolvedPreset?
    public var command: CustomCommand?

    public static let presetPrefix = "preset:"

    public init(
        id: String, name: String, summary: String, prompt: String, preset: ResolvedPreset? = nil,
        command: CustomCommand? = nil
    ) {
        (self.id, self.name, self.summary, self.prompt, self.preset, self.command) = (id, name, summary, prompt, preset, command)
    }

    public var deleteAsksFirst: Bool { command != nil }
}

extension Config {
    public func aiCommandRows(language: String = UIText.language, plugins: [String] = []) -> [AICommandRow] {
        PresetCommand.allCases.map { preset in
            let resolved = self.preset(preset, language: language, plugins: plugins)
            return AICommandRow(
                id: AICommandRow.presetPrefix + preset.rawValue, name: resolved.name, summary: resolved.summary,
                prompt: resolved.prompt, preset: resolved, command: nil)
        }
            + customCommands.filter { $0.type == .prompt }.map { command in
                AICommandRow(
                    id: command.name, name: command.name, summary: command.summary ?? "", prompt: command.prompt ?? "",
                    preset: nil, command: command)
            }
    }

    public func presetNameProblem(_ preset: PresetCommand, _ name: String, plugins: [String] = []) -> CustomCommand.Problem? {
        let name = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !name.isEmpty, name != preset.defaultName else { return nil }
        guard name.count <= 24, name.allSatisfy({ $0.isASCII && $0.isLetter }) else { return .nameNotLetters }
        var renamed = presetCommands
        renamed[preset.rawValue, default: PresetOverride()].name = name
        return preset.name(in: renamed, custom: customCommands.map(\.name), plugins: plugins, absent: absentAddons) == name
            ? nil : .nameTaken
    }

    public func aiCommandProblem(_ command: CustomCommand, editing original: String?, plugins: [String] = []) -> CustomCommand.Problem? {
        if let problem = command.problem(
            among: CustomCommand.others(than: original, in: customCommands), plugins: plugins,
            unread: unreadCustomCommandNames, trigger: triggerWhileOn, absent: absentAddons)
        {
            return problem
        }
        let presets = PresetCommand.allCases.map { presetName($0, plugins: plugins) }
        return presets.contains(command.name.lowercased()) ? .nameTaken : nil
    }
}

extension SettingsStore {
    @discardableResult
    public func saveAICommand(
        _ row: AICommandRow?, name: String, summary: String, prompt: String,
        plugins: [String] = []
    ) -> CustomCommand.Problem? {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        refresh()
        if let preset = row?.preset?.preset {
            if let problem = config.presetNameProblem(preset, name, plugins: plugins) { return problem }
            savePreset(preset, name: name, summary: summary, prompt: prompt)
            return nil
        }
        var command = row?.command?.kept(as: .prompt) ?? CustomCommand(name: "", type: .prompt)
        command.name = name.trimmingCharacters(in: .whitespaces).lowercased()
        command.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : summary
        command.prompt = prompt
        let original = row?.command?.name
        if let problem = config.aiCommandProblem(command, editing: original, plugins: plugins) { return problem }
        return saveCommand(command, editing: original, shown: row?.command) ? nil : .nameTaken
    }
}
