import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LanguagePackIndex: Decodable, Equatable, Sendable {
    public var schema: Int
    public var generated: String?
    public var packs: [Entry]
    public var authorFiles: [AuthorFile]

    public struct Entry: Decodable, Equatable, Sendable {
        public var id: String
        public var version: String
        public var minAppVersion: String?
        public var url: String
        public var sha256: String
        public var size: Int64
        public var installedSize: Int64?
        public var upstream: String?
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decode(Int.self, forKey: .schema)
        generated = try c.decodeIfPresent(String.self, forKey: .generated)
        packs = try c.decode([Lenient<Entry>].self, forKey: .packs).compactMap(\.entry)
        authorFiles = (try? c.decodeIfPresent([Lenient<AuthorFile>].self, forKey: .authorFiles))?.compactMap(\.entry) ?? []
    }

    private enum CodingKeys: String, CodingKey { case schema, generated, packs, authorFiles }

    private struct Lenient<Listed: Decodable>: Decodable {
        var entry: Listed?
        init(from decoder: Decoder) throws { entry = try? Listed(from: decoder) }
    }
}

public struct LanguagePackLibrary: Sendable {
    public static let indexName = "packs.json"
    public static let defaultBaseURL = URL(string: "https://languages.allinoneime.com/")!
    public static let publicKey = Data(base64Encoded: "MYnQfpeOxhKUAowyQUmJU0RgCZe5/tA8oFc2YszlGQ8=")!
    public static let schema = 1
    public static let maxIndexBytes = 1 << 20
    public static let maxInstalledBytes: Int64 = 2 << 30

    public var baseURL: URL
    public var publicKey: Data
    public var configuration: URLSessionConfiguration
    public var appVersion: String
    public var store: LanguagePackStore
    public var allowsLocalHTTP: Bool
    public var unpacker: Unpacker?

    public typealias Unpacker = @Sendable (_ archive: URL, _ folder: URL, _ isStopped: @Sendable () -> Bool) throws -> Void

    public init(
        baseURL: URL = LanguagePackLibrary.defaultBaseURL, publicKey: Data = LanguagePackLibrary.publicKey,
        configuration: URLSessionConfiguration? = nil, appVersion: String = AppVersion.string,
        store: LanguagePackStore = LanguagePackStore(), allowsLocalHTTP: Bool = false
    ) {
        self.baseURL = baseURL.absoluteString.hasSuffix("/") ? baseURL : URL(string: baseURL.absoluteString + "/")!
        self.publicKey = publicKey
        self.configuration = configuration ?? Self.makeConfiguration()
        self.appVersion = appVersion
        self.store = store
        self.allowsLocalHTTP = allowsLocalHTTP
    }

