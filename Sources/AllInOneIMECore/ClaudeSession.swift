import Crypto
import Foundation

public enum QuestionBackend: String, Codable, CaseIterable, Sendable {
    case claudeSession
    case codexSession
    case antigravitySession
    case kiroSession
    case provider

    public init(_ agent: SessionAgent) {
        switch agent {
        case .claude: self = .claudeSession
        case .codex: self = .codexSession
        case .antigravity: self = .antigravitySession
        case .kiro: self = .kiroSession
        }
    }

    public var agent: SessionAgent? {
        switch self {
        case .claudeSession: return .claude
        case .codexSession: return .codex
        case .antigravitySession: return .antigravity
        case .kiroSession: return .kiro
        case .provider: return nil
        }
    }

    public static let sessionAgents: [SessionAgent] = [.claude, .codex, .antigravity, .kiro]

    public static var allCases: [QuestionBackend] { sessionAgents.map(QuestionBackend.init) }

    public init?(file value: String) {
        if value == Self.geminiCLISession { self = .antigravitySession } else { self.init(rawValue: value) }
    }

    public static let geminiCLISession = "geminiSession"
}

extension SessionAgent {
    public var sessionTitle: String { tr("\(displayName) 会话", "\(displayName) session") }
}

extension Config {
    public var questionSessionAgent: SessionAgent? { questionBackend?.agent }
}

public struct QuestionConversation: Hashable, Sendable {
    public var id: String
    public var web: SessionWeb
    public var attachments: [Int: Attachment] = [:]

    public init(id: String = UUID().uuidString, web: SessionWeb = .open) {
        (self.id, self.web) = (id, web)
    }

    public static var oneOff: QuestionConversation { QuestionConversation(web: .only([])) }
}

public enum SessionWeb: Hashable, Sendable {
    case open
    case only([URL])

    public init(untrusted: Bool, typed: String) {
        self = untrusted ? .only(Self.addresses(in: typed)) : .open
    }

    public func allowing(_ typed: String, except pasted: Set<String> = []) -> SessionWeb {
        guard case let .only(urls) = self else { return self }
        return .only(urls + Self.addresses(in: typed).filter { !urls.contains($0) && !pasted.contains($0.host?.lowercased() ?? "") })
    }

    public var hosts: [String] {
        guard case let .only(urls) = self else { return [] }
        var seen = Set<String>()
        return urls.compactMap { $0.host?.lowercased() }.filter { seen.insert($0).inserted }
    }

    public static func addresses(in text: String) -> [URL] {
        guard let pattern = try? NSRegularExpression(pattern: #"(?i)\b(?:https?://|www\.)[^\s<>"'`，。、；：！？（）「」『』【】《》]+"#)
        else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        var found: [URL] = []
        for match in pattern.matches(in: text, range: range) {
            guard let span = Range(match.range, in: text) else { continue }
            var address = String(text[span])
            while let last = address.last, ".,;:!?)]}'\"".contains(last) { address.removeLast() }
            if address.lowercased().hasPrefix("www.") { address = "https://" + address }
            guard let url = URL(string: address), url.host?.isEmpty == false, !found.contains(url) else { continue }
            found.append(url)
        }
        return found
    }
}

public struct SessionReply: Equatable, Sendable {
    public var text: String
    public var newConversation: Bool
    public var tokens: Int?

    public init(text: String, newConversation: Bool = false, tokens: Int? = nil) {
        self.text = text
        self.newConversation = newConversation
        self.tokens = tokens
    }
}

public enum ClaudeSession {
    public static var directory: URL { CorePaths.dataDir.appendingPathComponent("claude-session", isDirectory: true) }

    public static let files = [SessionFile(path: "CLAUDE.md", content: instructions, earlier: earlierInstructions)]

    public static let tools = "WebSearch,WebFetch"

    public static func arguments(
        sessionID: String, resume: Bool, settings: URL? = nil, web: SessionWeb = .open,
        mcp: SessionMCP = .none, mcpConfig: URL? = nil
    ) -> [String] {
        let servers = web == .open && !mcp.isEmpty ? mcpConfig : nil
        var tools = toolArguments(web)
        if servers != nil, let allowed = tools.firstIndex(of: "--allowedTools") {
            tools[allowed + 1] += "," + mcp.claudeTools.joined(separator: ",")
        }
        return ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
            + (resume ? ["--resume", sessionID] : ["--session-id", sessionID]) + ["--name", SessionAgent.sessionName]
            + tools + [
                "--permission-mode", "dontAsk", "--append-system-prompt", Prompt.sessionDraftsRule,
                "--setting-sources", "project",
            ] + settingsArguments(settings) + ["--strict-mcp-config"]
            + (servers.map { ["--mcp-config", $0.path] } ?? [])
    }

