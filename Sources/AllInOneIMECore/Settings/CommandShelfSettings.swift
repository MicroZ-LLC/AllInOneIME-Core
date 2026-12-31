import Foundation

public struct CommandShelfSettings: Sendable {
    public struct Contents: Sendable {
        public var config: Config
        public var plugins: [InstalledPlugin]
        public var skipped: [PluginStore.Skipped]
        public var entries: [PluginIndex.Entry]?
        public var status: [String: PluginLibrary.Status]

        public init(
            config: Config, plugins: [InstalledPlugin], skipped: [PluginStore.Skipped] = [], entries: [PluginIndex.Entry]? = nil,
            status: [String: PluginLibrary.Status] = [:]
        ) {
            (self.config, self.plugins, self.skipped, self.entries, self.status) = (config, plugins, skipped, entries, status)
        }

        init(config: Config, entries: [PluginIndex.Entry]?, library: PluginLibrary) {
            let (plugins, skipped) = PluginStore.load(from: library.directory)
            let status = Dictionary((entries ?? []).map { ($0.name, library.status(of: $0)) }, uniquingKeysWith: { first, _ in first })
            self.init(config: config, plugins: plugins, skipped: skipped, entries: entries, status: status)
        }
    }

    public static let field = "commands.shelf"

    var draw: @Sendable (Contents) -> SettingsDocument.Field
    var tryOut: @Sendable (_ item: String, _ typed: String, Contents) async -> Result<String, PluginStage.Failure>

    public init(
        draw: @escaping @Sendable (Contents) -> SettingsDocument.Field,
        tryOut: @escaping @Sendable (_ item: String, _ typed: String, Contents) async -> Result<String, PluginStage.Failure>
    ) {
        (self.draw, self.tryOut) = (draw, tryOut)
    }

    func perform(_ action: SettingsAction, _ contents: Contents) async -> Result<SettingsActionOutcome, SettingsProblem> {
        guard action.name == SettingsAction.test, let item = action.item, let typed = action.value?.string else {
            return .failure(SettingsProblem(.badValue, field: action.field, message: SettingsService.badValue))
        }
        switch await tryOut(item, typed, contents) {
        case let .success(text): return .success(SettingsActionOutcome(message: text))
        case let .failure(failure): return .failure(SettingsProblem(.failed, field: action.field, message: failure.message))
        }
    }
}

extension SettingsSchema {
    func commandShelfFields() -> [Field] {
        guard let commandShelf else { return [] }
        return [commandShelf.draw(CommandShelfSettings.Contents(config: config, entries: libraryEntries, library: library))]
            .filter { on($0.platforms) }
    }
}
