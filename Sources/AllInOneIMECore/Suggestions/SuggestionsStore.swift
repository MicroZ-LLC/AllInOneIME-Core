import Crypto
import Foundation

public struct CompletionSourceKey: Hashable, Sendable, Codable {
    public var plugin: String
    public var source: String

    public init(plugin: String, source: String) {
        self.plugin = plugin
        self.source = source
    }

    var fileName: String {
        guard isScriptExtension else { return "\(plugin).\(source).json" }
        let digest = SHA256.hash(data: Data(source.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(plugin).\(digest).json"
    }

    init?(fileName: String) {
        let parts = fileName.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "json", CompletionDeclaration.isName(String(parts[1])),
            parts[0] == Self.customCommands
                || PluginLibrary.isValidName(String(parts[0]))
        else { return nil }
        self.init(plugin: String(parts[0]), source: String(parts[1]))
    }

    static func isCacheFile(_ name: String) -> Bool {
        if CompletionSourceKey(fileName: name) != nil { return true }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 3 && parts[0] == Self.scriptExtensions && parts[2] == "json" && parts[1].count == 16
            && parts[1].allSatisfy(\.isHexDigit)
    }
}

public final class SuggestionsStore: @unchecked Sendable {
    static let backOff: [TimeInterval] = [60, 5 * 60, 30 * 60, 2 * 3600]
    static let failuresToPause = 5
    static let pause: TimeInterval = 24 * 3600
    static let unusedAfter: TimeInterval = 7 * 24 * 3600
    static let answerLife: TimeInterval = 10 * 60
    static let maxAnswers = 64
    static let queryFailuresToRest = 3
    static let queryRest: TimeInterval = 60

    struct Answer {
        var items: CompletionItems
        var at: Date
    }

    struct LoadedList: Sendable {
        var items: CompletionItems
        var fetchedAt: Double?

        init(_ list: CompletionList) {
            items = CompletionItems(list.items)
            fetchedAt = list.fetchedAt
        }
    }

    struct LoadFailure: Error {
        var message: String
    }

    enum Pending {
        case load(id: Int, Result<LoadedList, LoadFailure>)
        case query(id: Int, text: String, items: CompletionItems?, cancelled: Bool)
        case cache(CachedLoad?)
    }

    enum CacheState {
        case unread, reading, read
    }

    struct CachedLoad: Sendable {
        var items: CompletionItems
        var fetchedAt: Double?
        var loadedAt: Double
        var lastUsed: Double?
    }

    struct Source {
        var list: CompletionItems?
        var madeAt: Date?
        var loadedAt: Date?
        var attemptAt: Date?
        var loading: (id: Int, since: Date)?
        var failures = 0
        var failedAt: Date?
        var error: String?
        var pausedAt: Date?
        var pausedVersion: String?
        var refreshDone: Date?
        var lastUsed: Date?
        var cache = CacheState.unread
        var answers: [String: Answer] = [:]
        var query: (id: Int, text: String, since: Date, task: Task<Void, Never>?)?
        var queryFailures = 0
        var queryRestUntil: Date?
        var pending: [Pending] = []
    }

    struct State {
        var sources: [CompletionSourceKey: Source] = [:]
        var serial = 0
        var listeners: [ObjectIdentifier: @Sendable (SessionEvent) -> Void] = [:]
    }

    let state = Locked(initialState: State())
    let hashes = FileHashes()
    static let disk = DispatchQueue(label: "com.allinoneime.inputmethod.suggestions.cache")

    public init() {}

    func with<R>(_ key: CompletionSourceKey, _ body: (inout Source) -> R) -> R {
        state.withLock { state in body(&state.sources[key, default: Source()]) }
    }

    func nextID() -> Int {
        state.withLock { state in
            state.serial += 1
            return state.serial
        }
    }

    public func statuses() -> [CompletionSourceStatus] {
        state.withLock { state in
            state.sources.map { key, source in Self.status(key, source) }.sorted { ($0.plugin, $0.source) < ($1.plugin, $1.source) }
        }
    }

    public func status(_ key: CompletionSourceKey) -> CompletionSourceStatus? { status(plugin: key.plugin, source: key.source) }

    public func status(plugin: String, source: String) -> CompletionSourceStatus? {
        state.withLock { state in
            state.sources[CompletionSourceKey(plugin: plugin, source: source)].map {
                Self.status(CompletionSourceKey(plugin: plugin, source: source), $0)
            }
        }
    }

    static func status(_ key: CompletionSourceKey, _ source: Source) -> CompletionSourceStatus {
        CompletionSourceStatus(
            plugin: key.plugin, source: key.source, items: source.list?.count ?? 0, refreshed: source.loadedAt,
            error: source.error, paused: source.pausedAt != nil)
    }

    public func sha256(of url: URL) -> String? { hashes.sha256(of: url) }

    func deposit(
        _ key: CompletionSourceKey, _ result: Pending, from session: ObjectIdentifier,
        starter: @escaping @Sendable (SessionEvent) -> Void
    ) {
        let listeners = state.withLock { state -> [@Sendable (SessionEvent) -> Void] in
            state.sources[key, default: Source()].pending.append(result)
            return Array(state.listeners.values) + (state.listeners[session] == nil ? [starter] : [])
        }
        let event = SessionEvent.task(TaskID(slot: nil, serial: 0), .completionsAnswered)
        for listener in listeners { listener(event) }
    }

    func listen(_ session: ObjectIdentifier, _ deliver: (@Sendable (SessionEvent) -> Void)?) {
        state.withLock { $0.listeners[session] = deliver }
    }

    struct Committed {
        var statusChanged: [CompletionSourceKey] = []
        var cached: [CompletionSourceKey] = []
    }

    func commit(now: Date, folder: URL?, versions: [CompletionSourceKey: String]) -> Committed {
        var committed = Committed()
        var writes: [(CompletionSourceKey, Source)] = []
        state.withLock { state in
            for key in state.sources.compactMap({ $0.value.pending.isEmpty ? nil : $0.key }) {
                guard var source = state.sources[key] else { continue }
                let pending = source.pending
                source.pending = []
                for result in pending {
                    switch result {
                    case let .load(id, outcome):
                        guard source.loading?.id == id else { continue }
                        source.loading = nil
                        switch outcome {
                        case let .success(list):
                            source.list = list.items
                            source.loadedAt = now
                            source.madeAt = list.fetchedAt.map { Date(timeIntervalSince1970: $0) }.map { min($0, now) } ?? now
                            (source.failures, source.failedAt, source.error, source.pausedAt) = (0, nil, nil, nil)
                            writes.append((key, source))
                        case let .failure(failure):
                            source.failures += 1
                            source.failedAt = now
                            source.error = failure.message
                            if source.failures >= Self.failuresToPause {
                                source.pausedAt = now
                                source.pausedVersion = versions[key]
                            }
                        }
                        committed.statusChanged.append(key)
                    case let .query(id, text, items, cancelled):
                        guard source.query?.id == id else { continue }
                        source.query = nil
                        if cancelled { continue }
                        if let items {
                            source.queryFailures = 0
                            source.answers[text] = Answer(items: items, at: now)
                        } else {
                            source.queryFailures += 1
                            source.answers[text] = Answer(items: CompletionItems([]), at: now)
                            if source.queryFailures >= Self.queryFailuresToRest {
                                source.queryRestUntil = now.addingTimeInterval(Self.queryRest)
                            }
                        }
                        if source.answers.count > Self.maxAnswers,
                            let oldest = source.answers.min(by: { $0.value.at < $1.value.at })?.key
                        {
                            source.answers[oldest] = nil
                        }
                    case let .cache(cached):
                        guard source.cache == .reading else { continue }
                        source.cache = .read
                        guard let cached, source.list == nil else { continue }
                        source.list = cached.items
                        source.loadedAt = Date(timeIntervalSince1970: cached.loadedAt)
                        source.madeAt = Date(timeIntervalSince1970: cached.fetchedAt ?? cached.loadedAt)
                        if let used = cached.lastUsed {
                            source.lastUsed = max(source.lastUsed ?? .distantPast, Date(timeIntervalSince1970: used))
                        }
                        committed.cached.append(key)
                    }
                }
                state.sources[key] = source
            }
        }
        if let folder {
            for (key, source) in writes { Self.write(source, of: key, in: folder) }
        }
        return committed
    }

    struct Plan {
        var load: Bool
        var resumed: Bool
    }

    func plan(
        _ key: CompletionSourceKey, refresh interval: TimeInterval, timeout: TimeInterval, version: String,
        request: CompletionSourceRefresh?, now: Date
    ) -> Plan {
        with(key) { source in
            guard source.cache != .reading else { return Plan(load: false, resumed: false) }
            if let loading = source.loading {
                guard now.timeIntervalSince(loading.since) > timeout + 10 else { return Plan(load: false, resumed: false) }
                source.loading = nil
            }
            var resumed = false
            if let request, request.requested != source.refreshDone,
                source.attemptAt.map({ request.requested > $0 }) ?? true
            {
                source.refreshDone = request.requested
                resumed = source.pausedAt != nil || source.failures > 0
                (source.failures, source.failedAt, source.pausedAt) = (0, nil, nil)
                return Plan(load: true, resumed: resumed)
            }
            if let pausedAt = source.pausedAt {
                guard version != source.pausedVersion || now.timeIntervalSince(pausedAt) >= Self.pause else {
                    return Plan(load: false, resumed: false)
                }
                (source.failures, source.failedAt, source.pausedAt) = (0, nil, nil)
                return Plan(load: true, resumed: true)
            }
            if source.failures > 0, let failedAt = source.failedAt,
                now.timeIntervalSince(failedAt) < Self.backOff[min(source.failures, Self.backOff.count) - 1]
            {
                return Plan(load: false, resumed: false)
            }
            if source.list == nil { return Plan(load: true, resumed: resumed) }
            guard let loadedAt = source.loadedAt, now.timeIntervalSince(loadedAt) >= interval,
                let used = source.lastUsed, now.timeIntervalSince(used) < Self.unusedAfter
            else { return Plan(load: false, resumed: false) }
            return Plan(load: true, resumed: false)
        }
    }

    func startLoad(_ key: CompletionSourceKey, now: Date) -> Int {
        let id = nextID()
        with(key) { source in
            source.loading = (id, now)
            source.attemptAt = now
        }
        return id
    }

    func lastLoadStarted(_ key: CompletionSourceKey) -> Date? {
        state.withLock { $0.sources[key]?.attemptAt }
    }

    func nextDue(_ keys: [(key: CompletionSourceKey, refresh: TimeInterval)], now: Date) -> Date? {
        state.withLock { state in
            keys.compactMap { key, refresh -> Date? in
                guard let source = state.sources[key], source.loading == nil, source.cache != .reading else { return nil }
                if let pausedAt = source.pausedAt { return pausedAt.addingTimeInterval(Self.pause) }
                if source.failures > 0, let failedAt = source.failedAt {
                    return failedAt.addingTimeInterval(Self.backOff[min(source.failures, Self.backOff.count) - 1])
                }
                guard let loadedAt = source.loadedAt, let used = source.lastUsed else { return nil }
                let due = loadedAt.addingTimeInterval(refresh)
                return due.timeIntervalSince(used) < Self.unusedAfter ? due : nil
            }.filter { $0 > now }.min()
        }
    }

    func markUsed(_ key: CompletionSourceKey, now: Date) {
        with(key) { $0.lastUsed = now }
    }

    func list(_ key: CompletionSourceKey) -> (items: CompletionItems, madeAt: Date?)? {
        state.withLock { state in
            state.sources[key].flatMap { source in source.list.map { ($0, source.madeAt) } }
        }
    }

    func answers(_ key: CompletionSourceKey, for text: String, now: Date) -> [(text: String, items: CompletionItems)] {
        state.withLock { state in
            guard let source = state.sources[key] else { return [] }
            return source.answers.filter { text.hasPrefix($0.key) && now.timeIntervalSince($0.value.at) < Self.answerLife }
                .sorted { $0.key.count > $1.key.count }.map { ($0.key, $0.value.items) }
        }
    }

    func queryInFlight(_ key: CompletionSourceKey, timeout: TimeInterval, now: Date) -> String? {
        with(key) { source in
            guard let query = source.query else { return nil }
            guard now.timeIntervalSince(query.since) <= timeout + 2 else {
                query.task?.cancel()
                source.query = nil
                return nil
            }
            return query.text
        }
    }

    func queriesRest(_ key: CompletionSourceKey, now: Date) -> Bool {
        with(key) { source in source.queryRestUntil.map { now < $0 } ?? false }
    }

    func startQuery(_ key: CompletionSourceKey, text: String, now: Date) -> Int {
        let id = nextID()
        with(key) { source in
            source.query?.task?.cancel()
            source.query = (id, text, now, nil)
        }
        return id
    }

    func setQueryTask(_ key: CompletionSourceKey, id: Int, task: Task<Void, Never>) {
        let stale = with(key) { source -> Bool in
            guard source.query?.id == id else { return true }
            source.query?.task = task
            return false
        }
        if stale { task.cancel() }
    }

    func readCache(
        _ key: CompletionSourceKey, in folder: URL, from session: ObjectIdentifier,
        starter: @escaping @Sendable (SessionEvent) -> Void
    ) -> Bool {
        guard
            with(
                key,
                { source -> Bool in
                    guard source.cache == .unread else { return false }
                    source.cache = source.list == nil ? .reading : .read
                    return source.list == nil
                })
        else { return false }
        let url = folder.appendingPathComponent(key.fileName)
        Self.disk.async {
            let cached = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CachedList.self, from: $0) }
            self.deposit(
                key,
                .cache(
                    cached.map {
                        CachedLoad(items: CompletionItems($0.items), fetchedAt: $0.fetchedAt, loadedAt: $0.loadedAt, lastUsed: $0.lastUsed)
                    }), from: session, starter: starter)
        }
        return true
    }

