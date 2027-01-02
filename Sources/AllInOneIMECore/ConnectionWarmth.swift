import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public final class ConnectionWarmth: Sendable {
    public static let idle: TimeInterval = 90
    static let timeout: TimeInterval = 10

    private let sent = Locked<[String: TimeInterval]>(initialState: [:])
    private let now: @Sendable () -> TimeInterval
    let succeeded: WarmOrigins
    private let prepared: @Sendable (URLRequest) -> Void

    public convenience init(
        succeeded: WarmOrigins = WarmOrigins(file: nil),
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.init(succeeded: succeeded, now: now, prepared: { _ in })
    }

    init(succeeded: WarmOrigins, now: @escaping @Sendable () -> TimeInterval, prepared: @escaping @Sendable (URLRequest) -> Void) {
        self.succeeded = succeeded
        self.now = now
        self.prepared = prepared
    }

    func sending(to url: URL?) {
        guard let origin = url.flatMap(Self.origin) else { return }
        let time = now()
        sent.withLock { $0[origin] = time }
    }

    func answered(_ url: URL?) {
        guard let url, let head = Self.headURL(url), let origin = Self.origin(head) else { return }
        succeeded.remember(origin)
    }

    func due(_ url: URL) -> Bool {
        guard let origin = Self.headURL(url).flatMap(Self.origin), succeeded.knows(origin) else { return false }
        let time = now()
        return sent.withLock { sent in
            if let last = sent[origin], time - last < Self.idle { return false }
            sent[origin] = time
            return true
        }
    }

    func ready(_ url: URL) -> URL? {
        guard let head = Self.headURL(url), let origin = Self.origin(head), succeeded.knows(origin) else { return nil }
        let time = now()
        return sent.withLock { sent in sent[origin].map { time - $0 >= Self.idle } ?? true } ? head : nil
    }

    func prepare(_ url: URL, session: URLSession) -> WarmHead? {
        guard let head = Self.headURL(url) else { return nil }
        var request = URLRequest(url: head, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: Self.timeout)
        request.httpMethod = "HEAD"
        request.httpShouldHandleCookies = false
        let ready = WarmHead(
            url: head,
            request: HTTPStream.prepare(
                request, session: session, redirect: { _ in nil },
                refusesAuthentication: true), warmth: self)
        prepared(request)
        return ready
    }

    static func headURL(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), isBuiltIn(host, port: url.port) else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = "/"
        return parts.url
    }

    static let builtInHosts: Set<String> = Set(
        [Provider.anthropic, .gemini, .openai].compactMap { provider in
            ProviderSettings.defaults(for: provider).baseURL.flatMap { URL(string: $0)?.host?.lowercased() }
        })

    static func isBuiltIn(_ host: String, port: Int?) -> Bool {
        guard port == nil || port == 443, host != HostedService.host else { return false }
        if builtInHosts.contains(host) { return true }
        let prefix = "bedrock-runtime.", suffix = ".amazonaws.com"
        guard host.hasPrefix(prefix), host.hasSuffix(suffix), host.count > prefix.count + suffix.count else { return false }
        let region = host.dropFirst(prefix.count).dropLast(suffix.count)
        return (try? BedrockClient.origin(region: String(region)))?.host == host
    }

    static func isDefault(_ base: String, for provider: Provider) -> Bool {
        func address(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(),
                url.user == nil, url.password == nil, url.query == nil, url.fragment == nil, url.port == nil || url.port == 443
            else { return nil }
            return "\(scheme)://\(host)\(url.path)"
        }
        guard let own = ProviderSettings.defaults(for: provider).baseURL.flatMap(address) else { return false }
        return address(base) == own
    }

    static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }
}

public final class WarmOrigins: Sendable {
    public static let shared = WarmOrigins(file: CorePaths.cacheDir.appendingPathComponent("warm-origins.json"))

