import Foundation

extension Command {
    public var isAICommand: Bool { preset != nil || kind == .generate && custom?.type == .prompt }

    static func withPresets(
        _ presets: [String: PresetOverride], custom: [CustomCommand], plugins: [String],
        absent: Set<String> = []
    ) -> [Command] {
        let offeredBuiltins = offeredBuiltins.filter { !absent.contains($0.name) }
        guard !presets.isEmpty else { return offeredBuiltins }
        return offeredBuiltins.compactMap { command in
            guard let preset = command.preset else { return command }
            let entry = presets[preset.rawValue] ?? PresetOverride()
            guard entry.deleted != true else { return nil }
            let summary = entry.summary.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            return Command(
                name: preset.name(in: presets, custom: custom.map(\.name), plugins: plugins, absent: absent), kind: command.kind,
                preset: preset, presetSummary: summary)
        }
    }

    public static func preset(_ preset: PresetCommand, in commands: [Command]) -> Command? {
        commands.first { $0.preset == preset }
    }
}

extension PresetCommand {
    public func name(in overrides: [String: PresetOverride], custom: [String], plugins: [String], absent: Set<String> = []) -> String {
        guard let raw = overrides[rawValue]?.name else { return defaultName }
        let name = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let others = Self.allCases.filter { $0 != self }.compactMap { overrides[$0.rawValue]?.name?.lowercased() }
        let taken = Command.builtinNames.subtracting(absent).union(plugins.map { $0.lowercased() }).union(custom.map { $0.lowercased() })
            .union(others)
        guard !name.isEmpty, name.count <= 24, name.allSatisfy({ $0.isASCII && $0.isLetter }), !taken.contains(name) else {
            return defaultName
        }
        return name
    }
}
