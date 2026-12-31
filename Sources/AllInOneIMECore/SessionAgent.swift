import Foundation

public enum SessionAgent: String, Codable, CaseIterable, Sendable {
    case claude, codex, antigravity, kiro

    public static let sessionName = "AllInOneIME"

    public init?(_ agent: AgentKind) {
        switch agent {
        case .claude: self = .claude
        case .kiro: self = .kiro
        case .gemini, .custom: return nil
        }
    }

    public var agentKind: AgentKind? {
        switch self {
        case .claude: return .claude
        case .codex, .antigravity: return nil
        case .kiro: return .kiro
        }
    }

    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        default: return agentKind?.displayName() ?? rawValue
        }
    }

    public var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .antigravity: return "Antigravity"
        case .kiro: return "Kiro"
        }
    }

    public var program: String {
        switch self {
        case .codex: return "codex"
        case .antigravity: return "agy"
        default: return agentKind?.program() ?? rawValue
        }
    }

    public var environmentVariables: [String] {
        let proxy = [
            "HTTPS_PROXY", "HTTP_PROXY", "ALL_PROXY", "NO_PROXY", "https_proxy", "http_proxy", "all_proxy",
            "no_proxy", "NODE_EXTRA_CA_CERTS", "SSL_CERT_FILE",
        ]
        let aws = ["AWS_PROFILE"] + AWSEnvironment.variables
        switch self {
        case .claude:
            return [
                "CLAUDE_CONFIG_DIR", "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_BASE_URL", "ANTHROPIC_MODEL",
                "ANTHROPIC_SMALL_FAST_MODEL", "ANTHROPIC_DEFAULT_OPUS_MODEL", "ANTHROPIC_DEFAULT_SONNET_MODEL",
                "ANTHROPIC_DEFAULT_HAIKU_MODEL", "ANTHROPIC_CUSTOM_HEADERS", "CLAUDE_CODE_OAUTH_TOKEN",
                "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX", "CLAUDE_CODE_USE_FOUNDRY", "ANTHROPIC_BEDROCK_BASE_URL",
                "AWS_BEARER_TOKEN_BEDROCK", "ANTHROPIC_VERTEX_PROJECT_ID", "ANTHROPIC_VERTEX_BASE_URL", "CLOUD_ML_REGION",
                "ANTHROPIC_FOUNDRY_API_KEY", "ANTHROPIC_FOUNDRY_RESOURCE", "ANTHROPIC_FOUNDRY_BASE_URL",
                "GOOGLE_APPLICATION_CREDENTIALS",
            ] + aws + proxy
        case .codex:
            return [
                "CODEX_HOME", "CODEX_API_KEY", "OPENAI_API_KEY", "OPENAI_BASE_URL", "OPENAI_ORGANIZATION", "OPENAI_PROJECT",
                "AZURE_OPENAI_API_KEY",
            ] + aws + proxy
        case .antigravity:
            return [
                "GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_CLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT_ID", "GOOGLE_CLOUD_LOCATION",
                "GOOGLE_APPLICATION_CREDENTIALS", "CLOUDSDK_CONFIG",
            ] + proxy
        case .kiro:
            return ["KIRO_API_KEY"] + aws + proxy
        }
    }

    public static var environmentVariables: [String] {
        var seen = Set<String>()
        return allCases.flatMap(\.environmentVariables).filter { seen.insert($0).inserted }
    }

    public var signIn: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex login"
        case .antigravity: return "agy"
        case .kiro: return "kiro-cli login"
        }
    }
}
