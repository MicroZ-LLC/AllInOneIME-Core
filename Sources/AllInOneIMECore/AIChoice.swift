import Foundation

public enum AIChoice: Hashable, Sendable {
    case cli(SessionAgent)
    case provider(Provider)

    public enum Group: String, CaseIterable, Sendable {
        case subscription, apiKey, cloud, onDevice

        public var title: String {
            switch self {
            case .subscription: return tr("用你的订阅", "With your subscription")
            case .apiKey: return tr("用 API Key", "With an API key")
            case .cloud: return tr("云服务", "Cloud services")
            case .onDevice: return tr("本机", "On this Mac", key: "ai.group.onDevice")
            }
        }

        public var note: String {
            switch self {
            case .subscription: return tr("本机装的 CLI，不用 API Key", "A CLI installed on this Mac, no API key")
            case .apiKey: return tr("按用量付费", "Pay as you go")
            case .cloud: return tr("公司账号常用", "Common with work accounts")
            case .onDevice: return tr("不出这台 Mac", "Nothing leaves this Mac")
            }
        }
    }

    public static let all: [AIChoice] = QuestionBackend.sessionAgents.map(AIChoice.cli)
        + [Provider.anthropic, .openai, .gemini, .bedrock, .hosted, .apple].map(AIChoice.provider)

    public static func groups(hosted: Bool = HostedService.isConfigured, apple: AppleModelAvailability,
                              keeping current: AIChoice? = nil) -> [(group: Group, choices: [AIChoice])] {
        let offered = all.filter { choice in
            if choice == current { return true }
            switch choice {
            case .provider(.hosted): return hosted
            case .provider(.apple): return apple.isOffered
            default: return true
            }
        }
        return Group.allCases.compactMap { group in
            let choices = offered.filter { $0.group == group }
            return choices.isEmpty ? nil : (group, choices)
        }
    }

    public var id: String {
        switch self {
        case let .cli(agent): return QuestionBackend(agent).rawValue
        case let .provider(provider): return provider.rawValue
        }
    }

    public init?(id: String) {
        if let agent = QuestionBackend(rawValue: id)?.agent {
            self = .cli(agent)
        } else if let provider = Provider(rawValue: id) {
            self = .provider(provider)
        } else {
            return nil
        }
    }

    public var group: Group {
        switch self {
        case .cli: return .subscription
        case .provider(.anthropic), .provider(.openai), .provider(.gemini): return .apiKey
        case .provider(.bedrock), .provider(.hosted): return .cloud
        case .provider(.apple): return .onDevice
        }
    }

    public var agent: SessionAgent? {
        if case let .cli(agent) = self { return agent }
        return nil
    }

    public var provider: Provider? {
        if case let .provider(provider) = self { return provider }
        return nil
    }

    public var name: String {
        switch self {
        case let .cli(agent): return agent.displayName
        case .provider(.openai): return tr("OpenAI 兼容", "OpenAI-compatible")
        case .provider(.apple): return tr("Apple 本机", "Apple on-device")
        case let .provider(provider): return provider.displayName
        }
    }

    public func detail(_ status: AIStatus) -> String {
        guard case .cli = self else { return status.text }
        return tr("通过本机 CLI，用你自己的订阅", "Through the CLI on this Mac, with your own subscription") + " · " + status.text
    }
}

public enum AIStatus: Equatable, Sendable {
    case unknown
    case signedIn
    case signedOut
    case notInstalled(program: String)
    case cannotStart
    case key(KeyState)
    case aws(profile: String, region: String)
    case noAWSProfile(String)
    case noAWSCredentials(String)
    case apple(AppleModelAvailability)

    public var isReady: Bool {
        switch self {
        case .signedIn, .aws: return true
        case let .key(state): return state.isSet
        case let .apple(availability): return availability == .available
        case .unknown, .signedOut, .notInstalled, .cannotStart, .noAWSProfile, .noAWSCredentials: return false
        }
    }

    public var isProblem: Bool {
        switch self {
        case .unknown, .key(.loading): return false
        default: return !isReady
        }
    }

    public var text: String {
        switch self {
        case .unknown, .key(.loading): return tr("正在查看…", "Checking…")
        case .signedIn: return tr("已登录", "Signed in")
        case .signedOut: return tr("没登录", "Not signed in")
        case .notInstalled: return tr("没装", "Not installed", key: "ai.status.notInstalled")
        case .cannotStart: return tr("启动不了", "Can't start")
        case .key(.saved): return tr("已填 Key", "Key added")
        case let .key(.shell(name)): return tr("用 $\(name)", "Uses $\(name)")
        case .key: return tr("没填 Key", "No key")
        case let .aws(profile, region): return profile + " · " + region
        case .noAWSProfile: return tr("没有这个 AWS profile", "No such AWS profile")
        case let .noAWSCredentials(profile): return profile + " · " + tr("没有凭证", "No credentials")
        case .apple(.available): return tr("可用", "Ready", key: "ai.status.ready")
        case let .apple(availability): return UIText.reason(availability)
        }
    }
}

