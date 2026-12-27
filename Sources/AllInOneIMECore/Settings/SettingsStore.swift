import Foundation

public final class SettingsStore {
    public struct Change: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let config = Change(rawValue: 1)
        public static let status = Change(rawValue: 2)
        public static let keys = Change(rawValue: 4)
    }

    public enum TestStatus: Equatable, Sendable {
        case idle
        case running
        case passed(String)
        case failed(String)
    }

    public var config: Config {
        didSet {
            if oldValue.typedPinyin.isShuangpin { lastShuangpin = oldValue.typedPinyin }
            if config != oldValue { notify(.config) }
        }
    }

    private(set) var lastShuangpin: PinyinScheme?

    public private(set) var loadError: String? {
        didSet { if loadError != oldValue { notify(.status) } }
    }

    public private(set) var saveError: String? {
        didSet { if saveError != oldValue { notify(.status) } }
    }

    public private(set) var failedSaves = 0

    public let configURL: URL
    public let persists: Bool

    public var questionsForgotten: () -> Void = {}

    public var questionBackendChanged: () -> Void = {}

    private(set) var written: Config?
    private(set) var readFrom: SystemFileOps.LinkTarget?
    let fresh: (() -> Config)?
    public private(set) var fileDate: Date?
    private var observers: [Int: (Change) -> Void] = [:]
    private var lastObserver = 0

    public init(configURL: URL = Config.defaultURL, persists: Bool = true, fresh: (() -> Config)? = nil) {
        self.configURL = configURL
        self.persists = persists
        self.fresh = fresh
        fileDate = Self.modificationDate(configURL)
        do {
            (config, readFrom) = try Self.read(configURL, fresh: fresh)
            written = config
        } catch {
            config = .default
            loadError = UIText.describe(error)
        }
    }

    public var canSave: Bool { loadError == nil }

    public func observe(_ handler: @escaping (Change) -> Void) -> Observation {
        lastObserver += 1
        observers[lastObserver] = handler
        return Observation(store: self, id: lastObserver)
    }

    public final class Observation {
        private weak var store: SettingsStore?
        private let id: Int

        init(store: SettingsStore, id: Int) {
            self.store = store
            self.id = id
        }

        public func cancel() { store?.observers[id] = nil }

        deinit { cancel() }
    }

    private func notify(_ change: Change) {
        for handler in observers.sorted(by: { $0.key < $1.key }).map(\.value) { handler(change) }
    }

    public func save() { save(wholly: []) }

    func save(wholly: Set<[String]>, renamed: [String: [String: String]] = [:]) {
        guard canSave, persists else { return }
        guard config != written else {
            saveError = nil
            return
        }
        do {
            if let written {
                try AIConfig.writing(
                    config, from: written, keys: AIConfig.changedKeys(written, config), at: configURL, wholly: wholly,
                    renamed: renamed, readFrom: readFrom)
            } else {
                try config.write(to: configURL)
            }
            let now = (try? Self.read(configURL, fresh: fresh)) ?? (config: config, file: readFrom)
            (written, readFrom) = (now.config, now.file)
            if now.config != config { config = now.config }
            fileDate = Self.modificationDate(configURL)
            saveError = nil
        } catch {
            failedSaves += 1
            saveError = tr("保存失败：", "Couldn't save: ") + error.localizedDescription
            rollBack()
        }
    }

    public func showSaveError(_ message: String) {
        saveError = message
    }

    public func reloadIfChanged() {
        guard persists, case let date = Self.modificationDate(configURL), date != fileDate else { return }
        took(Result { try Self.read(configURL, fresh: fresh) }, dated: date)
    }

    func took(_ read: Result<Config.Read, Error>, dated date: Date?) {
        fileDate = date
        switch read {
        case let .success(now): (config, written, readFrom, loadError) = (now.config, now.config, now.file, nil)
        case let .failure(error): loadError = UIText.describe(error)
        }
    }

    public func refresh() {
        save()
        reloadIfChanged()
    }

    static func modificationDate(_ url: URL) -> Date? {
        SystemFileOps().modificationDate(atPath: url.path)
    }

    @discardableResult
    private func editing<Value: Equatable>(
        _ path: WritableKeyPath<Config, Value>, locked: Bool,
        _ edit: (inout Value) -> Void
    ) -> Value {
        if locked { AIConfig.fileLock.lock() }
        defer { if locked { AIConfig.fileLock.unlock() } }
        refresh()
        var value = config[keyPath: path]
        edit(&value)
        guard value != config[keyPath: path] else { return value }
        config[keyPath: path] = value
        save()
        return config[keyPath: path]
    }

    @discardableResult
    public func saveWords(field text: String, shown: [String]) -> [String] {
        editing(\.redaction.customWords, locked: false) { $0 = RedactionSettings.edited($0, field: text, shown: shown) }
    }

    @discardableResult
    public func addEnglishWords(_ text: String) -> EnglishWords.Added {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        refresh()
        var changed = config
        let result = EnglishWords.add(text, to: &changed)
        guard !result.words.isEmpty else { return result }
        config = changed
        save()
        return result
    }

    public func removeEnglishWord(_ word: String) {
        editing(\.self, locked: true) { EnglishWords.remove(word, from: &$0) }
    }

    public func restoreCandidate(_ text: String) {
        editing(\.removedCandidates, locked: true) { $0 = RemovedCandidates.restoring(text, from: $0) }
    }

    public func otherCommands(than original: String?) -> [CustomCommand] {
        CustomCommand.others(than: original, in: config.customCommands)
    }

    @discardableResult
    public func saveCommand(_ command: CustomCommand, editing original: String?, shown: CustomCommand? = nil) -> Bool {
        refresh()
        guard let list = CustomCommand.saving(command, as: original, in: config.customCommands, shown: shown) else { return false }
        config.customCommands = list
        config.forgetUnconfirmed(named: [command.name] + (original.map { [$0] } ?? []))
        save(wholly: [], renamed: ["customCommands": original.map { [command.name: $0] } ?? [:]])
        return true
    }

    public func deleteCommand(named name: String, shown: CustomCommand? = nil) {
        refresh()
        let list = CustomCommand.removing(name, from: config.customCommands, shown: shown)
        guard list != config.customCommands else { return }
        config.customCommands = list
        if !list.contains(where: { $0.name.lowercased() == name.lowercased() }) { config.forgetUnconfirmed(named: [name]) }
        save()
    }

    public func allowCommand(_ command: CustomCommand) {
        refresh()
        guard config.confirm(command) else { return }
        save()
    }

    public func deleteRefusedCommand(_ refused: CustomCommand.Refused) {
        refresh()
        guard let index = config.refusedCustomCommands.firstIndex(of: refused) else { return }
        config.refusedCustomCommands.remove(at: index)
        save()
    }

    public func setUILanguage(_ language: String?) {
        UIText.choice = language
        config.uiLanguage = language
        save()
        if config.uiLanguage != language { UIText.choice = config.uiLanguage }
    }

    public func setMenuBarIcon(_ on: Bool) {
        config.menuBarIcon = on
        save()
    }

    public func setRememberQuestions(_ on: Bool) {
        config.rememberQuestions = on
        guard !on else { return QuestionsSwitchOff.switchedOn(configURL) }
        questionsForgotten()
    }

    public func setAI(_ choice: AIChoice) {
        let before = config.questionSessionAgent
        config.ai = choice
        if config.questionSessionAgent != before { questionBackendChanged() }
    }

    public func isStyleOn(_ style: RewriteStyle) -> Bool {
        RewriteStyle.resolve(config.rewriteStyles).contains(style)
    }

    public func setStyle(_ style: RewriteStyle, on: Bool) {
        guard on != isStyleOn(style) else { return }
        config.rewriteStyles = SessionText.toggled(style.name, in: config.rewriteStyles)
        save()
    }

    public func addInputLanguage(_ language: Language) {
        config.inputLanguages.append(language)
        config.normalizeLanguages()
    }

    public func removeInputLanguage(_ language: Language) {
        let languages = config.inputLanguages
        config.setOrder(languages == [language] ? [Language.english] : SessionText.toggled(language, in: languages))
    }

    public func removePackLanguage(_ language: Language) {
        let languages = config.inputLanguages
        if languages.contains(language) {
            config.setOrder(languages == [language] ? [Language.english] : languages.filter { $0 != language })
        }
    }

    public func moveInputLanguage(_ language: Language, by step: Int) {
        var languages = config.inputLanguages
        guard let index = languages.firstIndex(of: language), languages.indices.contains(index + step) else { return }
        languages.swapAt(index, index + step)
        config.setOrder(languages)
    }

    public func makeDefaultInput(_ language: Language) {
        config.setOrder([language] + config.inputLanguages.filter { $0 != language })
    }

    public func addOutputLanguage(_ language: OutputLanguage) {
        config.outputLanguages.append(language)
    }

    public func removeOutputLanguage(_ language: OutputLanguage) {
        guard config.outputLanguages.count > 1 else { return }
        config.setOrder(config.outputLanguages.filter { $0 != language })
    }

    private static func settingsPath(_ provider: Provider) -> WritableKeyPath<Config, ProviderSettings>? {
        switch provider {
        case .anthropic: return \.anthropic
        case .gemini: return \.gemini
        case .openai: return \.openai
        case .bedrock, .hosted, .apple: return nil
        }
    }

    public func providerSettings(_ provider: Provider) -> ProviderSettings {
        Self.settingsPath(provider).map { config[keyPath: $0] } ?? ProviderSettings()
    }

    public func setProviderSettings(_ settings: ProviderSettings, for provider: Provider) {
        guard let path = Self.settingsPath(provider) else { return }
        config[keyPath: path] = settings
        save()
    }

    public func setProviderField(
        _ provider: Provider, _ key: WritableKeyPath<ProviderSettings, String?>, to value: String,
        empty: String? = nil
    ) {
        var settings = providerSettings(provider)
        let trimmed = Self.typed(value)
        let new = trimmed.isEmpty ? empty : trimmed
        guard settings[keyPath: key] != new else { return }
        settings[keyPath: key] = new
        setProviderSettings(settings, for: provider)
    }

    public func setBedrockModelId(_ value: String) {
        config.modelId = Self.typed(value)
    }

    public func setBedrockRegion(_ value: String) {
        let region = Self.typed(value)
        config.region = region.isEmpty ? nil : region
    }

    static func typed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func saveKey(_ key: String, for provider: Provider) -> String? {
        guard persists, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return changingSecret(failing: Self.couldntSaveKey) {
            try APIKeys.save(key, for: provider, host: HTTPProviders.host(of: config.settings(for: provider)))
        }
    }

    static var couldntSaveKey: String {
        Platform.current.terms.device == .mac
            ? tr("无法保存到钥匙串：", "Couldn't save to the keychain: ")
            : tr("无法保存到凭据管理器：", "Couldn't save to the Credential Manager: ")
    }
    static var couldntRemoveKey: String {
        Platform.current.terms.device == .mac
            ? tr("无法从钥匙串里移除：", "Couldn't remove it from the keychain: ")
            : tr("无法从凭据管理器里移除：", "Couldn't remove it from the Credential Manager: ")
    }

    public func removeKey(_ provider: Provider) -> String? {
        guard persists else { return nil }
        return changingSecret(failing: Self.couldntRemoveKey) {
            try APIKeys.remove(provider)
            Self.log.notice("Settings: the \(provider.rawValue) key removed (Remove Key…, confirmed)")
        }
    }

    public func saveNotionToken(_ token: String) -> String? {
        guard persists, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return changingSecret(failing: Self.couldntSaveKey) { try NotionAPI.saveToken(token) }
    }

    public func removeNotionToken() -> String? {
        guard persists else { return nil }
        return changingSecret(failing: Self.couldntRemoveKey) { try NotionAPI.removeToken() }
    }

    private func changingSecret(failing: @autoclosure () -> String, _ change: () throws -> Void) -> String? {
        defer { notify(.keys) }
        do {
            try change()
            return nil
        } catch {
            return failing() + UIText.describe(error)
        }
    }

    @discardableResult
    public func setNotesDestination(_ destination: NoteSettings.Destination, chooseFolder: () -> String?) -> Bool {
        guard destination != config.notes.destination else { return false }
        if destination == .folder, config.notes.folderURL == nil {
            guard let path = chooseFolder() else { return false }
            config.notes.folder = path
        }
        config.notes.destination = destination
        save()
        return true
    }

    public func setNotesFolder(_ path: String) {
        config.notes.folder = path
        config.notes.destination = .folder
        save()
    }

    public func isEnabled(_ id: String) -> Bool { !config.disabledExtensions.contains(id) }

    public func setEnabled(_ id: String, _ on: Bool) {
        config.disabledExtensions.removeAll { $0 == id }
        if !on { config.disabledExtensions.append(id) }
        save()
    }

    public func preference(_ bundle: ExtensionBundle, _ preference: ExtensionBundle.Preference) -> String {
        config.extensionPreferences[bundle.name]?[preference.name] ?? preference.defaultValue ?? ""
    }

    public func setPreference(_ bundle: ExtensionBundle, _ preference: ExtensionBundle.Preference, _ value: String) -> String? {
        guard persists else { return nil }
        guard preference.kind == .password else {
            config.extensionPreferences[bundle.name, default: [:]][preference.name] = value
            save()
            return nil
        }
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        defer { notify(.keys) }
        do {
            try APIKeys.save(
                value, account: ExtensionBundle.Preference.keychainAccount(bundle: bundle.name, name: preference.name),
                label: "AllInOneIME: \(bundle.title) – \(preference.title)")
            return nil
        } catch {
            return (Platform.current.terms.device == .mac ? tr("没有存进钥匙串：", "Couldn't save it in the keychain: ") : Self.couldntSaveKey)
                + error.localizedDescription
        }
    }

    public func removePassword(_ bundle: ExtensionBundle, _ preference: ExtensionBundle.Preference) -> String? {
        guard persists, preference.kind == .password else { return nil }
        defer { notify(.keys) }
        do {
            try APIKeys.remove(account: ExtensionBundle.Preference.keychainAccount(bundle: bundle.name, name: preference.name))
            return nil
        } catch {
            return
                (Platform.current.terms.device == .mac
                ? tr("没能从钥匙串里移除：", "Couldn't remove it from the keychain: ", key: "extensionKey.removeFailed") : Self.couldntRemoveKey)
                + error.localizedDescription
        }
    }

    public func addExtensionFolder(_ path: String) {
        if !config.extensionFolders.contains(path) { config.extensionFolders.append(path) }
        config.hiddenExtensionFolders.removeAll { $0 == path }
        save()
    }

    public func removeExtensionFolder(_ folder: ExtensionStore.Folder) {
        if folder.found {
            if folder.hidden {
                config.hiddenExtensionFolders.removeAll { $0 == folder.path }
            } else {
                config.hiddenExtensionFolders.append(folder.path)
            }
        } else {
            config.extensionFolders.removeAll { $0 == folder.path }
        }
        save()
    }

    public func uninstall(_ plugin: InstalledPlugin) -> String? {
        guard persists else { return nil }
        do {
            try PluginStore.uninstall(plugin)
            if config.forgetPlugin(plugin.name) { save() }
            return nil
        } catch {
            return tr("无法删除插件：", "Couldn't remove the plugin: ") + error.localizedDescription
        }
    }

    public static func libraryEntries(_ library: PluginLibrary) async -> Result<[PluginIndex.Entry], LibraryError> {
        do {
            return .success(library.available(try await library.fetchIndex()))
        } catch {
            return .failure(LibraryError(message: tr("无法打开插件库：", "Couldn't open the plugin library: ") + UIText.describe(error)))
        }
    }

    public static func install(_ entry: PluginIndex.Entry, from library: PluginLibrary) async -> String? {
        do {
            try await library.install(entry)
            return nil
        } catch {
            return UIText.triggered(tr("无法安装 @\(entry.name)：", "Couldn't install @\(entry.name): ")) + UIText.describe(error)
        }
    }

    public struct LibraryError: Error, Equatable, Sendable {
        public var message: String
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "settings")
}
