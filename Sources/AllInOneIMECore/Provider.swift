import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum Provider: String, Codable, CaseIterable, Sendable {
    case bedrock
    case anthropic
    case gemini
    case openai
    case hosted
    case apple

    public static var offered: [Provider] { offered(apple: AppleModel.system.presumedAvailability) }

    static func offered(apple: AppleModelAvailability) -> [Provider] {
        [.bedrock, .anthropic, .gemini, .openai] + (HostedService.isConfigured ? [.hosted] : [])
            + (apple.isOffered ? [.apple] : [])
    }

    public var displayName: String {
        switch self {
        case .bedrock: return "Amazon Bedrock"
        case .anthropic: return "Claude API"
        case .gemini: return "Gemini API"
        case .openai: return "OpenAI-compatible API"
        case .hosted: return "AllInOneIME Cloud"
        case .apple: return "Apple Intelligence (on this Mac)"
        }
    }

    var ownHost: String { HTTPProviders.host(of: .defaults(for: self)) ?? "" }

    public var keyVariables: [String] {
        switch self {
        case .bedrock, .hosted, .apple: return []
        case .anthropic: return ["ANTHROPIC_API_KEY"]
        case .gemini: return ["GEMINI_API_KEY", "GOOGLE_API_KEY"]
        case .openai: return ["OPENAI_API_KEY"]
        }
    }
}

public struct ProviderSettings: Codable, Equatable, Sendable {
    public var model: String?
    public var baseURL: String?
    public var effort: String?
    public var temperature: Double?

    public init(model: String? = nil, baseURL: String? = nil, effort: String? = nil, temperature: Double? = nil) {
        self.model = model
        self.baseURL = baseURL
        self.effort = effort
        self.temperature = temperature
    }

    public static func defaults(for provider: Provider) -> ProviderSettings {
        switch provider {
        case .bedrock:
            return ProviderSettings()
        case .hosted:
            return ProviderSettings(model: "hosted", baseURL: HostedService.baseURL, effort: "")
        case .anthropic:
            return ProviderSettings(model: "claude-haiku-5-5", baseURL: "https://api.anthropic.com", effort: "low")
        case .gemini:
            return ProviderSettings(
                model: "gemini-3.8-flash", baseURL: "https://generativelanguage.googleapis.com",
                effort: "low")
        case .openai:
            return ProviderSettings(model: "gpt-6-luna", baseURL: "https://api.openai.com/v1", effort: "")
        case .apple:
            return ProviderSettings(model: AppleModel.modelName, effort: "")
        }
    }

    public func resolved(for provider: Provider) -> ProviderSettings {
        let d = Self.defaults(for: provider)
        func pick(_ value: String?, _ fallback: String?) -> String? {
            guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return fallback }
            return value
        }
        let base = pick(baseURL, d.baseURL)
        let defaultModel = provider == .openai && Self.comparable(base) != Self.comparable(d.baseURL) ? nil : d.model
        return ProviderSettings(
            model: pick(model, defaultModel), baseURL: base,
            effort: effort ?? d.effort, temperature: temperature ?? d.temperature)
    }

    static func comparable(_ url: String?) -> String {
        let url = (url ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard let scheme = url.range(of: "://") else { return url }
        let path = url[scheme.upperBound...].firstIndex(of: "/") ?? url.endIndex
        return url[..<path].lowercased() + url[path...]
    }

    var effortToSend: String? {
        guard let effort = effort?.trimmingCharacters(in: .whitespaces), !effort.isEmpty else { return nil }
        return effort
    }
}

public enum ProviderError: Error, LocalizedError, Equatable {
    case missingKey(Provider)
    case missingModel(Provider)
    case invalidBaseURL(String)
    case insecureBaseURL(String)
    case keyForAnotherHost(Provider, saved: String)
    case shellKeyForAnotherHost(Provider, variable: String)
    case http(provider: Provider, status: Int, type: String?, message: String)
    case stream(provider: Provider, type: String, message: String)
    case refused(Provider)
    case invalidResponse(Provider, String)
    case signedOut
    case quotaExhausted

    public var errorDescription: String? {
        switch self {
        case let .missingKey(p): return "No API key for the \(p.displayName): add one in the settings"
        case let .missingModel(p): return "No model set for the \(p.displayName)"
        case let .invalidBaseURL(url): return "Invalid base URL: \(url)"
        case let .insecureBaseURL(url): return "Not sent over http:// to the internet (only to this Mac or the local network): \(url)"
        case let .keyForAnotherHost(p, saved):
            return "The \(p.displayName) API key was saved for \(saved), not this base URL: save the key again for it"
        case let .shellKeyForAnotherHost(p, variable):
            return "$\(variable) is sent only to \(p.ownHost), not this base URL: save a key for this service in the settings"
        case let .http(p, status, type, message): return "\(p.displayName) \(type ?? "HTTP \(status)"): \(message)"
        case let .stream(p, type, message): return "\(p.displayName) \(type): \(message)"
        case .refused(.apple): return "Apple Intelligence declined this request"
        case .refused(.hosted): return "The AI declined this request"
        case let .refused(p): return "The \(p.displayName) declined this request"
        case let .invalidResponse(p, detail): return "Couldn't read the \(p.displayName) response: \(detail)"
        case .signedOut, .quotaExhausted: return Self.hostedAdvice(self, onDevice: AppleModel.system.availability == .available)
        }
    }