    struct CachedList: Codable {
        var items: [CompletionItem]
        var fetchedAt: Double?
        var loadedAt: Double
        var lastUsed: Double?
    }

    static func staging(for folder: URL) -> URL {
        folder.deletingLastPathComponent().appendingPathComponent(".\(folder.lastPathComponent).staging", isDirectory: true)
    }

    static func write(_ source: Source, of key: CompletionSourceKey, in folder: URL) {
        guard let items = source.list, let loadedAt = source.loadedAt else { return }
        let cached = CachedList(
            items: items.items, fetchedAt: source.madeAt?.timeIntervalSince1970, loadedAt: loadedAt.timeIntervalSince1970,
            lastUsed: source.lastUsed?.timeIntervalSince1970)
        disk.async {
            guard let data = try? JSONEncoder().encode(cached) else { return }
            do {
                #if os(Windows)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                #else
                try FileManager.default.createDirectory(
                    at: folder, withIntermediateDirectories: true,
                    attributes: [.posixPermissions: 0o700])
                #endif
                try Platform.current.files.writePrivate(
                    data, to: folder.appendingPathComponent(key.fileName), stagingIn: staging(for: folder))
            } catch {
                SuggestionsStore.log.error("suggestions: a list couldn't be cached (\(type(of: error)))")
            }
        }
    }

