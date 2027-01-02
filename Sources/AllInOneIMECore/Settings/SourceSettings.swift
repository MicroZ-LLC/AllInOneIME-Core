import Foundation

public final class SourceSettings: Sendable {
    enum Step: Sendable {
        case cloning
        case pick(ExtensionSourceManager.Clone)
        case review(ExtensionSourceManager.Clone, ExtensionSourceReview)
        case failed(any Error)

        var clone: ExtensionSourceManager.Clone? {
            switch self {
            case let .pick(clone), let .review(clone, _): return clone
            case .cloning, .failed: return nil
            }
        }
    }

    enum Trouble: Sendable {
        case pin(any Error)
        case trash(String, folder: String)
        case status(any Error)
    }

    struct Busy: LocalizedError {
        var errorDescription: String? { SourceText.busy }
    }

    struct Draft: Sendable {
        var source: ExtensionSource
        var had: ExtensionSource?
        var step = Step.cloning
    }

    struct Access: Sendable {
        var config: @Sendable () -> Config
        var change: @Sendable (@Sendable (inout Config) -> Void) -> SettingsProblem?
        var changed: @Sendable () -> Void
        var plugins: @Sendable () -> [InstalledPlugin]
    }

    private struct State: Sendable {
        var access: Access?
        var busy: Set<String> = []
        var draft: Draft?, drafts = 0
        var trouble: Trouble?
    }

    let root: URL
    let reveal: @Sendable (URL) -> String?
    private let git: @Sendable (_ quiet: Bool) -> any GitRunning
    private let state = Locked(initialState: State())
    private let files = Locked(initialState: ())

    public init(
        root: URL = ExtensionSources.directory, git: @escaping @Sendable (_ quiet: Bool) -> any GitRunning = { GitProgram(quiet: $0) },
        reveal: @escaping @Sendable (URL) -> String?
    ) {
        (self.root, self.git, self.reveal) = (root, git, reveal)
    }

    func attach(_ access: Access) { state.withLock { $0.access = access } }

    var draft: Draft? { state.withLock { $0.draft } }
    var trouble: Trouble? { state.withLock { $0.trouble } }
    var access: Access? { state.withLock { $0.access } }

    func isBusy(_ source: ExtensionSource) -> Bool { state.withLock { $0.busy.contains(source.url) } }
    func manager(quiet: Bool = false) -> ExtensionSourceManager { ExtensionSourceManager(root: root, git: git(quiet)) }
    func statuses() -> [String: ExtensionSourceStatus] { manager().statuses() }

    public func updateCount(_ config: Config) -> Int {
        guard !config.extensionSources.isEmpty else { return 0 }
        let statuses = statuses()
        return config.extensionSources.filter { $0.pin == nil && ExtensionSources.isTrusted($0, statuses[$0.url]) }
            .reduce(0) { $0 + (statuses[$1.url]?.updates.count ?? 0) }
    }

    @discardableResult
    func keep(_ status: ExtensionSourceStatus?, for url: String) throws -> [String: ExtensionSourceStatus] {
        try files.withLock { _ in
            var all = try ExtensionSourceStatus.read(from: manager().statusFile)
            all[url] = status
            try manager().save(all)
            return all
        }
    }