    public static let mcpFile = "allinoneime-mcp.json"

    static func toolArguments(_ web: SessionWeb) -> [String] {
        guard case .only = web else { return ["--tools", tools, "--allowedTools", tools] }
        let hosts = web.hosts
        guard !hosts.isEmpty else { return ["--tools", ""] }
        return ["--tools", "WebFetch", "--allowedTools", hosts.map { "WebFetch(domain:\($0))" }.joined(separator: ",")]
    }

    public static func authStatusArguments(settings: URL? = nil) -> [String] {
        ["--setting-sources", "project"] + settingsArguments(settings) + ["auth", "status", "--json"]
    }

    static func settingsArguments(_ settings: URL?) -> [String] {
        settings.map { ["--settings", $0.path] } ?? []
    }

    public static let providerSettingKeys = [
        "env", "apiKeyHelper", "proxyAuthHelper", "awsCredentialExport", "awsAuthRefresh", "gcpAuthRefresh",
        "model", "modelOverrides", "forceLoginMethod", "forceLoginOrgUUID", "forceLoginGatewayUrl",
    ]

    public static func providerSettings(_ settings: Data) -> Data? {
        try? keptProviderSettings(settings)
    }

    public static func message(_ question: String, after missing: [QuestionChat.Round]) -> String {
        guard !missing.isEmpty else { return question }
        let rounds = missing.map { "Question: \($0.question)\nAnswer: \($0.answer)" }.joined(separator: "\n\n")
        return "Earlier in this conversation, answered outside this session (for context):\n\n" + rounds
            + "\n\nThe question now:\n" + question
    }

    public static func message(_ message: String, guide: String?) -> String {
        guide.map { message + "\n\n" + Prompt.userGuide($0) } ?? message
    }

