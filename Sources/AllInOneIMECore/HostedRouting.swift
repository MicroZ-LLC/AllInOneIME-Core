import AllInOneIMEText
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum HostedCall: Sendable {
    case chat
    case complete
    case me
    case login

    init(_ path: HostedService.Path) {
        self = path == .chat ? .chat : .complete
    }

    var path: String {
        switch self {
        case .chat: return HostedService.Path.chat.rawValue
        case .complete: return HostedService.Path.complete.rawValue
        case .me: return "/me"
        case .login: return "/login"
        }
    }

    var delay: TimeInterval? { self == .chat || self == .me ? HostedRouting.delay : nil }
    var grace: TimeInterval { self == .complete ? 1.5 : HostedRouting.delay }
    var isMarked: Bool { self != .login }

    func sendsAgain(after error: any Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        switch code {
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return true
        case .cancelled, .badURL, .unsupportedURL, .userAuthenticationRequired: return false
        default: return self != .login
        }
    }
}

struct HostedTransport: Sendable {
    typealias Send = @Sendable (_ request: URLRequest, _ session: URLSession, _ onNewConnection: Bool) async throws -> HTTPStream.Answer

    var send: Send = live()
    var sleep: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    var uptime: @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }

    static func live(
        makeSession: @escaping @Sendable (URLSessionConfiguration) -> URLSession = { URLSession(configuration: $0) }
    ) -> Send {
        { request, session, onNewConnection in
            #if canImport(Darwin)
            guard onNewConnection else { return try await HTTPStream.unredirected(request, session: session) }
            let own = makeSession(session.configuration)
            let prepared = HTTPStream.prepare(request, session: own, redirect: { _ in nil })
            prepared.start()
            own.finishTasksAndInvalidate()
            return try await prepared.response()
            #else
            return try await HTTPStream.unredirected(request, session: session)
            #endif
        }
    }
}

final class HostedRouting: Sendable {
    static let shared = HostedRouting(list: .shared)
    static let delay: TimeInterval = 5
    static let preferredFor: TimeInterval = 600

    let list: HostedRouteList
    let transport: HostedTransport
    private let preferred = Locked<(origin: String, since: TimeInterval)?>(initialState: nil)

    init(list: HostedRouteList = HostedRouteList(file: nil, fetch: nil), transport: HostedTransport = HostedTransport()) {
        self.list = list
        self.transport = transport
    }

    static func serving(_ session: URLSession) -> HostedRouting {
        session === URLSession.shared ? .shared : HostedRouting()
    }

    func opener(_ call: HostedCall, baseURL: String?) -> HTTPStream.Open {
        guard ProviderSettings.comparable(baseURL) == ProviderSettings.comparable(HostedService.baseURL) else {
            return HTTPStream.unredirected
        }
        return { [self] request, session in
            let routes = list.current
            list.refreshIfDue()
            return try await HostedRace(call, request: request, session: session, routes: routes, routing: self).answer()
        }
    }

    func first(of routes: HostedRoutes) -> String {
        let now = transport.uptime()
        let origin = preferred.withLock { preferred in
            if let kept = preferred, now - kept.since >= Self.preferredFor { preferred = nil }
            return preferred?.origin
        }
        return origin.flatMap { routes.origins.contains($0) ? $0 : nil } ?? routes.origins.first ?? HostedService.baseURL
    }

    func prefer(_ origin: String) {
        let now = transport.uptime()
        preferred.withLock { $0 = (origin, now) }
    }
}