    public func start(
        after delay: TimeInterval = ExtensionSources.firstCheckDelay, every interval: TimeInterval = ExtensionSources.checkInterval
    ) {
        Task.detached(priority: .utility) { [weak self] in
            self?.manager().removeLeftovers()
            self?.takeOutUnreviewed()
            try? await Task.sleep(for: .seconds(delay))
            while let self, !Task.isCancelled {
                await checkAll()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }

    func takeOutUnreviewed() {
        guard let statuses = try? ExtensionSourceStatus.read(from: manager().statusFile) else { return }
        _ = access?.change { ExtensionSources.quarantine(&$0, statuses: statuses, root: root) }
    }

    func checkAll() async {
        for url in (access?.config().extensionSources ?? []).map(\.url) {
            guard let source = access?.config().extensionSources.first(where: { $0.url == url }),
                ExtensionSources.shouldCheck(source, status: statuses()[url], automatic: true)
            else { continue }
            await perform(source, quiet: true, moves: false) { try await $0.check(source, $1) }
        }
    }

    typealias Work = @Sendable (ExtensionSourceManager, ExtensionSourceStatus) async throws -> ExtensionSourceStatus

    @discardableResult
    private func perform(
        _ source: ExtensionSource, quiet: Bool = false, moves: Bool = true, thenSaving save: @Sendable () -> (any Error)? = { nil },
        _ work: Work
    ) async -> (any Error)? {
        guard state.withLock({ $0.busy.insert(source.url).inserted }) else { return Busy() }
        access?.changed()
        defer {
            _ = state.withLock { $0.busy.remove(source.url) }
            access?.changed()
        }
        guard let status = statuses()[source.url] else { return ExtensionSourceError.notTrusted }
        let manager = manager(quiet: quiet)
        do {
            if moves {
                try await apart(source, status, manager, save, work)
            } else {
                let apart = try await manager.apartToLook(source)
                defer { if let apart { manager.discard(apart) } }
                var there = manager
                there.root = apart?.root ?? root
                try keep(try await work(there, status), for: source.url)
            }
            return nil
        } catch let unsaved as Unsaved {
            return unsaved.why
        } catch {
            var failed = statuses()[source.url] ?? status
            failed.error = SourceText.describe(error)
            if case ExtensionSourceError.notFastForward = error { failed.fastForward = false }
            do { try keep(failed, for: source.url) } catch let unsaved {
                if !quiet { state.withLock { $0.trouble = .status(unsaved) } }
            }
            return error
        }
    }

    private struct Unsaved: Error {
        let why: any Error
    }

    @_optimize(none)
    private func apart(
        _ source: ExtensionSource, _ status: ExtensionSourceStatus, _ manager: ExtensionSourceManager,
        _ save: @Sendable () -> (any Error)?, _ work: Work
    ) async throws {
        let had = configured(source.url)
        let apart = try await manager.apart(source)
        defer { manager.discard(apart) }
        var there = manager
        there.root = apart.root
        try await manager.install(
            apart, try await work(there, status),
            saving: { new in
                guard Self.isSame(had, configured(source.url)) else { throw ExtensionSourceManager.ApartError.changedMeanwhile }
                try keep(new, for: source.url)
                guard let why = save() else { return }
                try? keep(status, for: source.url)
                throw Unsaved(why: why)
            },
            stuck: {
                var unsure = status
                unsure.trusted = false
                return (try? keep(unsure, for: source.url)) != nil
            })
    }

    private func configured(_ url: String) -> ExtensionSource? { access?.config().extensionSources.first { $0.url == url } }

    private static func isSame(_ one: ExtensionSource?, _ other: ExtensionSource?) -> Bool {
        [one?.url, one?.pin, one?.branch, one?.path] == [other?.url, other?.pin, other?.branch, other?.path]
    }

    func check(_ source: ExtensionSource) { looks(at: source, moves: false) { try await $0.check(source, $1) } }

    func update(_ source: ExtensionSource) { looks(at: source) { try await $0.update(source, $1) } }

    private func looks(at source: ExtensionSource, moves: Bool = true, _ work: @escaping Work) {
        state.withLock { $0.trouble = nil }
        Task.detached { [self] in await perform(source, moves: moves, work) }
    }

    private static func pin(_ url: String, to pin: String?, in config: inout Config) {
        guard let index = config.extensionSources.firstIndex(where: { $0.url == url }) else { return }
        config.extensionSources[index].pin = pin
    }

    private func savePin(_ pin: String?, of url: String) -> SettingsProblem? {
        guard access?.config().extensionSources.contains(where: { $0.url == url }) == true else {
            return SettingsProblem(.failed, field: nil, message: SourceText.describe(ExtensionSourceError.notAdded))
        }
        return access?.change { SourceSettings.pin(url, to: pin, in: &$0) }
    }

    func pin(_ source: ExtensionSource, to pin: String?) {
        guard pin != source.pin else { return }
        state.withLock { $0.trouble = nil }
        var target = source
        target.pin = nil
        let following = target
        Task.detached { [self] in
            let error = await perform(following, thenSaving: { savePin(pin, of: source.url) }) { manager, status in
                if let pin { return try await manager.pin(source, to: pin, status) }
                return try await manager.update(following, status)
            }
            if pin == nil, case ExtensionSourceError.notFastForward? = error { return review(following) }
            if let error { state.withLock { $0.trouble = .pin(error) } }
            access?.changed()
        }
    }
}

extension SourceSettings {
    func review(_ source: ExtensionSource) {
        dismiss()
        let had = configured(source.url)
        let number = state.withLock { state -> Int in
            (state.draft, state.drafts) = (Draft(source: source, had: had), state.drafts + 1)
            return state.drafts
        }
        access?.changed()
        Task.detached { [self] in
            let step: Step
            do { step = try await staged(source) } catch { step = .failed(error) }
            let isWanted = state.withLock { state in
                guard state.drafts == number, state.draft != nil else { return false }
                state.draft?.step = step
                return true
            }
            if isWanted { access?.changed() } else if let clone = step.clone { manager().discard(clone) }
        }
    }

    private func staged(_ source: ExtensionSource) async throws -> Step {
        let clone = try await manager().stage(source)
        if source.path == nil, clone.bundles.count > 1 { return .pick(clone) }
        do {
            let path = try ExtensionSources.resolveBundlePath(source.path, in: clone.folder)
            return .review(clone, look(at: clone, path: path, source))
        } catch {
            manager().discard(clone)
            throw error
        }
    }

    private func look(at clone: ExtensionSourceManager.Clone, path: String, _ source: ExtensionSource) -> ExtensionSourceReview {
        var others = access?.config() ?? .default
        let own = ExtensionSources.comparable(ExtensionSources.bundleFolder(for: source, root: root).path)
        others.extensionFolders.removeAll { ExtensionSources.comparable($0) == own }
        return ExtensionSourceReview.make(
            bundleFolder: path.isEmpty ? clone.folder : clone.folder.appendingPathComponent(path, isDirectory: true), path: path,
            url: clone.status.url, commit: clone.status.commit, commitDate: clone.status.commitDate, config: others,
            plugins: access?.plugins() ?? [], repository: clone.folder)
    }

    func choose(_ path: String) {
        guard let draft, case let .pick(clone) = draft.step, clone.bundles.contains(path) else { return }
        let number = state.withLock { state -> Int in
            state.drafts += 1
            return state.drafts
        }
        Task.detached { [self] in
            let review = look(at: clone, path: path, draft.source)
            state.withLock { if $0.drafts == number { $0.draft?.step = .review(clone, review) } }
            access?.changed()
        }
    }

    func dismiss() {
        let clone = state.withLock { state in
            defer { (state.draft, state.drafts) = (nil, state.drafts + 1) }
            return state.draft?.step.clone
        }
        if let clone { manager().discard(clone) }
    }

    func enable(in store: SettingsStore, sha256: (URL) -> String?) -> (any Error)? {
        guard let draft, case let .review(clone, review) = draft.step, review.bundle != nil else { return nil }
        var source = draft.source
        source.path = review.path.isEmpty ? nil : review.path
        guard state.withLock({ $0.busy.insert(source.url).inserted }) else { return Busy() }
        defer { _ = state.withLock { $0.busy.remove(source.url) } }
        let now = configured(source.url)
        guard Self.isSame(draft.had, now) else {
            dismiss()
            return now == nil ? ExtensionSourceError.notAdded : ExtensionSourceManager.ApartError.changedMeanwhile
        }
        do {
            let (before, manager) = (statuses()[clone.status.url], manager())
            try manager.install(
                clone, trashesOld: true,
                saving: { status in
                    var status = status
                    status.trusted = true
                    let kept = try keep(status, for: status.url)
                    do { try add(source, kept, to: store, sha256: sha256) } catch {
                        try? keep(before, for: status.url)
                        throw error
                    }
                },
                stuck: {
                    manager.putAside(clone.folder, next: ExtensionSources.cloneFolder(for: clone.status.url, root: root))
                    try? keep(nil, for: clone.status.url)
                })
        } catch { return error }
        state.withLock { ($0.draft, $0.drafts) = (nil, $0.drafts + 1) }
        return nil
    }

    private func add(
        _ source: ExtensionSource, _ statuses: [String: ExtensionSourceStatus], to store: SettingsStore, sha256: (URL) -> String?
    ) throws {
        let failure = store.saved { config in
            ExtensionSources.quarantine(&config, statuses: statuses, root: root)
            ExtensionSources.enable(source, in: &config, root: root)
            config.approveAddedSource(
                source.url, extensions: ExtensionSources.extensions(of: source, root: root), root: root,
                digest: { ExtensionDigest.of($0, root: root, sha256: sha256) })
        }
        if let failure { throw SettingsProblem(.failed, field: nil, message: failure) }
    }

    func forget(_ source: ExtensionSource) {
        var trouble: Trouble?
        do { try manager().trash(source) } catch {
            let folder = ExtensionStore.abbreviated(ExtensionSources.cloneFolder(for: source.url, root: root).path)
            trouble = .trash(error.localizedDescription, folder: folder)
        }
        do { try keep(nil, for: source.url) } catch { trouble = trouble ?? .status(error) }
        state.withLock { $0.trouble = trouble }
    }
}

extension SettingsService {
    public var sources: SourceSettings? {
        get { hooks.withLock { $0.sources } }
        set {
            newValue?.attach(
                SourceSettings.Access(
                    config: { [weak self] in self.map { service in service.locked { service.store.config } } ?? .default },
                    change: { [weak self] body in self?.changeSources(body) ?? nil }, changed: { [weak self] in self?.statusesChanged() },
                    plugins: { [weak self] in self.map { PluginStore.load(from: $0.library.directory).plugins } ?? [] }))
            hooks.withLock { $0.sources = newValue }
        }
    }

    func loadedExtensions() -> ExtensionIndex {
        let (config, found) = (store.config, ExtensionSourceFolders.shared.found)
        let folders =
            sources == nil
            ? ExtensionStore.folders(config, found: found)
            : ExtensionSourceFolders.shared.folders(config, root: extensionSourcesFolder)
        return ExtensionStore.load(folders, cache: extensionCache)
    }

    private func changeSources(_ body: (inout Config) -> Void) -> SettingsProblem? {
        changing {
            var config = store.config
            body(&config)
            if let broken = store.loadError { return SettingsProblem(.failed, field: nil, message: broken) }
            guard config != store.config else { return nil }
            let saved = saving(nil) {
                store.config = config
                return nil
            }
            guard case let .failure(problem) = saved else { return nil }
            return problem
        }
    }
}