    public static func hostedAdvice(_ error: ProviderError, onDevice: Bool) -> String? {
        switch error {
        case .signedOut:
            return onDevice
                ? "Sign in to AllInOneIME Cloud in the settings, or switch to Apple Intelligence in Settings → Assistant"
                : "Sign in to AllInOneIME Cloud in the settings, or add your own API key"
        case .quotaExhausted:
            return onDevice
                ? "No requests left today: subscribe or add your own API key in the settings, or switch to Apple Intelligence in Settings → Assistant"
                : "No requests left today: subscribe, or add your own API key in the settings"
        default: return nil
        }
    }
}

public struct ChatClient: Sendable {
    public let bedrock: BedrockClient
    public let apple: any AppleModelBackend
    public let appleClock: any Clock<Duration>
    public var session: URLSession { bedrock.session }

    public init(
        bedrock: BedrockClient = BedrockClient(), apple: any AppleModelBackend = AppleModel.system,
        appleClock: any Clock<Duration> = ContinuousClock()
    ) {
        self.bedrock = bedrock
        self.apple = apple
        self.appleClock = appleClock
    }

    public typealias CredentialLoader = @Sendable (_ profile: String) async throws -> AWSSharedConfig.Resolved
    public typealias KeyLoader = @Sendable (_ provider: Provider, _ host: String) throws -> String?

    public func stream(
        _ body: ConverseRequest, config: Config, hostedPath: HostedService.Path = .chat, loadCredentials: @escaping CredentialLoader,
        loadKey: KeyLoader
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        do {
            switch config.provider {
            case .bedrock:
                return bedrockStream(body, config: config, loadCredentials: loadCredentials)
            case .anthropic, .gemini, .openai, .hosted:
                let provider = config.provider
                let settings = config.settings(for: provider)
                guard let host = HTTPProviders.host(of: settings) else {
                    throw ProviderError.invalidBaseURL(settings.baseURL ?? "")
                }
                guard let key = try loadKey(provider, host)?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
                    throw provider == .hosted ? ProviderError.signedOut : ProviderError.missingKey(provider)
                }
                let maxTokens = body.inferenceConfig.maxTokens ?? config.maxTokens
                let request = try HTTPProviders.makeRequest(
                    body, provider: provider, settings: settings, key: key,
                    maxTokens: maxTokens, timeout: config.timeoutSeconds, hostedPath: hostedPath)
                let warmth = bedrock.warmth
                warmth.sending(to: request.url)
                let (session, streaming) = (session, bedrock.streaming)
                let secret = HTTPProviders.secret(of: request), carried = CredentialMask(secret)
                let open =
                    provider == .hosted ? bedrock.hosted.opener(HostedCall(hostedPath), baseURL: settings.baseURL) : HTTPStream.unredirected
                let send: @Sendable (URLRequest) -> AsyncThrowingStream<BedrockStreamEvent, Error> = { request in
                    guard provider == .openai else {
                        return SSEStream.events(request, provider: provider, session: session, warmth: warmth, masking: false, open: open)
                    }
                    return streaming.adapting(settings, key: secret) { streamed in
                        streamed
                            ? SSEStream.events(
                                request, provider: provider, session: session, warmth: warmth,
                                throwingUnanswered: true, masking: false)
                            : WholeAnswer.events(request, provider: provider, session: session, warmth: warmth, masking: false)
                    }
                }
                guard provider == .anthropic || provider == .openai, settings.temperature != nil else {
                    return carried.hiding(send(request))
                }
                var without = settings
                without.temperature = nil
                let retry = try HTTPProviders.makeRequest(
                    body, provider: provider, settings: without, key: key,
                    maxTokens: maxTokens, timeout: config.timeoutSeconds)
                return carried.hiding(
                    bedrock.temperatureSupport.adapting(
                        provider, model: settings.model ?? "",
                        key: secret
                    ) { withoutTemperature in
                        send(withoutTemperature ? retry : request)
                    })
            case .apple:
                return AppleModel.stream(
                    body, backend: apple, maxTokens: body.inferenceConfig.maxTokens ?? config.maxTokens,
                    timeout: config.timeoutSeconds, clock: appleClock)
            }
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }
}
