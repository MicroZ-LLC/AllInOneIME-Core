import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class SettingsService: @unchecked Sendable {
    public let platform: SettingsPlatform
    let store: SettingsStore
    private let lock = NSRecursiveLock()
    private var observation: SettingsStore.Observation?
    var revisionValue: UInt64 = 1
    private var tests: [String: SettingsStore.TestStatus] = [:]
    var libraryEntries: [PluginIndex.Entry]?
    private var codingEntries: [CodingPackIndex.Entry]?
    public let codingLibrary: CodingPackLibrary
    private var runs: [Run: Running] = [:]

    struct Run: Hashable {
        var field: String
        var item: String?
    }

    final class Running: @unchecked Sendable {
        typealias Outcome = Result<SettingsActionOutcome, SettingsProblem>
        private let lock = NSLock()
        private var answer: Outcome?
        private var waiting: CheckedContinuation<Outcome, Never>?
        private var running: Task<Void, Never>?

        var task: Task<Void, Never>? {
            get { lock.lock(); defer { lock.unlock() }; return running }
            set {
                lock.lock()
                running = newValue
                let stopped = answer != nil
                lock.unlock()
                if stopped { newValue?.cancel() }
            }
        }

        func answer(_ outcome: Outcome) {
            lock.lock()
            guard answer == nil else { lock.unlock(); return }
            answer = outcome
            let waiting = waiting
            self.waiting = nil
            lock.unlock()
            waiting?.resume(returning: outcome)
        }

        func stop(_ problem: SettingsProblem) {
            task?.cancel()
            answer(.failure(problem))
        }

        var outcome: Outcome {
            get async {
                await withCheckedContinuation { continuation in
                    lock.lock()
                    if let answer {
                        lock.unlock()
                        continuation.resume(returning: answer)
                    } else {
                        waiting = continuation
                        lock.unlock()
                    }
                }
            }
        }
    }
    let library: PluginLibrary
    private let secrets: APIKeys.Keychain?
    private let addedApps = SettingsSchema.AddedApps()
    private let extensionCache = ExtensionCache()
    private let hashes = FileHashes()

    public var changed: @Sendable (UInt64) -> Void {
        get { hooks.withLock { $0.changed } }
        set { hooks.withLock { $0.changed = newValue } }
    }
    public var keySource: @Sendable (Provider) -> APIKeys.Source {
        get { hooks.withLock { $0.keySource } }
        set { hooks.withLock { $0.keySource = newValue } }
    }
    public var suggestionStatuses: @Sendable () -> [CompletionSourceStatus] {
        get { hooks.withLock { $0.suggestionStatuses } }
        set { hooks.withLock { $0.suggestionStatuses = newValue } }
    }
    public var pluginsChanged: @Sendable () -> Void {
        get { hooks.withLock { $0.pluginsChanged } }
        set { hooks.withLock { $0.pluginsChanged = newValue } }
    }
    public var recentApps: @Sendable () -> [String] {
        get { hooks.withLock { $0.recentApps } }
        set { hooks.withLock { $0.recentApps = newValue } }
    }
    public var loadCredentials: Converter.CredentialLoader {
        get { hooks.withLock { $0.loadCredentials } }
        set { hooks.withLock { $0.loadCredentials = newValue } }
    }
    public var notionSession: URLSession {
        get { hooks.withLock { $0.notionSession } }
        set { hooks.withLock { $0.notionSession = newValue } }
    }
    public var extensionSourcesFolder: URL {
        get { hooks.withLock { $0.extensionSourcesFolder } }
        set { hooks.withLock { $0.extensionSourcesFolder = newValue } }
    }
    public var commandTestAI: CommandTrial.Asker? {
        get { hooks.withLock { $0.commandTestAI } }
        set { hooks.withLock { $0.commandTestAI = newValue } }
    }
    var actionStarts: @Sendable () async -> Void {
        get { hooks.withLock { $0.actionStarts } }
        set { hooks.withLock { $0.actionStarts = newValue } }
    }
    public var interfaceLanguage: @Sendable (Config) -> String {
        get { hooks.withLock { $0.interfaceLanguage } }
        set { hooks.withLock { $0.interfaceLanguage = newValue } }
    }

    let hooks = Locked(initialState: Hooks())
    private let notifying = NSLock()

    public init(
        store: SettingsStore, platform: SettingsPlatform, library: PluginLibrary = PluginLibrary(),
        secrets: APIKeys.Keychain? = nil, codingLibrary: CodingPackLibrary? = nil
    ) {
        self.store = store
        self.platform = platform
        self.library = library
        self.codingLibrary =
            codingLibrary
            ?? CodingPackLibrary(
                store: CodingPackStore(
                    directory: library.directory == PluginStore.directory
                        ? CodingPackStore.defaultDirectory
                        : library.directory.deletingLastPathComponent().appendingPathComponent("CodingPacks", isDirectory: true)))
        self.secrets = secrets
        observation = store.observe { [unowned self] _ in revisionValue += 1 }
    }

    public var revision: UInt64 { locked { revisionValue } }

    public func document() -> SettingsDocument {
        current().document
    }

    public func current() -> (revision: UInt64, document: SettingsDocument) {
        changing { store.reloadIfChanged() }
        return scoped { locked { (revisionValue, build().document) } }
    }

    public func checkForChanges() {
        changing { store.reloadIfChanged() }
    }

    public func writingFile<T>(_ write: () throws -> T) throws -> T {
        try changing { () -> Result<T, Error> in
            defer { store.reloadIfChanged() }
            return Result(catching: write)
        }.get()
    }

    public func set(
        _ id: String, to value: AIConfig.JSONValue, revision: UInt64? = nil,
        shown: AIConfig.JSONValue? = nil
    ) -> Result<Void, SettingsProblem> {
        scoped { setting(id, to: value, revision: revision, shown: shown) }
    }

    private func setting(
        _ id: String, to value: AIConfig.JSONValue, revision: UInt64?,
        shown: AIConfig.JSONValue?
    ) -> Result<Void, SettingsProblem> {
        changing { () -> Result<Void, SettingsProblem> in
            store.reloadIfChanged()
            if let revision, revision != revisionValue { return .failure(Self.stale(id)) }
            let built = build()
            guard let field = built.document.field(id) else { return .failure(Self.unknown(id)) }
            if let problem = built.document.loadError.map({ Self.broken($0, id) }) { return .failure(problem) }
            guard field.readOnly != true, let setter = built.setters[id] else { return .failure(Self.problem(.notChangeable, id)) }
            var value = value
            if let shown {
                switch Self.edited(value, shown: shown, of: field, rules: .init(platform)) {
                case let .success(edited): value = edited
                case let .failure(problem): return .failure(problem)
                }
            }
            if let problem = Self.check(value, for: field) { return .failure(problem) }
            return saving(id) {
                do {
                    try setter(value)
                } catch let problem as SettingsProblem {
                    return problem
                } catch {
                    return SettingsProblem(.failed, field: id, message: UIText.describe(error))
                }
                return nil
            }
        }
    }

    private func saving(_ id: String?, _ change: () -> SettingsProblem?) -> Result<Void, SettingsProblem> {
        let failures = store.failedSaves
        if let problem = change() { return .failure(problem) }
        if store.failedSaves == failures { store.save() }
        guard store.failedSaves == failures else {
            return .failure(SettingsProblem(.failed, field: id, message: store.saveError ?? ""))
        }
        return .success(())
    }

    public static let longActions = [
        SettingsAction.test, SettingsAction.browse, SettingsAction.install, SettingsAction.signIn, SettingsAction.refresh,
        SettingsAction.check, SettingsAction.update, SettingsAction.retry,
    ]

    public static func takesAWhile(_ action: SettingsAction) -> Bool {
        longActions.contains(action.name)
    }

    public func perform(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        await UIText.$scopedLanguage.withValue(language) {
            guard let secrets else { return await performing(action) }
            var platform = Platform.current
            platform.secrets = secrets
            return await Platform.$override.withValue(platform) { await performing(action) }
        }
    }

    public func performNow(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        scoped { () -> Result<SettingsActionOutcome, SettingsProblem> in
            if let problem = check(action) { return .failure(problem) }
            return now(action)
        }
    }

    private func performing(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        if let problem = check(action) { return .failure(problem) }
        if let tried = await commandTryOut(action) { return tried }
        return Self.takesAWhile(action) ? await running(action) : now(action)
    }

    private func running(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        let run = Run(field: action.field, item: action.item)
        let (running, starts) = (Running(), actionStarts)
        changing {
            runs[run]?.stop(Self.cancelled(action.field))
            runs[run] = running
            if action.name == SettingsAction.test { tests[SettingsSchema.testKey(action.field, item: action.item)] = nil }
            revisionValue += 1
            let config = store.config
            running.task = Task {
                await starts()
                running.answer(await longAction(action, config: config))
            }
        }
        let result = await withTaskCancellationHandler {
            await running.outcome
        } onCancel: {
            running.stop(Self.cancelled(action.field))
        }
        changing {
            guard runs[run] === running else { return }
            runs[run] = nil
            revisionValue += 1
        }
        return result
    }

    private func longAction(_ action: SettingsAction, config: Config) async -> Result<SettingsActionOutcome, SettingsProblem> {
        if action.field == SettingsSchema.codingLibraryField { return await codingPacks(action) }
        if let result = await downloadAction(action) { return result }
        switch action.name {
        case SettingsAction.test: return await test(action, config: config)
        case SettingsAction.browse: return await browse(action)
        case SettingsAction.signIn, SettingsAction.refresh:
            let failure = await account(action)
            return Task.isCancelled ? .failure(Self.cancelled(action.field)) : Self.done(action, failure: failure)
        default: return await install(action)
        }
    }

    private func cancel(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        if stopTrial(action.field) || stop(field: action.field, where: { action.item == nil || $0 == action.item }) { revisionValue += 1 }
        return .success(SettingsActionOutcome())
    }

    private func stop(field: String, where item: (String?) -> Bool) -> Bool {
        let stopped = runs.keys.filter { $0.field == field && item($0.item) }
        for run in stopped { runs.removeValue(forKey: run)?.stop(Self.cancelled(field)) }
        return !stopped.isEmpty
    }

    private func now(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        if let done = changing({ () -> Result<SettingsActionOutcome, SettingsProblem>? in
            guard let handler = build().handlers[action.field] else { return nil }
            if let error = loadError, ![SettingsAction.setKey, SettingsAction.removeKey].contains(action.name) {
                return .failure(Self.broken(error, action.field))
            }
            var outcome = SettingsActionOutcome()
            let done = saving(action.field) { () -> SettingsProblem? in
                switch handler(action) {
                case let .success(done): outcome = done
                case let .failure(problem): return problem
                }
                return nil
            }
            if case .success = done { revisionValue += 1 }
            return done.map { outcome }
        }) {
            return done
        }
        switch action.name {
        case SettingsAction.setKey, SettingsAction.removeKey: return changing { secret(action) }
        case SettingsAction.remove: return changing { remove(action) }
        case SettingsAction.save, SettingsAction.delete: return changing { command(action) }
        case SettingsAction.cancel: return changing { cancel(action) }
        case SettingsAction.signOut, SettingsAction.subscribe, SettingsAction.manageSubscription:
            return changing {
                revisionValue += 1
                return Self.done(action, failure: accountNow(action))
            }
        default: return .failure(Self.problem(.notChangeable, action.field))
        }
    }

    private func check(_ action: SettingsAction) -> SettingsProblem? {
        let found = changing { () -> Result<SettingsDocument.Field, SettingsProblem> in
            store.reloadIfChanged()
            let document = build().document
            guard let field = document.field(action.field) else { return .failure(Self.unknown(action.field)) }
            let actions = (field.actions ?? []) + (field.items ?? []).flatMap { $0.actions ?? [] }
            if action.name == SettingsAction.cancel, actions.contains(where: Self.longActions.contains) { return .success(field) }
            guard
                field.actions?.contains(action.name) == true
                    || (action.item != nil && field.items?.contains { $0.actions?.contains(action.name) == true } == true)
            else {
                return .failure(Self.problem(.notChangeable, action.field))
            }
            return .success(field)
        }
        if case let .failure(problem) = found { return problem }
        return nil
    }

    private func scoped<T>(_ body: () -> T) -> T {
        UIText.$scopedLanguage.withValue(language) {
            guard let secrets else { return body() }
            var platform = Platform.current
            platform.secrets = secrets
            return Platform.$override.withValue(platform, operation: body)
        }
    }

    private var language: String { interfaceLanguage(locked { store.config }) }

    func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func changing<T>(_ body: () -> T) -> T {
        let (result, before, after) = locked { () -> (T, UInt64, UInt64) in
            let before = revisionValue
            let result = body()
            return (result, before, revisionValue)
        }
        if after != before { notify(after) }
        return result
    }

    private func notify(_ revision: UInt64) {
        notifying.lock()
        defer { notifying.unlock() }
        let changed = hooks.withLock { hooks -> (@Sendable (UInt64) -> Void)? in
            guard revision > hooks.notified else { return nil }
            hooks.notified = revision
            return hooks.changed
        }
        changed?(revision)
    }

    private func secret(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        let setting = action.name == SettingsAction.setKey
        let key = action.key ?? ""
        if setting, key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure(SettingsProblem(.badValue, field: action.field, message: Self.noKey))
        }
        let error: String?
        switch action.field {
        case "notes.notionToken": error = setting ? store.saveNotionToken(key) : store.removeNotionToken()
        default:
            guard let provider = Self.keyProvider(action.field) else { return .failure(Self.unknown(action.field)) }
            error = setting ? store.saveKey(key, for: provider) : store.removeKey(provider)
        }
        if let error { return .failure(SettingsProblem(.failed, field: action.field, message: error)) }
        return .success(SettingsActionOutcome())
    }

    private static func keyProvider(_ field: String) -> Provider? {
        guard field.hasSuffix(".key"), let provider = Provider(rawValue: String(field.dropLast(4))),
            [.anthropic, .gemini, .openai].contains(provider)
        else { return nil }
        return provider
    }

    private func test(_ action: SettingsAction, config: Config) async -> Result<SettingsActionOutcome, SettingsProblem> {
        let status: SettingsStore.TestStatus
        switch action.field {
        case "commands.custom":
            return await commandTest(action, config: config)
        case "provider.test":
            status = await SettingsStore.testConnection(config, loadCredentials: loadCredentials)
        case "notes.notion":
            guard action.value == nil || action.value?.string != nil else { return .failure(Self.problem(.badValue, action.field)) }
            let kept = locked { store.config.notes.notion }
            do {
                let target = try await SettingsStore.resolveNotion(link: action.value?.string ?? "", kept: kept, session: notionSession)
                guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
                changing { store.useNotion(target) }
                status = .passed(target.label(language: UIText.language))
            } catch {
                status = .failed(UIText.describe(error))
            }
        default:
            return .failure(Self.unknown(action.field))
        }
        guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
        locked { tests[action.field] = status }
        return Self.answer(status, action.field)
    }

    private static func answer(_ status: SettingsStore.TestStatus, _ field: String) -> Result<SettingsActionOutcome, SettingsProblem> {
        switch status {
        case let .passed(text): return .success(SettingsActionOutcome(message: "✓ " + text))
        case let .failed(text): return .failure(SettingsProblem(.failed, field: field, message: "✗ " + text))
        case .idle, .running: return .success(SettingsActionOutcome())
        }
    }

    private func commandTest(_ action: SettingsAction, config: Config) async -> Result<SettingsActionOutcome, SettingsProblem> {
        guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
        let sample: String, confirmed: Bool
        switch action.value {
        case nil: (sample, confirmed) = ("", false)
        case let .string(text)?: (sample, confirmed) = (text, false)
        case let .object(keys)? where keys["sample"].map { $0.string != nil } ?? true:
            (sample, confirmed) = (keys["sample"]?.string ?? "", keys["confirmed"]?.bool == true)
        default: return .failure(Self.problem(.badValue, action.field))
        }
        guard let command = config.customCommands.first(where: { $0.name.lowercased() == action.item?.lowercased() }),
            CommandTrial.offered(command.type)
        else {
            return .failure(Self.problem(.badValue, action.field))
        }
        if CommandTrial.asks(command.type), !confirmed {
            return .failure(SettingsProblem(.confirm, field: action.field, message: CommandTrial.confirmation(config)))
        }
        let ask = commandTestAI ?? { command, sample in try await CommandTrial.ask(command, sample: sample, config: config) }
        let status: SettingsStore.TestStatus
        do {
            status = .passed(try await CommandTrial.run(command, sample: sample, ask: ask))
        } catch {
            status = .failed(UIText.describe(error))
        }
        let shown = locked { () -> Bool in
            guard !Task.isCancelled,
                store.config.customCommands.first(where: { $0.name.lowercased() == command.name.lowercased() }) == command
            else { return false }
            tests[SettingsSchema.testKey(action.field, item: command.name)] = status
            return true
        }
        return shown ? Self.answer(status, action.field) : .failure(Self.cancelled(action.field))
    }

    private func browse(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        let found = await SettingsStore.libraryEntries(library)
        guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
        switch found {
        case let .success(entries):
            locked { libraryEntries = entries }
            return .success(SettingsActionOutcome())
        case let .failure(error):
            return .failure(SettingsProblem(.failed, field: action.field, message: error.message))
        }
    }

    private func codingPacks(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        do {
            if action.name == SettingsAction.browse {
                let offered = codingLibrary.offered(in: try await codingLibrary.fetchIndex())
                guard !Task.isCancelled else { return .failure(Self.cancelled(action.field)) }
                locked { codingEntries = offered }
                return .success(SettingsActionOutcome())
            }
            guard let entry = locked({ codingEntries?.first { $0.language == action.item } }) else {
                return .failure(Self.problem(.badValue, action.field))
            }
            try await codingLibrary.install(entry)
            if Task.isCancelled { changing { revisionValue += 1 } }
            return .success(SettingsActionOutcome())
        } catch {
            return .failure(
                Task.isCancelled
                    ? Self.cancelled(action.field)
                    : SettingsProblem(.failed, field: action.field, message: UIText.describe(error)))
        }
    }

    private func install(_ action: SettingsAction) async -> Result<SettingsActionOutcome, SettingsProblem> {
        guard store.persists else { return .success(SettingsActionOutcome()) }
        guard let entry = locked({ libraryEntries?.first { $0.name == action.item } }) else {
            return .failure(Self.problem(.badValue, action.field))
        }
        let fresh = library.status(of: entry) == .notInstalled
        if let error = await SettingsStore.install(entry, from: library) {
            return .failure(Task.isCancelled ? Self.cancelled(action.field) : SettingsProblem(.failed, field: action.field, message: error))
        }
        let installed = PluginStore.load(from: library.directory).plugins.filter { $0.name == entry.name }
        changing {
            let forgot = fresh && store.config.forgetPlugin(entry.name)
            if store.config.approveNewPlugins(installed) || forgot {
                store.save()
                revisionValue += 1
            }
        }
        if Task.isCancelled { changing { revisionValue += 1 } }
        pluginsChanged()
        return .success(SettingsActionOutcome())
    }

    private func remove(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        guard let plugin = PluginStore.load(from: library.directory).plugins.first(where: { $0.name == action.item }) else {
            return .failure(Self.problem(.badValue, action.field))
        }
        if let error = store.uninstall(plugin) { return .failure(SettingsProblem(.failed, field: action.field, message: error)) }
        revisionValue += 1
        pluginsChanged()
        return .success(SettingsActionOutcome())
    }

    private func command(_ action: SettingsAction) -> Result<SettingsActionOutcome, SettingsProblem> {
        guard store.canSave else { return .failure(Self.broken(loadError ?? "", action.field)) }
        if action.name == SettingsAction.delete, let item = action.item, item.hasPrefix(CustomCommand.Refused.itemPrefix) {
            let refused = store.config.refusedCustomCommands
            guard let index = Int(item.dropFirst(CustomCommand.Refused.itemPrefix.count)), refused.indices.contains(index) else {
                return .failure(Self.problem(.badValue, action.field))
            }
            return saving(action.field) {
                store.deleteRefusedCommand(refused[index])
                return nil
            }.map { SettingsActionOutcome() }
        }
        if action.name == SettingsAction.delete {
            guard let name = action.item, store.config.customCommands.contains(where: { $0.name.lowercased() == name.lowercased() }) else {
                return .failure(Self.problem(.badValue, action.field))
            }
            forgetTest(action.field, name)
            return saving(action.field) {
                store.deleteCommand(named: name)
                return nil
            }.map { SettingsActionOutcome() }
        }
        var definition = action.value
        if case var .object(keys)? = definition, case let .string(line)? = keys["argv"] {
            guard let argv = CustomCommand.arguments(fromCommandLine: line, rules: .init(platform)) else {
                return .failure(SettingsProblem(.badValue, field: action.field, message: UIText.describe(.unbalancedQuote)))
            }
            keys["argv"] = argv.isEmpty ? nil : .array(argv.map(AIConfig.JSONValue.string))
            definition = .object(keys)
        }
        guard let value = definition, let data = try? JSONEncoder().encode(value),
            let command = try? JSONDecoder().decode(CustomCommand.self, from: data)
        else {
            return .failure(Self.problem(.badValue, action.field))
        }
        let plugins = PluginStore.load(from: library.directory).plugins.map(\.name)
        if let problem = command.problem(
            among: store.otherCommands(than: action.item), plugins: plugins,
            unread: store.config.unreadCustomCommandNames, trigger: store.config.triggerWhileOn, absent: store.config.absentAddons)
        {
            return .failure(SettingsProblem(.badValue, field: action.field, message: UIText.describe(problem)))
        }
        for name in [action.item, command.name].compactMap({ $0 }) { forgetTest(action.field, name) }
        return saving(action.field) {
            store.saveCommand(command, editing: action.item)
                ? nil : SettingsProblem(.badValue, field: action.field, message: UIText.describe(.nameTaken))
        }.map { SettingsActionOutcome() }
    }

    private func forgetTest(_ field: String, _ name: String) {
        tests[SettingsSchema.testKey(field, item: name)] = nil
        if stop(field: field, where: { $0?.lowercased() == name.lowercased() }) { revisionValue += 1 }
    }

    static var notChangeable: String { tr("这个设置不能这样改", "This setting isn't changed this way") }
    static var noKey: String { tr("没有 key，什么都没保存", "No key: nothing was saved") }
    static var badValue: String { tr("这个设置不接受这个值", "This setting doesn't take that value") }

    static func problem(_ code: SettingsProblem.Code, _ field: String?) -> SettingsProblem {
        SettingsProblem(code, field: field, message: code == .notChangeable ? notChangeable : badValue)
    }

    static func cancelled(_ id: String?) -> SettingsProblem {
        SettingsProblem(.cancelled, field: id, message: tr("已取消", "Cancelled"))
    }

    static func stale(_ id: String?) -> SettingsProblem {
        SettingsProblem(
            .stale, field: id,
            message: tr(
                "设置刚在别处改过，没有改动；这里是现在的设置",
                "The settings changed meanwhile: nothing was changed, and here they are now"))
    }

    static func unknown(_ id: String) -> SettingsProblem {
        SettingsProblem(.unknownField, field: id, message: tr("这里没有这个设置", "There's no such setting here"))
    }

    static func broken(_ error: String, _ id: String?) -> SettingsProblem {
        SettingsProblem(.configBroken, field: id, message: tr("配置文件有误，未做修改：", "The config file has an error and was left as is: ") + error)
    }

    static func check(_ value: AIConfig.JSONValue, for field: SettingsDocument.Field) -> SettingsProblem? {
        func bad(_ message: String = badValue) -> SettingsProblem { SettingsProblem(.badValue, field: field.id, message: message) }
        if value == .null, field.kind != .choice {
            return field.optional == true && [.number, .text].contains(field.kind) ? nil : bad()
        }
        switch field.kind {
        case .toggle:
            return value.bool == nil ? bad() : nil
        case .integer, .number:
            guard case let .number(number) = value, number.isFinite else { return bad() }
            if field.kind == .integer, number.rounded() != number { return bad() }
            let low = field.min ?? -.infinity, high = field.max ?? .infinity
            if number < low || number > high {
                return bad(tr("要在 \(shown(low)) 到 \(shown(high)) 之间", "Between \(shown(low)) and \(shown(high))"))
            }
            if field.kind == .integer, let step = field.step, let min = field.min,
                (number - min).truncatingRemainder(dividingBy: step) != 0
            {
                return bad()
            }
            return nil
        case .text:
            return value.string == nil ? bad() : nil
        case .choice:
            return field.choices?.contains(where: { $0.value == value && ($0.disabled != true || value == field.value ?? .null) }) == true
                ? nil : bad()
        case .choices:
            let now = field.value?.array ?? []
            guard case let .array(values) = value, Set(values.compactMap(\.string)).count == values.count,
                values.allSatisfy({ value in
                    field.choices?.contains { $0.value == value && ($0.disabled != true || now.contains(value)) } == true
                })
            else {
                return bad()
            }
            let low = field.minCount ?? 0, high = field.maxCount ?? Int.max
            if values.count < low || values.count > high {
                return bad(
                    high == Int.max ? tr("至少选 \(low) 个", "Pick at least \(low)") : tr("选 \(low) 到 \(high) 个", "Pick \(low) to \(high)"))
            }
            return nil
        case .words:
            if field.text != nil, value.string != nil { return nil }
            guard case let .array(values) = value, values.allSatisfy({ $0.string != nil }) else { return bad() }
            return nil
        case .secret, .items, .info, .button:
            return problem(.notChangeable, field.id)
        }
    }

    static func edited(
        _ value: AIConfig.JSONValue, shown: AIConfig.JSONValue, of field: SettingsDocument.Field,
        rules: CustomCommand.LineRules = .shell
    ) -> Result<AIConfig.JSONValue, SettingsProblem> {
        let now = field.value?.strings ?? []
        func list(_ value: AIConfig.JSONValue) -> [String]? {
            guard field.kind == .words, field.text != nil, let line = value.string else { return value.strings }
            return field.ordered == true
                ? CustomCommand.arguments(fromCommandLine: line, rules: rules) : RedactionSettings.words(from: line)
        }
        guard [.words, .choices].contains(field.kind), let shown = list(shown) else { return .failure(problem(.badValue, field.id)) }
        if field.kind == .words, field.ordered == true {
            return now == shown ? .success(value) : .failure(stale(field.id))
        }
        guard let list = list(value) else { return .failure(problem(.badValue, field.id)) }
        switch field.kind {
        case .words:
            return .success(.array(RedactionSettings.edited(now, to: list, shown: shown).map(AIConfig.JSONValue.string)))
        default:
            return .success(.array(merged(now, shown: shown, edited: list).map(AIConfig.JSONValue.string)))
        }
    }

    static func merged(_ now: [String], shown: [String], edited: [String]) -> [String] {
        var result = edited.filter { !shown.contains($0) || now.contains($0) }
        for (index, item) in now.enumerated() where !shown.contains(item) && !result.contains(item) {
            let after = now[..<index].last(where: result.contains).flatMap { result.firstIndex(of: $0) }
            result.insert(item, at: after.map { $0 + 1 } ?? 0)
        }
        return result
    }

    static func shown(_ number: Double) -> String {
        number.rounded() == number ? String(Int(number)) : String(format: "%g", number)
    }

    private func build() -> (
        document: SettingsDocument, setters: [String: (AIConfig.JSONValue) throws -> Void],
        handlers: [String: SettingsSchema.Handler]
    ) {
        var builder = SettingsSchema(
            store: store, platform: platform, keySource: keySource, tests: tests,
            libraryEntries: libraryEntries, library: library)
        (builder.recentApps, builder.sessionAvailability, builder.lettersAsTyped) = (recentApps(), sessionAvailability(), lettersAsTyped)
        (builder.hosted, builder.updates, builder.personalDictionaries) = (hosted, updates, personalDictionaries)
        (builder.languagePacks, builder.keyboardLayouts, builder.notesFolder) = (languagePacks, keyboardLayouts, notesFolder)
        if store.config.ai == .provider(.hosted), keySource(.hosted) != .none {
            builder.hosted?.loadOnce { [weak self] in self?.statusesChanged() }
        }
        (builder.addedApps, builder.commandShelf, builder.autocomplete) = (addedApps, commandShelf, autocomplete)
        builder.extensions = ExtensionStore.load(ExtensionStore.folders(store.config, found: []), cache: extensionCache)
        (builder.extensionSourcesFolder, builder.sha256) = (extensionSourcesFolder, hashes.sha256(of:))
        (builder.suggestionStatuses, builder.refreshSuggestions) = (suggestionStatuses(), refreshSuggestions)
        (builder.codingPacks, builder.codingEntries) = (codingLibrary.store, codingEntries)
        let sections = UIText.withMagicKey(of: store.config) { builder.sections() }
        var document = SettingsDocument(
            language: UIText.language, platform: platform, loadError: loadError,
            saveError: store.saveError, sections: sections, strings: UIText.settingsWindowStrings)
        for s in document.sections.indices {
            for f in document.sections[s].fields.indices {
                let id = document.sections[s].fields[f].id
                if runs[Run(field: id, item: nil)] != nil {
                    document.sections[s].fields[f].running = true
                    document.sections[s].fields[f].actions = (document.sections[s].fields[f].actions ?? []) + [SettingsAction.cancel]
                }
                for i in (document.sections[s].fields[f].items ?? []).indices {
                    guard let item = document.sections[s].fields[f].items?[i], runs[Run(field: id, item: item.id)] != nil else { continue }
                    document.sections[s].fields[f].items?[i].running = true
                    document.sections[s].fields[f].items?[i].actions = (item.actions ?? []) + [SettingsAction.cancel]
                }
            }
        }
        if store.loadError != nil {
            for s in document.sections.indices {
                document.sections[s].fields = document.sections[s].fields.map(Self.readOnly)
            }
        }
        return (document, builder.setters, builder.handlers)
    }

    private var loadError: String? {
        guard platform == .windows else { return store.loadError }
        let path = store.configURL.path
        return store.loadError?.replacingOccurrences(of: path, with: CorePaths.windowsWritten(path))
    }

    static func readOnly(_ field: SettingsDocument.Field) -> SettingsDocument.Field {
        var field = field
        if [.toggle, .integer, .number, .text, .choice, .choices, .words].contains(field.kind) { field.readOnly = true }
        field.items = field.items?.map { item in
            var item = item
            item.fields = item.fields?.map(readOnly)
            return item
        }
        return field
    }
}

extension AIConfig.JSONValue {
    var string: String? {
        if case let .string(text) = self { return text }
        return nil
    }

    var bool: Bool? {
        if case let .bool(on) = self { return on }
        return nil
    }

    var number: Double? {
        if case let .number(number) = self { return number }
        return nil
    }

    var array: [AIConfig.JSONValue]? {
        if case let .array(values) = self { return values }
        return nil
    }
}
