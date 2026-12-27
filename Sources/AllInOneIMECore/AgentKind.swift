import Foundation

public enum AgentKind: String, Codable, CaseIterable, Sendable {
    case claude, gemini, kiro, custom

    public func displayName(custom: [String] = []) -> String {
        switch self {
        case .claude: return "Claude Code"
        case .gemini: return "Gemini CLI"
        case .kiro: return "Kiro CLI"
        case .custom:
            guard let program = program(custom: custom) else { return "Custom" }
            return (program as NSString).lastPathComponent
        }
    }

    public func program(custom: [String] = []) -> String? {
        switch self {
        case .claude: return "claude"
        case .gemini: return "gemini"
        case .kiro: return "kiro-cli"
        case .custom:
            let first = custom.first?.trimmingCharacters(in: .whitespaces) ?? ""
            return first.isEmpty ? nil : first
        }
    }

    public func terminalArguments(custom: [String] = []) -> [String]? {
        switch self {
        case .claude: return ["claude", "--"]
        case .gemini: return ["gemini", "-i"]
        case .kiro: return ["kiro-cli", "chat"]
        case .custom:
            guard let program = program(custom: custom) else { return nil }
            return [program] + custom.dropFirst()
        }
    }

    public var supportsBackground: Bool { self == .claude }
}

extension Config {
    public var agentRunsInBackground: Bool { claudeInBackground && agent.supportsBackground }
}
