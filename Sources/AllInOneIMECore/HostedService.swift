import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum HostedService {
    public static let baseURL = "https://nijsd6m4tyals3k4odja2fj7be0vmvhm.lambda-url.us-west-2.on.aws"
    public static let host: String? = URL(string: baseURL)?.host?.lowercased()
    public static let authDomain = "allinoneime-c5d745.auth.us-west-2.amazoncognito.com"
    public static let clientId = "7iesei7paeg1gur2sfu74q8omd"
    public static let googleEnabled = false
    public static let paymentLink = "https://buy.stripe.com/8x29AU1bY3nd2Ig1aTdEs00"
    public static let portalLink = "https://billing.stripe.com/p/login/8x29AU1bY3nd2Ig1aTdEs00"

    public enum Path: String, Sendable {
        case chat = "/chat"
        case complete = "/complete"
    }

    public static var isConfigured: Bool { !baseURL.isEmpty && !authDomain.isEmpty && !clientId.isEmpty }

    public static let callbackScheme = "allinoneime"
    public static let redirectURI = "allinoneime://auth"

    public static func checkoutURL(sub: String, email: String?, link: String = paymentLink) -> URL? {
        guard var components = URLComponents(string: link), !link.isEmpty else { return nil }
        components.queryItems =
            [URLQueryItem(name: "client_reference_id", value: sub)]
            + (email.map { [URLQueryItem(name: "prefilled_email", value: $0)] } ?? [])
        return components.url
    }

    static func send(
        _ request: URLRequest, session: URLSession, open: HTTPStream.Open = HTTPStream.unredirected
    ) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await open(request, session)
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        return (data, response)
    }
}

public struct HostedSignIn: Sendable {
    public enum Method: Sendable {
        case email
        case google
    }

    public let domain: String
    public let clientId: String
    public let verifier: String
    public let state: String

    public init(domain: String = HostedService.authDomain, clientId: String = HostedService.clientId) {
        self.domain = domain
        self.clientId = clientId
        verifier = Self.random(32)
        state = Self.random(16)
    }

    public func authorizationURL(_ method: Method) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = domain
        components.path = "/oauth2/authorize"
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        components.queryItems =
            [
                .init(name: "client_id", value: clientId),
                .init(name: "redirect_uri", value: HostedService.redirectURI),
                .init(name: "response_type", value: "code"),
                .init(name: "scope", value: "openid email"),
                .init(name: "code_challenge", value: challenge),
                .init(name: "code_challenge_method", value: "S256"),
                .init(name: "state", value: state),
            ] + (method == .google ? [.init(name: "identity_provider", value: "Google")] : [])
        return components.url!
    }

    public func code(from callback: URL) -> String? {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { return nil }
        return items.first { $0.name == "code" }?.value
    }

    public func idToken(for code: String, session: URLSession = .shared) async throws -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = domain
        components.path = "/oauth2/token"
        var request = URLRequest(url: components.url!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [
            .init(name: "grant_type", value: "authorization_code"), .init(name: "client_id", value: clientId),
            .init(name: "code", value: code), .init(name: "code_verifier", value: verifier),
            .init(name: "redirect_uri", value: HostedService.redirectURI),
        ]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)
        let (data, response) = try await HostedService.send(request, session: session)
        let object = try? OutsideJSON.object(with: data) as? [String: Any]
        guard (response as? HTTPURLResponse)?.statusCode == 200, let token = object?["id_token"] as? String else {
            throw ProviderError.http(
                provider: .hosted, status: (response as? HTTPURLResponse)?.statusCode ?? 0,
                type: object?["error"] as? String, message: object?["error_description"] as? String ?? "Sign-in failed")
        }
        return token
    }

    static func random(_ bytes: Int) -> String {
        Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }).base64URL
    }
}

public struct HostedAccount: Codable, Equatable, Sendable {
    public var email: String?
    public var freeLimit: Int
    public var freeRemaining: Int
    public var credits: Int
    public var plan: String
    public var sub: String?
    public var autocompleteLimit: Int?
    public var autocompleteRemaining: Int?

    public var isSubscribed: Bool { plan == "plus" }

    public static func signIn(
        idToken: String, baseURL: String = HostedService.baseURL,
        session: URLSession = .shared
    ) async throws -> HostedAccount {
        try await signIn(idToken: idToken, baseURL: baseURL, session: session, routing: .serving(session))
    }

    static func signIn(idToken: String, baseURL: String, session: URLSession, routing: HostedRouting) async throws -> HostedAccount {
        let body = try JSONSerialization.data(withJSONObject: ["idToken": idToken])
        let object = try await call(
            "/login", method: "POST", body: body, carrying: idToken, token: nil, baseURL: baseURL,
            session: session, open: routing.opener(.login, baseURL: baseURL))
        guard let token = object["token"] as? String else { throw ProviderError.invalidResponse(.hosted, "no token") }
        let account = try account(object, token: token)
        try Task.checkCancellation()
        try tokenLock.withLock { try APIKeys.save(token, for: .hosted) }
        return account
    }

    public static func current(baseURL: String = HostedService.baseURL, session: URLSession = .shared) async throws -> HostedAccount? {
        try await current(baseURL: baseURL, session: session, routing: .serving(session))
    }

    static func current(baseURL: String, session: URLSession, routing: HostedRouting) async throws -> HostedAccount? {
        guard let token = APIKeys.keychainKey(.hosted) else { return nil }
        do {
            return try account(
                try await call(
                    "/me", method: "GET", body: nil, token: token, baseURL: baseURL, session: session,
                    open: routing.opener(.me, baseURL: baseURL)), token: token)
        } catch ProviderError.signedOut {
            let signedInAgain = tokenLock.withLock {
                let stored = APIKeys.keychainKey(.hosted)
                guard stored == token else { return stored != nil }
                try? APIKeys.remove(.hosted)
                return false
            }
            return signedInAgain ? try await current(baseURL: baseURL, session: session, routing: routing) : nil
        }
    }

    public static func signOut() throws { try tokenLock.withLock { try APIKeys.remove(.hosted) } }

    private static let tokenLock = NSLock()

    static func account(_ object: [String: Any], token: String) throws -> HostedAccount {
        let data = try JSONSerialization.data(withJSONObject: object)
        var account = try JSONDecoder().decode(HostedAccount.self, from: data)
        account.sub = sessionSubject(token)
        return account
    }

    static func sessionSubject(_ token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count == 3, let data = Data(base64URL: String(parts[1])),
            let object = try? OutsideJSON.object(with: data) as? [String: Any]
        else { return nil }
        return object["sub"] as? String
    }

    static func call(
        _ path: String, method: String, body: Data?, carrying credential: String? = nil, token: String?,
        baseURL: String, session: URLSession, open: HTTPStream.Open = HTTPStream.unredirected
    ) async throws -> [String: Any] {
        let base = baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let url = URL(string: base + path), url.host != nil else { throw ProviderError.invalidBaseURL(baseURL) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await HostedService.send(request, session: session, open: open)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let object = try? OutsideJSON.object(with: data) as? [String: Any] else {
            let raw = [token, credential].reduce(Array(data)) { HTTPProviders.hiding($1, in: $0) }
            let error = CredentialMask.$capsLater.withValue(true) {
                HTTPProviders.httpError(provider: .hosted, status: status, body: raw)
            }
            throw CredentialMask(token, credential).hiding(error)
        }
        return object
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL: String) {
        var s = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        self.init(base64Encoded: s)
    }
}
