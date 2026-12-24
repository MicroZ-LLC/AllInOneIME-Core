import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension SettingsService {
    struct Hooks {
        var changed: @Sendable (UInt64) -> Void = { _ in }
        var keySource: @Sendable (Provider) -> APIKeys.Source = { APIKeys.source($0) }
        var pluginsChanged: @Sendable () -> Void = {}
        var suggestionStatuses: @Sendable () -> [CompletionSourceStatus] = { [] }
        var recentApps: @Sendable () -> [String] = { [] }
        var hosted: HostedSettings?
        var chinesePack: LanguagePackSettings?
        var updates: UpdateSettings?
        var notesFolder: URL?
        var sessionAvailability: @Sendable () -> [SessionAgent: ClaudeSession.Availability]? = { nil }
        var loadCredentials: Converter.CredentialLoader = { try await AWSCredentialResolver.shared.resolve(profile: $0, forceRefresh: true) }
        var notionSession: URLSession = NotionAPI.session
        var extensionSourcesFolder = ExtensionSources.directory
        var commandTestAI: CommandTrial.Asker?
        var actionStarts: @Sendable () async -> Void = {}
        var interfaceLanguage: @Sendable (Config) -> String = { config in
            InterfaceLanguage.code(forSetting: config.uiLanguage, shipped: UIText.shipped) ?? UIText.systemLanguage
        }
        var notified: UInt64 = 1
    }

    public var sessionAvailability: @Sendable () -> [SessionAgent: ClaudeSession.Availability]? {
        get { hooks.withLock { $0.sessionAvailability } }
        set { hooks.withLock { $0.sessionAvailability = newValue } }
    }
    public var chinesePack: LanguagePackSettings? {
        get { hooks.withLock { $0.chinesePack } }
        set { hooks.withLock { $0.chinesePack = newValue } }
    }
    public var updates: UpdateSettings? {
        get { hooks.withLock { $0.updates } }
        set { hooks.withLock { $0.updates = newValue } }
    }
    public var hosted: HostedSettings? {
        get { hooks.withLock { $0.hosted } }
        set { hooks.withLock { $0.hosted = newValue } }
    }
    public var notesFolder: URL? {
        get { hooks.withLock { $0.notesFolder } }
        set { hooks.withLock { $0.notesFolder = newValue } }
    }

    public func statusesChanged() { changing { revisionValue += 1 } }

    func downloadAction(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem>? {
        let failure: String?
        switch action.field {
        case SettingsSchema.chinesePackField: failure = await chinesePack?.install() ?? nil
        case SettingsSchema.updateField: failure = await updates?.perform(action.name) ?? nil
        default: return nil
        }
        return Task.isCancelled ? .failure(Self.cancelled(action.field)) : Self.done(action, failure: failure)
    }

    static func done(_ action: SettingsAction, failure: String?) -> Result<SettingsActionOutcome, SettingsProblem> {
        failure.map { .failure(SettingsProblem(.failed, field: action.field, message: $0)) } ?? .success(SettingsActionOutcome())
    }
}