    static func makeConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 3600
        return configuration
    }

    var signedIndex: SignedIndex<LanguagePackIndex> {
        SignedIndex(
            name: Self.indexName, schema: Self.schema, baseURL: baseURL, configuration: configuration,
            allowsLocalHTTP: allowsLocalHTTP)
    }

    public func fetchIndex() async throws -> LanguagePackIndex {
        try await signedIndex.fetch(publicKey: publicKey)
    }

    public static func verify(index data: Data, signature: Data, publicKey: Data) throws -> LanguagePackIndex {
        try SignedIndex.verify(data, signature: signature, publicKey: publicKey, schema: schema)
    }

    public func newest(_ pack: LanguagePack, in index: LanguagePackIndex) -> LanguagePackIndex.Entry? {
        index.packs
            .filter { $0.id == pack.id && ($0.minAppVersion.map { SemVer.compare(appVersion, $0) >= 0 } ?? true) }
            .max { SemVer.compare($0.version, $1.version) < 0 }
    }

    @discardableResult
    public func install(_ pack: LanguagePack, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> LanguagePackRecord
    {
        let choice = try choose(pack, in: try await fetchIndex())
        return try await install(choice.entry, pack: pack, progress: progress)
    }

    func choose(_ pack: LanguagePack, in index: LanguagePackIndex) throws -> (entry: LanguagePackIndex.Entry, isUpgrade: Bool) {
        guard let entry = newest(pack, in: index) else { throw LanguagePackError.notOffered(pack.id) }
        guard let installed = store.installed(pack) else { return (entry, false) }
        let order = SemVer.compare(entry.version, installed.version)
        guard order > 0 || (order == 0 && store.lacksOwnFiles(pack)) else { throw LanguagePackError.noNewerVersion(pack.id) }
        return (entry, order > 0)
    }

    @discardableResult
    public func install(
        _ entry: LanguagePackIndex.Entry, pack: LanguagePack, replacing installed: LanguagePackRecord? = nil,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> LanguagePackRecord {
        let prepared = try await prepare(entry, pack: pack, progress: progress)
        defer { prepared.discard() }
        try Self.stopIfCancelled()
        if installed != nil, store.installed(pack) == nil { throw LanguagePackError.removed(pack.id) }
        return try store.finish(pack, temporary: prepared.folder, record: prepared.record, replacingOnly: installed != nil)
    }

    func prepare(
        _ entry: LanguagePackIndex.Entry, pack: LanguagePack,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> PreparedLanguagePack {
        guard entry.id == pack.id else { throw LanguagePackError.invalidEntry(entry.id) }
        let url = try signedIndex.fileURL(of: entry)
        let fm = FileManager.default
        try fm.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let work = store.directory.appendingPathComponent(".\(pack.id).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: false)
            return try await prepare(entry, from: url, pack: pack, in: work, progress: progress)
        } catch {
            try? fm.removeItem(at: work)
            throw error
        }
    }

    private func prepare(
        _ entry: LanguagePackIndex.Entry, from url: URL, pack: LanguagePack, in work: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PreparedLanguagePack {
        let fm = FileManager.default
        let archive = work.appendingPathComponent("pack.tar.xz")
        try await DownloadSources(listed: url).download(
            to: archive, expectedSize: entry.size, configuration: configuration, allowsLocalHTTP: allowsLocalHTTP,
            check: { guard $0 == entry.sha256.lowercased() else { throw LanguagePackError.hashMismatch } },
            progress: progress)
        try Self.stopIfCancelled()

        let unpacked = work.appendingPathComponent("data", isDirectory: true)
        try fm.createDirectory(at: unpacked, withIntermediateDirectories: false)
        try await Self.unpackUnlessCancelled(archive, into: unpacked, with: unpacker)
        try? fm.removeItem(at: archive)
        try Self.stopIfCancelled()
        let size = LanguagePackStore.sizeOfFolder(unpacked)
        guard size <= Self.maxInstalledBytes else { throw LanguagePackError.invalidContent("too large unpacked") }
        let manifest = try? JSONDecoder().decode(
            LanguagePackManifest.self, from: Data(contentsOf: unpacked.appendingPathComponent("pack.json")))
        guard manifest?.version == entry.version else { throw LanguagePackError.invalidContent("pack.json doesn't match the index") }
        try LanguagePackStore.validate(unpacked, pack: pack)
        try pack.readTables(in: unpacked)
        let record = LanguagePackRecord(id: pack.id, version: entry.version, source: .library, sha256: entry.sha256.lowercased())
        return PreparedLanguagePack(entry: entry, work: work, folder: unpacked, record: record, unpackedSize: size)
    }

    static func stopIfCancelled() throws {
        if Task.isCancelled { throw LanguagePackError.cancelled }
    }

    static func isLocal(_ url: URL) -> Bool { ["127.0.0.1", "localhost", "::1"].contains(url.host ?? "") }

    static let unpackTimeout: TimeInterval = 300

    static func unpack(
        _ archive: URL, into folder: URL, processes: any ProcessLauncher = Platform.current.processes,
        cancellation: ProcessOutput.Cancellation? = nil
    ) throws {
        let timeout =
            processes.environment["ALLINONEIME_TAR_TIMEOUT"].flatMap(TimeInterval.init).flatMap { $0 > 0 ? $0 : nil }
            ?? unpackTimeout
        let tar = try ProcessOutput.gather(
            systemTar,
            [
                "-x", "-J", "-f", archive.path, "-C", folder.path, "--no-same-owner",
                "--no-xattrs", "--no-mac-metadata", "--no-acls", "--no-fflags",
            ],
            timeout: timeout, processes: processes, cancellation: cancellation)
        guard !tar.timedOut else {
            throw LanguagePackError.unpack(
                ProcessOutput.TimedOut(program: systemTar.lastPathComponent, seconds: timeout).localizedDescription)
        }
        guard tar.result.status == 0 else {
            throw LanguagePackError.unpack(
                String(decoding: tar.result.errors, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    static func unpackUnlessCancelled(_ archive: URL, into folder: URL, with unpacker: Unpacker? = nil) async throws {
        let processes = Platform.current.processes
        let cancellation = ProcessOutput.Cancellation()
        let stopped = Locked(initialState: false)
        let unpacked: Result<Void, Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Thread.detachNewThread {
                    continuation.resume(
                        returning: Result {
                            if let unpacker { return try unpacker(archive, folder) { stopped.withLock { $0 } } }
                            try unpack(archive, into: folder, processes: processes, cancellation: cancellation)
                        })
                }
            }
        } onCancel: {
            stopped.withLock { $0 = true }
            cancellation.cancel()
        }
        try stopIfCancelled()
        try unpacked.get()
    }

    static var systemTar: URL {
        #if os(Windows)
        let root = ProcessInfo.processInfo.environment.first { $0.key.uppercased() == "SYSTEMROOT" }?.value ?? #"C:\Windows"#
        return URL(fileURLWithPath: root, isDirectory: true).appendingPathComponent("System32/tar.exe")
        #else
        return URL(fileURLWithPath: "/usr/bin/tar")
        #endif
    }
}

extension LanguagePackStore {
    static func sizeOfFolder(_ folder: URL) -> Int64 {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker { total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        return total
    }
}

enum DownloadSize: Sendable, Equatable {
    case exactly(Int64)
    case upTo(Int64)

    var limit: Int64 {
        switch self {
        case let .exactly(bytes), let .upTo(bytes): return bytes
        }
    }

    var mismatch: LanguagePackError {
        switch self {
        case .exactly: return .hashMismatch
        case .upTo: return .invalidContent("the download was cut short")
        }
    }
}

final class Download: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let file: FileHandle
    private let size: DownloadSize
    private var expectedSize: Int64
    private let allowsLocalHTTP: Bool
    private let allowsRedirect: (@Sendable (URL) -> Bool)?
    private let progress: @Sendable (Double) -> Void
    private var hasher = SHA256()
    private var received: Int64 = 0
    private var failure: Error?
    private var completed = false
    private var continuation: CheckedContinuation<String, Error>?
    private var lastReported = -1.0

    private init(
        file: FileHandle, size: DownloadSize, allowsLocalHTTP: Bool, allowsRedirect: (@Sendable (URL) -> Bool)?,
        progress: @escaping @Sendable (Double) -> Void
    ) {
        self.file = file
        self.size = size
        self.expectedSize = size.limit
        self.allowsLocalHTTP = allowsLocalHTTP
        self.allowsRedirect = allowsRedirect
        self.progress = progress
    }

    static func run(
        _ url: URL, to destination: URL, size: DownloadSize, configuration: URLSessionConfiguration,
        allowsLocalHTTP: Bool, allowsRedirect: (@Sendable (URL) -> Bool)? = nil, pace: DownloadPace? = nil,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> String {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil),
            let file = try? FileHandle(forWritingTo: destination)
        else { throw LanguagePackError.unpack("can't write the download") }
        defer { try? file.close() }
        let download = Download(
            file: file, size: size, allowsLocalHTTP: allowsLocalHTTP,
            allowsRedirect: allowsRedirect, progress: progress)
        let session = URLSession(configuration: configuration, delegate: download, delegateQueue: nil)
        #if canImport(Darwin)
        defer { session.invalidateAndCancel() }
        #else
        defer { session.finishTasksAndInvalidate() }
        #endif
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let task = session.dataTask(with: request)
        let watch = pace.map { pace in Task { await download.keep(pace, task, of: session) } }
        defer { watch?.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                download.lock.withLock { download.continuation = continuation }
                if Task.isCancelled { download.fail(LanguagePackError.cancelled, task, of: session) } else { task.resume() }
            }
        } onCancel: {
            DispatchQueue.global().async { download.fail(LanguagePackError.cancelled, task, of: session) }
        }
    }

    private func keep(_ pace: DownloadPace, _ task: URLSessionTask, of session: URLSession) async {
        let first = min(pace.firstBytes, pace.window)
        var (before, wait, wanted, restOfWindow) = (Int64(0), first, Int64(1), pace.window - first)
        while (try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))) != nil {
            let now = lock.withLock { received }
            guard now - before >= wanted else {
                return fail(DownloadTooSlow(received: now), task, of: session)
            }
            if restOfWindow <= 0 { before = now }
            (wait, wanted, restOfWindow) = (restOfWindow > 0 ? restOfWindow : pace.window, pace.bytesPerWindow, 0)
        }
    }

    private func fail(_ error: Error, _ task: URLSessionTask, of session: URLSession) {
        lock.withLock { if failure == nil { failure = error } }
        stop(task, of: session)
        finish(nil)
    }

    private func stop(_ task: URLSessionTask, of session: URLSession) {
        #if canImport(Darwin)
        task.cancel()
        #else
        task.cancel(on: session.delegateQueue) { [self] in lock.withLock { completed } }
        #endif
    }

    private func finish(_ error: Error?) {
        let (continuation, result): (CheckedContinuation<String, Error>?, Result<String, Error>) = lock.withLock {
            let pending = self.continuation
            self.continuation = nil
            if let failure { return (pending, .failure(failure)) }
            if let error { return (pending, .failure(error)) }
            if received != expectedSize { return (pending, .failure(size.mismatch)) }
            return (pending, .success(hasher.finalize().map { String(format: "%02x", $0) }.joined()))
        }
        continuation?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let refusal = refusal(of: response, file: dataTask.originalRequest?.url?.lastPathComponent ?? "") else {
            return completionHandler(.allow)
        }
        lock.withLock { if failure == nil { failure = refusal } }
        #if canImport(Darwin)
        completionHandler(.cancel)
        #else
        stop(dataTask, of: session)
        completionHandler(.allow)
        #endif
    }

    private func refusal(of response: URLResponse, file: String) -> LanguagePackError? {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return .http(status: status, file: file) }
        guard case let .upTo(limit) = size else { return nil }
        let announced = response.expectedContentLength
        guard announced > 0, announced <= limit else { return .invalidContent("\(file) has an unexpected size") }
        lock.withLock { expectedSize = announced }
        return nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let share: Double? = lock.withLock {
            guard failure == nil else { return nil }
            received += Int64(data.count)
            guard received <= expectedSize else {
                failure = LanguagePackError.tooLarge(dataTask.originalRequest?.url?.lastPathComponent ?? "the download")
                return nil
            }
            hasher.update(data: data)
            do { try file.write(contentsOf: data) } catch { failure = LanguagePackError.unpack("can't write the download") }
            let share = Double(received) / Double(expectedSize)
            guard share - lastReported >= 0.01 || share >= 1 else { return nil }
            lastReported = share
            return share
        }
        if let share { progress(share) } else if lock.withLock({ failure != nil }) { stop(dataTask, of: session) }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let url = request.url
        let ok =
            allowsRedirect.map { allows in url.map(allows) ?? false }
            ?? (url?.scheme?.lowercased() == "https" || (allowsLocalHTTP && url.map(LanguagePackLibrary.isLocal) == true))
        if !ok { lock.withLock { failure = LanguagePackError.unreachable(url?.absoluteString ?? "") } }
        completionHandler(ok ? request : nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.withLock { completed = true }
        finish(error.map { _ in LanguagePackError.unreachable(task.originalRequest?.url?.host ?? "the download server") })
    }
}