    public func prune(keeping enabled: Set<CompletionSourceKey>, folder: URL?) {
        state.withLock { state in
            for key in state.sources.keys.filter({ !enabled.contains($0) }) {
                state.sources[key]?.query?.task?.cancel()
                state.sources[key] = nil
            }
        }
        guard let folder else { return }
        Self.disk.async {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }
            let kept = Set(enabled.map(\.fileName))
            for name in names where CompletionSourceKey.isCacheFile(name) && !kept.contains(name) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
            let staging = Self.staging(for: folder)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: staging.path)) ?? [] where name.hasSuffix(".tmp") {
                try? FileManager.default.removeItem(at: staging.appendingPathComponent(name))
            }
        }
    }

    static let log = CoreLog(subsystem: "com.allinoneime.inputmethod.AllInOneIME", category: "ime")
}

enum SuggestionsWork {
    @discardableResult
    static func start(_ operation: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        if #available(macOS 15, iOS 18, tvOS 18, watchOS 11, visionOS 2, *) {
            return Task.detached(executorPreference: SuggestionsExecutor.shared, operation: operation)
        }
        return Task.detached(operation: operation)
    }
}

@available(macOS 15, iOS 18, tvOS 18, watchOS 11, visionOS 2, *)
final class SuggestionsExecutor: TaskExecutor {
    static let shared = SuggestionsExecutor()
    private let queue = DispatchQueue(label: "com.allinoneime.inputmethod.suggestions.work", qos: .userInitiated, attributes: .concurrent)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        let executor = asUnownedTaskExecutor()
        queue.async { job.runSynchronously(on: executor) }
    }
}