    public static let kept: TimeInterval = 30 * 24 * 3600
    static let rewrite: TimeInterval = 24 * 3600

    let file: URL?
    private let today: @Sendable () -> Date
    private let origins = Locked<[String: Date]?>(initialState: nil)
    private let writing = Locked<Void>(initialState: ())

    public init(file: URL?, today: @escaping @Sendable () -> Date = { Date() }) {
        self.file = file
        self.today = today
    }

    func knows(_ origin: String) -> Bool {
        let now = today()
        return origins.withLock { origins in
            let known = origins ?? Self.read(file)
            origins = known
            return known[origin].map { now.timeIntervalSince($0) < Self.kept } ?? false
        }
    }

    func latest(where matching: (String) -> Bool) -> String? {
        let now = today()
        return origins.withLock { origins in
            let known = origins ?? Self.read(file)
            origins = known
            return known.filter { matching($0.key) && now.timeIntervalSince($0.value) < Self.kept }.max { $0.value < $1.value }?.key
        }
    }

    func remember(_ origin: String) {
        let now = today()
        let due = origins.withLock { origins in
            var known = origins ?? Self.read(file)
            let last = known[origin]
            known[origin] = now
            origins = known.filter { now.timeIntervalSince($0.value) < Self.kept }
            return last.map { now.timeIntervalSince($0) >= Self.rewrite } ?? true
        }
        guard due, let file else { return }
        writing.withLock { _ in
            guard let known = origins.withLock({ $0 }) else { return }
            Self.write(known, to: file)
        }
    }

    private static func write(_ known: [String: Date], to file: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(known) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Platform.current.files.writePrivate(data, to: file)
    }

    private static func read(_ file: URL?) -> [String: Date] {
        guard let file, let data = try? Data(contentsOf: file) else { return [:] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([String: Date].self, from: data)) ?? [:]
    }
}

public final class WarmHead: Sendable {
    let url: URL
    private let request: HTTPStream.Prepared
    private let warmth: ConnectionWarmth

    init(url: URL, request: HTTPStream.Prepared, warmth: ConnectionWarmth) {
        self.url = url
        self.request = request
        self.warmth = warmth
    }

    @discardableResult
    public func start() -> Bool {
        guard warmth.due(url) else { return false }
        request.start()
        let request = request
        Task.detached(priority: .utility) {
            guard let (body, _) = try? await request.response() else { return }
            do { for try await _ in body {} } catch {}
        }
        return true
    }
}

public struct WarmTarget: Equatable, Sendable {
    public let provider: Provider
    let address: String?
}

extension Converter {
    public static func warmTarget(_ provider: Provider, config: Config) -> WarmTarget? {
        switch provider {
        case .anthropic, .gemini, .openai:
            let base = (config.settings(for: provider).baseURL ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            guard ConnectionWarmth.isDefault(base, for: provider), let url = URL(string: base), ConnectionWarmth.headURL(url) != nil
            else { return nil }
            return WarmTarget(provider: provider, address: base)
        case .bedrock:
            let region = config.region?.trimmingCharacters(in: .whitespaces)
            return WarmTarget(provider: .bedrock, address: region?.isEmpty == false ? region : nil)
        case .hosted, .apple:
            return nil
        }
    }

    public func warmHead(for target: WarmTarget) -> WarmHead? {
        let warmth = client.bedrock.warmth
        let head: URL?
        if target.provider == .bedrock {
            let named = target.address.flatMap { try? BedrockClient.origin(region: $0) }
            let last = warmth.succeeded.latest { origin in
                URL(string: origin).flatMap { $0.host }.map { $0.hasPrefix("bedrock-runtime.") } ?? false
            }
            head = (named ?? last.flatMap(URL.init(string:))).flatMap(warmth.ready)
        } else {
            head = target.address.flatMap(URL.init(string:)).flatMap(warmth.ready)
        }
        return head.flatMap { warmth.prepare($0, session: client.session) }
    }
}