public struct AIFacts: Equatable, Sendable {
    public var sessions: [SessionAgent: ClaudeSession.Availability]
    public var keys: [Provider: KeyState]
    public var hostedSignedIn: Bool
    public var awsProfiles: [AWSProfileSummary]?
    public var apple: AppleModelAvailability

    public init(sessions: [SessionAgent: ClaudeSession.Availability] = [:], keys: [Provider: KeyState] = [:],
                hostedSignedIn: Bool = false, awsProfiles: [AWSProfileSummary]? = nil,
                apple: AppleModelAvailability = .unsupportedSystem) {
        self.sessions = sessions
        self.keys = keys
        self.hostedSignedIn = hostedSignedIn
        self.awsProfiles = awsProfiles
        self.apple = apple
    }

    public func status(_ choice: AIChoice, config: Config) -> AIStatus {
        switch choice {
        case let .cli(agent):
            switch sessions[agent] ?? .unknown {
            case .ready: return .signedIn
            case .signedOut: return .signedOut
            case .notInstalled: return .notInstalled(program: agent.program)
            case .cannotStart: return .cannotStart
            case .unknown: return .unknown
            }
        case .provider(.anthropic), .provider(.gemini), .provider(.openai):
            return .key(keys[choice.provider!] ?? .loading)
        case .provider(.hosted):
            return hostedSignedIn ? .signedIn : .signedOut
        case .provider(.bedrock):
            guard let awsProfiles else { return .unknown }
            guard let profile = awsProfiles.first(where: { $0.name == config.awsProfile }) else { return .noAWSProfile(config.awsProfile) }
            guard profile.kind.canAuthenticate else { return .noAWSCredentials(config.awsProfile) }
            return .aws(profile: config.awsProfile, region: Self.region(config.region) ?? profile.region ?? "us-east-1")
        case .provider(.apple):
            return .apple(apple)
        }
    }

    public func isReady(_ provider: Provider, config: Config) -> Bool { status(.provider(provider), config: config).isReady }

    static func region(_ region: String?) -> String? {
        guard let region = region?.trimmingCharacters(in: .whitespaces), !region.isEmpty else { return nil }
        return region
    }
}

extension Config {
    public var ai: AIChoice {
        get { questionSessionAgent.map(AIChoice.cli) ?? .provider(provider) }
        set {
            switch newValue {
            case let .cli(agent):
                questionBackend = QuestionBackend(agent)
            case let .provider(chosen):
                provider = chosen
                questionBackend = nil
            }
        }
    }

    public func fastProvider(ready: (Provider) -> Bool, apple: @autoclosure () -> AppleModelAvailability) -> Provider? {
        guard case .cli = ai else { return provider }
        if provider != .apple, ready(provider) { return provider }
        return apple() == .available ? .apple : nil
    }

    public func fastProvider(_ facts: AIFacts) -> Provider? {
        fastProvider(ready: { facts.isReady($0, config: self) }, apple: facts.apple)
    }

    public func fastConfig(ready: (Provider) -> Bool, apple: @autoclosure () -> AppleModelAvailability) -> Config? {
        guard case .cli = ai else { return self }
        guard let provider = fastProvider(ready: ready, apple: apple()) else { return nil }
        var fast = self
        fast.provider = provider
        return fast
    }

    public func fastConfig(_ facts: AIFacts) -> Config? {
        fastConfig(ready: { facts.isReady($0, config: self) }, apple: facts.apple)
    }
}

extension AIChoice {
    public static func fallbackNote(_ fast: Provider?, autocomplete reason: Autocomplete.Reason? = nil) -> String {
        var note: String
        if let fast, reason == .signIn || reason == .turnOnAgain {
            let name = AIChoice.provider(fast).name
            note = tr("改写、翻译这些要快的，自动用「\(name)」。", "What has to be fast (rewriting, translating) uses \(name).")
        } else if let fast {
            let name = AIChoice.provider(fast).name
            note = tr("改写、翻译、续写这些要快的，自动用「\(name)」。",
                      "What has to be fast (rewriting, translating, autocomplete) uses \(name).")
        } else {
            note = tr("没有更快的 AI：续写关闭，改写、翻译也走 CLI，会慢一些。",
                      "With no faster AI, autocomplete is off, and rewriting and translating go to the CLI too, more slowly.")
        }
        if let reason, reason != .noFasterAI {
            let text = AIConfig.Text(language: UIText.language)
            note += " " + text.autocompleteLabel + text.tr("：", ": ") + Autocomplete.Words(language: UIText.language).reason(reason)
                + text.tr("。", ". ").trimmingCharacters(in: .whitespaces)
        }
        return UIText.triggered(note)
    }
}