public final class FileHashes: @unchecked Sendable {
    struct Stamp: Equatable {
        var size: Int
        var seconds: Int
        var nanoseconds: Int
        var inode: UInt64 = 0
        var changedSeconds: Int = 0
        var changedNanoseconds: Int = 0
    }

    private let kept = Locked<[String: (stamp: Stamp, sha: String)]>(initialState: [:])

    public init() {}

    public func sha256(of url: URL) -> String? {
        let path = url.path
        guard let stamp = Self.stamp(path) else { return nil }
        if let had = kept.withLock({ $0[path] }), had.stamp == stamp { return had.sha }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        kept.withLock { $0[path] = (stamp, sha) }
        return sha
    }

    static func stamp(_ path: String) -> Stamp? {
        #if canImport(Darwin)
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Stamp(
            size: Int(info.st_size), seconds: Int(info.st_mtimespec.tv_sec), nanoseconds: Int(info.st_mtimespec.tv_nsec),
            inode: UInt64(info.st_ino), changedSeconds: Int(info.st_ctimespec.tv_sec),
            changedNanoseconds: Int(info.st_ctimespec.tv_nsec))
        #elseif canImport(Glibc) || canImport(Musl)
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return Stamp(
            size: Int(info.st_size), seconds: Int(info.st_mtim.tv_sec), nanoseconds: Int(info.st_mtim.tv_nsec),
            inode: UInt64(info.st_ino), changedSeconds: Int(info.st_ctim.tv_sec),
            changedNanoseconds: Int(info.st_ctim.tv_nsec))
        #else
        let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let attributes = try? FileManager.default.attributesOfItem(atPath: resolved)
        guard let size = (attributes?[.size] as? NSNumber)?.intValue else { return nil }
        let time = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return Stamp(
            size: size, seconds: Int(time.rounded(.down)), nanoseconds: Int((time - time.rounded(.down)) * 1_000_000_000),
            inode: (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0)
        #endif
    }
}
