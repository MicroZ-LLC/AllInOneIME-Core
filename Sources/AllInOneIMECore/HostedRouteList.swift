import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class HostedRouteList: Sendable {
    typealias Fetch = @Sendable (URLRequest) async throws -> (HTTPStream.Body, URLResponse)

    static let shared = HostedRouteList(file: CorePaths.cacheDir.appendingPathComponent("cloud-routes.json"), fetch: live())

    static let address = "https://allinoneime.com/cloud-routes.json"
    static let kept: TimeInterval = 7 * 24 * 3600
    static let interval: TimeInterval = 6 * 3600
    static let retryInterval: TimeInterval = 15 * 60
    static let maxSignatureBytes = 4096

    private struct Record: Codable {
        var list: Data?
        var signature: Data?
        var read: Date?
        var failed: Date?
    }

    private struct State {
        var record: Record?
        var routes: HostedRoutes?
        var fetching = false
    }

    private let file: URL?
    private let publicKey: Data
    private let today: @Sendable () -> Date
    private let fetch: Fetch?
    private let state = Locked(initialState: State())

    init(
        file: URL?, publicKey: Data = LanguagePackLibrary.publicKey, today: @escaping @Sendable () -> Date = { Date() }, fetch: Fetch?
    ) {
        self.file = file
        self.publicKey = publicKey
        self.today = today
        self.fetch = fetch
    }

    var current: HostedRoutes {
        let now = today()
        return state.withLock { state in
            let record = load(&state, now: now)
            guard let routes = state.routes, let read = record.read, now.timeIntervalSince(read) < Self.kept else { return .builtIn }
            return routes
        }
    }

    @discardableResult
    func refreshIfDue() -> Task<Void, Never>? {
        guard let fetch else { return nil }
        let now = today()
        let due = state.withLock { state in
            let record = load(&state, now: now)
            guard !state.fetching, !Self.isRecent(record.read, within: Self.interval, now: now),
                !Self.isRecent(record.failed, within: Self.retryInterval, now: now)
            else { return false }
            state.fetching = true
            return true
        }
        guard due else { return nil }
        return Task.detached(priority: .utility) { [self] in
            let found = try? await download(fetch)
            finish(found)
        }
    }

    private func download(_ fetch: Fetch) async throws -> (list: Data, signature: Data, routes: HostedRoutes) {
        let list = try await Self.get(Self.address, limit: HostedRoutes.maxBytes, fetch)
        let signature = try await Self.get(Self.address + ".sig", limit: Self.maxSignatureBytes, fetch)
        guard let routes = verified(list, signature: signature) else { throw LanguagePackError.malformedIndex }
        return (list, signature, routes)
    }

    private func verified(_ list: Data, signature: Data) -> HostedRoutes? {
        guard (try? PluginLibrary.checkSignature(list, signature: signature, publicKey: publicKey)) != nil else { return nil }
        return HostedRoutes(json: list)
    }

    private func finish(_ found: (list: Data, signature: Data, routes: HostedRoutes)?) {
        let now = today()
        let record = state.withLock { state in
            var record = load(&state, now: now)
            if let found {
                record = Record(list: found.list, signature: found.signature, read: now)
                state.routes = found.routes
            } else {
                record.failed = now
            }
            state.record = record
            return record
        }
        write(record)
        state.withLock { $0.fetching = false }
    }

    private func load(_ state: inout State, now: Date) -> Record {
        var record = state.record ?? stored()
        if state.record == nil {
            state.routes = record.list.flatMap { list in record.signature.flatMap { verified(list, signature: $0) } }
            if state.routes == nil { (record.list, record.signature, record.read) = (nil, nil, nil) }
        }
        if let read = record.read, read > now { record.read = now.addingTimeInterval(-Self.interval) }
        state.record = record
        return record
    }

    private func stored() -> Record {
        guard let file, let data = try? Data(contentsOf: file) else { return Record() }
        return (try? JSONDecoder().decode(Record.self, from: data)) ?? Record()
    }

    private func write(_ record: Record) {
        guard let file, let data = try? JSONEncoder().encode(record) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Platform.current.files.writePrivate(data, to: file)
    }

    private static func isRecent(_ date: Date?, within interval: TimeInterval, now: Date) -> Bool {
        guard let since = date.map(now.timeIntervalSince) else { return false }
        return since >= 0 && since < interval
    }

    private static func get(_ address: String, limit: Int, _ fetch: Fetch) async throws -> Data {
        guard let url = URL(string: address) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue("AllInOneIME", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        let (body, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        guard let data = try await body.data(upTo: limit) else { throw URLError(.dataLengthExceedsMaximum) }
        return data
    }

    static func live(_ configuration: URLSessionConfiguration = configuration()) -> Fetch {
        { request in
            let session = URLSession(configuration: configuration)
            defer { session.finishTasksAndInvalidate() }
            return try await HTTPStream.bytes(for: request, session: session, redirect: { _ in nil }, refusesAuthentication: true)
        }
    }

    static func configuration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForResource = 60
        return configuration
    }
}