    public static func fingerprint(_ answer: String) -> String {
        let digest = SHA256.hash(data: Data(answer.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public static func terminalArguments(claude: String, sessionID: String, resume: Bool) -> [String] {
        [claude] + (resume ? ["--resume", sessionID] : ["--session-id", sessionID])
    }

    public static func userMessage(_ text: String) -> Data {
        line(["type": "user", "message": ["role": "user", "content": text]])
    }

    public static func interrupt(requestID: String) -> Data {
        line(["type": "control_request", "request_id": requestID, "request": ["subtype": "interrupt"]])
    }

    public static func deny(requestID: String) -> Data {
        line([
            "type": "control_response",
            "response": [
                "subtype": "success", "request_id": requestID,
                "response": ["behavior": "deny", "message": "Not allowed in the input method's session"],
            ],
        ])
    }

    static func line(_ object: [String: Any]) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
        data.append(0x0A)
        return data
    }

    public enum Event: Equatable, Sendable {
        case started
        case messageStarted
        case text(String)
        case apiError(code: String, message: String)
        case result(error: Bool, interrupted: Bool, text: String, status: Int?)
        case permissionRequest(id: String)
        case sessionID(String)
        case working
        case compacting
        case usage(Int)
        case failed(ClaudeSessionError, endsProcess: Bool)
        case other
    }

    public static func event(_ line: Data) -> Event {
        guard let object = try? OutsideJSON.object(with: line) as? [String: Any] else { return .other }
        switch object["type"] as? String {
        case "system":
            switch object["subtype"] as? String {
            case "init": return .started
            case "compact_boundary": return .compacting
            case "status": return object["status"] as? String == "compacting" ? .compacting : .other
            default: return .other
            }
        case "stream_event":
            guard object["parent_tool_use_id"] is NSNull || object["parent_tool_use_id"] == nil,
                let event = object["event"] as? [String: Any]
            else { return .other }
            switch event["type"] as? String {
            case "message_start": return .messageStarted
            case "content_block_delta":
                guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                    let text = delta["text"] as? String
                else { return .other }
                return .text(text)
            default: return .other
            }
        case "assistant":
            guard let code = object["error"] as? String else { return .other }
            let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
            return .apiError(code: code, message: text)
        case "result":
            let error = object["is_error"] as? Bool ?? (object["subtype"] as? String != "success")
            let interrupted =
                object["terminal_reason"] as? String == "aborted_streaming"
                || object["terminal_reason"] as? String == "aborted_tools"
            return .result(
                error: error, interrupted: interrupted, text: object["result"] as? String ?? "",
                status: object["api_error_status"] as? Int)
        case "control_request":
            guard let request = object["request"] as? [String: Any], request["subtype"] as? String == "can_use_tool",
                let id = object["request_id"] as? String
            else { return .other }
            return .permissionRequest(id: id)
        default:
            return .other
        }
    }

    public static func usage(_ line: Data) -> Int? {
        guard let object = try? OutsideJSON.object(with: line) as? [String: Any], object["type"] as? String == "result",
            let usage = object["usage"] as? [String: Any]
        else { return nil }
        let counts = ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
            .compactMap { (usage[$0] as? NSNumber)?.intValue }
        return tokens(counts)
    }

    public static func signedIn(authStatus: Data) -> Bool? {
        (try? OutsideJSON.object(with: authStatus) as? [String: Any])?["loggedIn"] as? Bool
    }

    public enum Availability: Equatable, Sendable {
        case unknown
        case ready
        case notInstalled
        case signedOut
        case cannotStart
    }
}

public enum ClaudeSessionError: Error, LocalizedError, Equatable, Sendable {
    case notInstalled
    case cannotLaunch(String)
    case signedOut
    case limitReached(String)
    case awsSignInExpired
    case noResponse
    case failedToStart(Int32, String)
    case notWebOnly
    case settingsUnreadable
    case busy
    case compacting
    case exited(Int32, String)
    case failed(String)

    public var errorDescription: String? { description(for: .claude) }

    public func description(for agent: SessionAgent) -> String {
        let (name, program, short) = (agent.displayName, agent.program, agent.shortName)
        switch self {
        case .notInstalled:
            return tr("没找到 \(program) 命令（\(name)）", "The \(program) command (\(name)) isn't installed")
        case .signedOut where agent == .claude:
            return tr("Claude Code 没有登录：在终端运行 claude 并 /login", "Claude Code isn't signed in: run claude in Terminal and /login")
        case .signedOut:
            return tr("\(name) 没有登录：在终端运行 \(agent.signIn)", "\(name) isn't signed in: run \(agent.signIn) in Terminal")
        case let .limitReached(message) where agent == .claude:
            return tr("Claude 订阅的用量到了上限", "The Claude subscription's usage limit is reached") + (message.isEmpty ? "" : ": \(message)")
        case let .limitReached(message):
            return tr("\(short) 的用量到了上限", "The \(short) usage limit is reached") + (message.isEmpty ? "" : ": \(message)")
        case .awsSignInExpired:
            return tr("AWS 登录已过期：在终端运行 aws sso login", "The AWS sign-in has expired: run aws sso login in Terminal")
        case .noResponse:
            return tr("\(short) 会话没有回应", "The \(short) session didn't respond")
        case let .cannotLaunch(reason):
            return tr("\(short) 会话启动不了", "The \(short) session couldn't start") + (reason.isEmpty ? "" : ": \(reason)")
        case let .failedToStart(status, message):
            return tr("\(short) 会话启动不了", "The \(short) session couldn't start") + " (\(status))" + (message.isEmpty ? "" : ": \(message)")
        case .notWebOnly:
            return tr("没法让 \(name) 只读网页，所以没有问它", "\(name) couldn't be limited to reading the web, so it wasn't asked")
        case .settingsUnreadable:
            return tr(
                "读不了 Claude Code 的设置文件（settings.json），或没法把其中的设置交给它，所以没有问它",
                "Claude Code's settings file (settings.json) couldn't be read or passed on to it, so it wasn't asked")
        case .busy:
            return tr("\(short) 会话还在回答之前的问题", "The \(short) session is still answering an earlier question")
        case .compacting:
            return tr("\(short) 会话正在压缩对话", "The \(short) session is compacting the conversation")
        case let .exited(status, message):
            return tr("\(short) 会话意外退出", "The \(short) session quit unexpectedly") + " (\(status))"
                + (message.isEmpty ? "" : ": \(message)")
        case let .failed(message):
            return tr("\(short) 会话出错", "The \(short) session failed") + (message.isEmpty ? "" : ": \(message)")
        }
    }

    public var fallbackNote: String { fallbackNote(for: .claude) }

    public func fallbackNote(for agent: SessionAgent) -> String {
        description(for: agent) + tr("，这次由 AI 服务回答", "; the AI provider answered this time")
    }

    static func from(code: String?, status: Int?, message: String) -> ClaudeSessionError {
        if isAWSCredentialError(message) { return .awsSignInExpired }
        switch (code, status) {
        case ("authentication_failed", _), (_, 401?), (_, 403?): return .signedOut
        case ("rate_limit", _), ("billing_error", _), (_, 429?): return .limitReached(message)
        default: return .failed(message)
        }
    }

    static let awsCredentialPhrases = [
        "expiredtoken", "security token included in the request is expired", "security token included in the request is invalid",
        "unrecognizedclientexception", "invalidclienttokenid", "the sso session", "sso session associated with this profile",
        "token has expired and refresh failed", "error loading sso token", "could not load credentials",
        "credentialsprovidererror", "credential provider", "unable to locate credentials", "aws sso login",
    ]

    static func isAWSCredentialError(_ message: String) -> Bool {
        let text = message.lowercased()
        return awsCredentialPhrases.contains { text.contains($0) }
    }
}

public struct SessionHandOffError: LocalizedError, Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case stillRunning
        case terminal(String)
    }

