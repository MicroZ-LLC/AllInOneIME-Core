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
        var refreshSuggestions: (@Sendable (CompletionSourceKey) -> Void)?
        var recentApps: @Sendable () -> [String] = { [] }
        var hosted: HostedSettings?
        var languagePacks: [Language: LanguagePackSettings] = [:]
        var personalDictionaries: PersonalDictionarySettings?
        var keyboardLayouts: @Sendable () -> [KeyboardLayoutChoice] = { [] }
        var updates: UpdateSettings?
        var lettersAsTyped: LettersAsTypedSettings?
        var notesFolder: URL?
        var commandShelf: CommandShelfSettings?
        var autocomplete: AutocompleteSettings?
        var voiceInput: VoiceInputSettings?
        var mcpServers: MCPServerSettings?
        var files: SettingsFiles?
        var sources: SourceSettings?
        var assistant: SettingsAssistant?
        var report: SettingsReport?
        var start: StartSettings?
        var commandGlyph: CommandGlyph?
        var openInTerminal: (@Sendable ([String]) -> String?)?
        var agentInstalled: (@Sendable (AgentKind, _ custom: [String]) -> Bool)?
        var trial: Running?
        var sessionAvailability: @Sendable () -> [SessionAgent: ClaudeSession.Availability]? = { nil }
        var loadCredentials: Converter.CredentialLoader = {
            try await AWSCredentialResolver.shared.resolve(profile: $0, forceRefresh: true)
        }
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
    public var refreshSuggestions: (@Sendable (CompletionSourceKey) -> Void)? {
        get { hooks.withLock { $0.refreshSuggestions } }
        set { hooks.withLock { $0.refreshSuggestions = newValue } }
    }
    public var languagePacks: [Language: LanguagePackSettings] {
        get { hooks.withLock { $0.languagePacks } }
        set { hooks.withLock { $0.languagePacks = newValue } }
    }
    public var chinesePack: LanguagePackSettings? {
        get { languagePacks[.chinese] }
        set { languagePacks[.chinese] = newValue }
    }
    public var personalDictionaries: PersonalDictionarySettings? {
        get { hooks.withLock { $0.personalDictionaries } }
        set { hooks.withLock { $0.personalDictionaries = newValue } }
    }
    public var keyboardLayouts: @Sendable () -> [KeyboardLayoutChoice] {
        get { hooks.withLock { $0.keyboardLayouts } }
        set { hooks.withLock { $0.keyboardLayouts = newValue } }
    }
    public var updates: UpdateSettings? {
        get { hooks.withLock { $0.updates } }
        set { hooks.withLock { $0.updates = newValue } }
    }
    public var lettersAsTyped: LettersAsTypedSettings? {
        get { hooks.withLock { $0.lettersAsTyped } }
        set { hooks.withLock { $0.lettersAsTyped = newValue } }
    }
    public var hosted: HostedSettings? {
        get { hooks.withLock { $0.hosted } }
        set { hooks.withLock { $0.hosted = newValue } }
    }
    public var notesFolder: URL? {
        get { hooks.withLock { $0.notesFolder } }
        set { hooks.withLock { $0.notesFolder = newValue } }
    }

    public var commandShelf: CommandShelfSettings? {
        get { hooks.withLock { $0.commandShelf } }
        set { hooks.withLock { $0.commandShelf = newValue } }
    }

    public var openInTerminal: (@Sendable ([String]) -> String?)? {
        get { hooks.withLock { $0.openInTerminal } }
        set { hooks.withLock { $0.openInTerminal = newValue } }
    }
    public var voiceInput: VoiceInputSettings? {
        get { hooks.withLock { $0.voiceInput } }
        set { hooks.withLock { $0.voiceInput = newValue } }
    }

    public var agentInstalled: (@Sendable (AgentKind, _ custom: [String]) -> Bool)? {
        get { hooks.withLock { $0.agentInstalled } }
        set { hooks.withLock { $0.agentInstalled = newValue } }
    }

    public func statusesChanged() { changing { revisionValue += 1 } }

    func downloadAction(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem>? {
        let failure: String?
        switch action.field {
        case let field where SettingsSchema.packFields.contains { $0.1 == field }:
            let language = SettingsSchema.packFields.first { $0.1 == action.field }?.0
            failure = await language.flatMap { languagePacks[$0] }?.install() ?? nil
        case SettingsSchema.startChineseField: failure = await languagePacks[.chinese]?.install() ?? nil
        case SettingsSchema.voiceModelField: failure = await voiceInput?.model.install() ?? nil
        case SettingsSchema.updateField: failure = await updates?.perform(action.name) ?? nil
        default: return nil
        }
        return Task.isCancelled ? .failure(Self.cancelled(action.field)) : Self.done(action, failure: failure)
    }

    func stopsRun(_ action: SettingsAction) -> Bool {
        changing {
            let stopped = stopTrial(action.field) || stop(field: action.field, where: { action.item == nil || $0 == action.item })
            if stopped { revisionValue += 1 }
            return stopped
        }
    }

    func commandTryOut(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem>? {
        guard action.field == CommandShelfSettings.field, action.name == SettingsAction.test, let commandShelf else { return nil }
        let (config, entries) = locked { (store.config, libraryEntries) }
        let (running, contents) = (Running(), CommandShelfSettings.Contents(config: config, entries: entries, library: library))
        replaceTrial(with: running)?.stop(Self.cancelled(action.field))
        running.task = Task { running.answer(await commandShelf.perform(action, contents)) }
        let result = await withTaskCancellationHandler {
            await running.outcome
        } onCancel: {
            running.stop(Self.cancelled(action.field))
        }
        hooks.withLock { if $0.trial === running { $0.trial = nil } }
        return result
    }

    func stopTrial(_ field: String) -> Bool {
        guard field == CommandShelfSettings.field, let trial = replaceTrial(with: nil) else { return false }
        trial.stop(Self.cancelled(field))
        return true
    }

    private func replaceTrial(with running: Running?) -> Running? {
        hooks.withLock { hooks in
            defer { hooks.trial = running }
            return hooks.trial
        }
    }

    static func done(_ action: SettingsAction, failure: String?) -> Result<SettingsActionOutcome, SettingsProblem> {
        failure.map { .failure(SettingsProblem(.failed, field: action.field, message: $0)) } ?? .success(SettingsActionOutcome())
    }
}