    public var reason: Reason
    public var kept: Bool

    public init(reason: Reason, kept: Bool) {
        self.reason = reason
        self.kept = kept
    }

    public var errorDescription: String? {
        let why: String
        switch reason {
        case .stillRunning: why = tr("会话的进程没有结束", "the session's process didn't end")
        case let .terminal(message): why = message
        }
        return tr("没能在终端打开这个对话（\(why)）", "Couldn't open the conversation in Terminal (\(why))")
    }
}

public struct ClaudeSessionStore: Sendable {
    public let directory: URL
    public let files: [SessionFile]

    public init(directory: URL = ClaudeSession.directory, files: [SessionFile] = ClaudeSession.files) {
        self.directory = directory
        self.files = files
    }

    public init(_ backend: any SessionBackend) {
        self.init(directory: backend.directory, files: backend.files)
    }

    var idFile: URL { directory.appendingPathComponent("id") }
    var resumableFile: URL { directory.appendingPathComponent("resumable") }
    var providerSettingsFile: URL { directory.appendingPathComponent("provider-settings.json") }
    var memoryFile: URL { directory.appendingPathComponent("context.json") }
    var agentSessionFile: URL { directory.appendingPathComponent("agent-session") }
    var locks: URL { directory.appendingPathComponent("locks", isDirectory: true) }

    public func lockFile(_ id: String) -> URL { locks.appendingPathComponent(id + ".lock") }

    public func prepare() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in files {
            let url = directory.appendingPathComponent(file.path)
            if file.enforced {
                guard (try? Data(contentsOf: url)) != Data(file.content.utf8) else { continue }
            } else {
                let written = try? String(contentsOf: url, encoding: .utf8)
                guard written == nil || file.earlier.contains(written!) else { continue }
            }
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.content.utf8).write(to: url, options: .atomic)
        }
    }

    public struct Memory: Codable, Equatable, Sendable {
        public var session: String
        public var numbers: [String: Int] = [:]
        public var answered: [String] = []

        static let maxAnswered = 500
    }

    public func memory(of id: String) -> Memory {
        guard let data = try? Data(contentsOf: memoryFile),
            let memory = try? JSONDecoder().decode(Memory.self, from: data), memory.session == id
        else { return Memory(session: id) }
        return memory
    }

    public func save(_ memory: Memory) {
        var memory = memory
        memory.answered = Array(memory.answered.suffix(Memory.maxAnswered))
        guard let data = try? JSONEncoder().encode(memory) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: memoryFile, options: .atomic)
    }

    public func sessionID() throws -> String {
        if let saved = try? String(contentsOf: idFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
            UUID(uuidString: saved) != nil
        {
            return saved
        }
        try prepare()
        let id = UUID().uuidString.lowercased()
        try Data((id + "\n").utf8).write(to: idFile, options: .atomic)
        try? FileManager.default.removeItem(at: resumableFile)
        try? FileManager.default.removeItem(at: agentSessionFile)
        return id
    }

    public var resumable: Bool { FileManager.default.fileExists(atPath: resumableFile.path) }

    public func markResumable() { setResumable(true) }

    public func setResumable(_ resumable: Bool) {
        guard resumable != self.resumable else { return }
        if resumable { try? Data().write(to: resumableFile) } else { try? FileManager.default.removeItem(at: resumableFile) }
    }

    public func agentSessionID() -> String? {
        let saved = (try? String(contentsOf: agentSessionFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return saved?.isEmpty == false ? saved : nil
    }

    public func setAgentSessionID(_ id: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data((id + "\n").utf8).write(to: agentSessionFile, options: .atomic)
    }

    func restore(_ id: String, resumable: Bool, agentSessionID: String?) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data((id + "\n").utf8).write(to: idFile, options: .atomic)
        setResumable(resumable)
        if let agentSessionID { setAgentSessionID(agentSessionID) } else { try? FileManager.default.removeItem(at: agentSessionFile) }
    }

    @discardableResult
    public func startOver() throws -> String {
        try? FileManager.default.removeItem(at: agentSessionFile)
        try? FileManager.default.removeItem(at: idFile)
        try? FileManager.default.removeItem(at: resumableFile)
        try? FileManager.default.removeItem(at: memoryFile)
        return try sessionID()
    }
}
