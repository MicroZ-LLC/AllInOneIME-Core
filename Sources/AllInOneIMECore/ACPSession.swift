import Foundation

public struct ACPBackend: SessionBackend {
    public var agent: SessionAgent
    public var folderName: String
    public var launch: [String]
    public var mode: String?
    public var offlineMode: String?
    public var offlineLaunch: [String]?
    public var files: [SessionFile]
    public var availability: [String]
    public var resume: [String]
    public var start: [String]
    public var followUp: [String]
    public var base: URL?
    public var environment: [String: String]
    public var signIn: (@Sendable (_ environment: [String: String], _ home: URL) -> Bool)?

    public init(
        agent: SessionAgent, folderName: String, launch: [String], mode: String? = nil, offlineMode: String? = nil,
        offlineLaunch: [String]? = nil, files: [SessionFile] = [],
        availability: [String], resume: [String], start: [String], followUp: [String] = ["--"], base: URL? = nil,
        environment: [String: String] = [:],
        signIn: (@Sendable (_ environment: [String: String], _ home: URL) -> Bool)? = nil
    ) {
        self.agent = agent
        self.folderName = folderName
        self.launch = launch
        self.mode = mode
        self.offlineMode = offlineMode
        self.offlineLaunch = offlineLaunch
        self.files = files
        self.availability = availability
        self.resume = resume
        self.start = start
        self.followUp = followUp
        self.base = base
        self.environment = environment
        self.signIn = signIn
    }

    public static let kiroMode = "allinoneime"

    public static let kiroAgent = """
        {
          "name": "allinoneime",
          "description": "The input method's own session: answers questions, may read the web, nothing else.",
          "prompt": "\(Prompt.sessionDraftsRule)",
          "tools": ["web_search", "web_fetch"],
          "allowedTools": ["web_search", "web_fetch"],
          "resources": ["file://.kiro/steering/**/*.md"],
          "mcpServers": {},
          "includeMcpJson": false,
          "permissions": {
            "rules": [
              {"capability": "web_fetch", "effect": "allow"},
              {"capability": "web_search", "effect": "allow"}
            ]
          }
        }

        """

    public static let kiroOfflineMode = "allinoneime-offline"

    public static let kiroOfflineAgent = """
        {
          "name": "allinoneime-offline",
          "description": "The input method's own session, for a question with text the user didn't type: no tools.",
          "prompt": "\(Prompt.sessionDraftsRule)",
          "tools": [],
          "allowedTools": [],
          "resources": ["file://.kiro/steering/**/*.md"],
          "mcpServers": {},
          "includeMcpJson": false,
          "permissions": {
            "rules": [
              {"capability": "fs_read", "effect": "deny"}
            ]
          }
        }

        """

    public static let kiro = ACPBackend(
        agent: .kiro, folderName: "kiro-session", launch: ["acp"], mode: kiroMode, offlineMode: kiroOfflineMode,
        files: [
            SessionFile(path: ".kiro/steering/allinoneime.md", content: ClaudeSession.instructions),
            SessionFile(path: ".kiro/agents/allinoneime.json", content: kiroAgent, enforced: true),
            SessionFile(path: ".kiro/agents/allinoneime-offline.json", content: kiroOfflineAgent, enforced: true),
        ],
        availability: ["whoami", "-f", "json"], resume: ["chat", "--resume-id"], start: ["chat"], followUp: [])

    public var directory: URL { (base ?? CorePaths.dataDir).appendingPathComponent(folderName, isDirectory: true) }
    public var usesProviderSettings: Bool { false }
    public var retryTogglesResume: Bool { false }

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String] {
        let launch = web == .open ? launch : offlineLaunch ?? launch
        return launch.map { $0.hasPrefix("./") ? directory.appendingPathComponent(String($0.dropFirst(2))).path : $0 }
    }

    public func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver {
        ACPDriver(
            directory: directory, agentSessionID: agentSessionID, mode: web == .open ? mode : offlineMode ?? mode,
            permissionFiles: files.filter(\.enforced))
    }

    public func mcpFiles(_ mcp: SessionMCP) -> [SessionFile] {
        guard agent == .kiro else { return [] }
        return [SessionFile(path: ".kiro/agents/\(Self.kiroMCPMode).json", content: mcp.isEmpty ? "" : Self.kiroMCPAgent(mcp))]
    }

    public func driver(
        sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb,
        mcp: SessionMCP
    ) -> any SessionDriver {
        let files = mcpFiles(mcp).filter { !$0.content.isEmpty }
        guard web == .open, !files.isEmpty else {
            return driver(sessionID: sessionID, agentSessionID: agentSessionID, resume: resume, directory: directory, web: web)
        }
        return ACPDriver(
            directory: directory, agentSessionID: agentSessionID, mode: Self.kiroMCPMode,
            permissionFiles: self.files.filter(\.enforced) + files)
    }

    public static let kiroMCPMode = "allinoneime-mcp"

    static func kiroMCPAgent(_ mcp: SessionMCP) -> String {
        let tools = ["web_search", "web_fetch"] + mcp.kiroTools
        return SessionMCP.json([
            "name": kiroMCPMode,
            "description":
                "The input method's own session: answers questions, may read the web and the MCP servers checked in its settings.",
            "prompt": Prompt.sessionDraftsRule,
            "tools": tools, "allowedTools": tools, "resources": ["file://.kiro/steering/**/*.md"],
            "mcpServers": mcp.kiroServers, "includeMcpJson": false,
            "permissions": ["rules": [["capability": "web_fetch", "effect": "allow"], ["capability": "web_search", "effect": "allow"]]],
        ])
    }

    public func effective(_ web: SessionWeb) -> SessionWeb? {
        guard case .only = web else { return .open }
        return offlineMode != nil || offlineLaunch != nil ? .only([]) : nil
    }

    public func availabilityArguments(settings: URL?) -> [String] { availability }

    public func signedIn(environment: [String: String], home: URL) -> Bool? { signIn?(environment, home) }

    public func signedIn(status: Int32, output: Data) -> Bool? { status == 0 }

    public func terminalArguments(
        program: String, sessionID: String, agentSessionID: String?, resume: Bool,
        followUp: Bool
    ) -> [String] {
        [program] + (agentSessionID.map { self.resume + [$0] } ?? start) + (followUp ? self.followUp : [])
    }
}

final class ACPDriver: SessionDriver {
    private enum Request {
        case initialize, load, new, setMode, prompt
    }

    private let directory: URL
    let mode: String?
    private let permissionFiles: [SessionFile]
    private var agentSessionID: String?
    private var ready = false
    private var serial = 0
    private var requests: [Int: Request] = [:]
    private var queued: String?
    private var queuedImages: [PromptImage] = []
    private var takesImages = false
    private var queuedCancelled = false
    private var prompting = false

    init(directory: URL, agentSessionID: String?, mode: String?, permissionFiles: [SessionFile] = []) {
        self.directory = directory
        self.agentSessionID = agentSessionID
        self.mode = mode
        self.permissionFiles = permissionFiles
    }

    func refusal() -> ClaudeSessionError? { permissionFiles.kept(in: directory) ? nil : .notWebOnly }

    func opening() -> [Data] {
        [
            request(
                .initialize, "initialize",
                [
                    "protocolVersion": 1,
                    "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false]],
                ])
        ]
    }

    func message(_ text: String, images: [PromptImage]) -> [Data] {
        guard ready else {
            (queued, queuedImages, queuedCancelled) = (text, images, false)
            return []
        }
        return [prompt(text, images: images)]
    }

    func newConversation() -> [Data]? {
        guard ready, !prompting, queued == nil else { return nil }
        (ready, agentSessionID) = (false, nil)
        return [newSession()]
    }

    func interrupt() -> [Data] {
        if prompting, let agentSessionID {
            return [ClaudeSession.line(["jsonrpc": "2.0", "method": "session/cancel", "params": ["sessionId": agentSessionID]])]
        }
        if queued != nil { queuedCancelled = true }
        return []
    }

    func received(_ line: Data) -> (events: [ClaudeSession.Event], replies: [Data]) {
        guard let object = try? OutsideJSON.object(with: line) as? [String: Any] else { return ([], []) }
        let method = object["method"] as? String
        if let method, let id = object["id"] {
            let answer: [String: Any] =
                method == "session/request_permission"
                ? ["result": ["outcome": ["outcome": "cancelled"]]]
                : ["error": ["code": -32601, "message": "Not supported by the input method"]]
            return ([.permissionRequest(id: "\(id)")], [ClaudeSession.line(["jsonrpc": "2.0", "id": id].merging(answer) { $1 })])
        }
        if let method {
            guard method == "session/update", prompting, let params = object["params"] as? [String: Any],
                params["sessionId"] as? String == agentSessionID,
                let update = params["update"] as? [String: Any]
            else { return ([], []) }
            return ([Self.event(update)], [])
        }
        guard let id = object["id"] as? Int, let request = requests.removeValue(forKey: id) else { return ([], []) }
        let result = object["result"] as? [String: Any]
        let error = object["error"] as? [String: Any]
        return response(request, result: result, error: error)
    }

    static func event(_ update: [String: Any]) -> ClaudeSession.Event {
        switch update["sessionUpdate"] as? String {
        case "agent_message_chunk":
            guard let content = update["content"] as? [String: Any], content["type"] as? String == "text",
                let text = content["text"] as? String
            else { return .working }
            return .text(text)
        case "tool_call":
            return .messageStarted
        case "agent_thought_chunk", "tool_call_update", "plan":
            return .working
        default:
            return .other
        }
    }

    private func response(
        _ kind: Request, result: [String: Any]?,
        error: [String: Any]?
    ) -> (events: [ClaudeSession.Event], replies: [Data]) {
        let failure = error.map(Self.error)
        switch kind {
        case .initialize:
            if let failure { return ([.failed(failure, endsProcess: true)], []) }
            let capabilities = result?["agentCapabilities"] as? [String: Any]
            takesImages = (capabilities?["promptCapabilities"] as? [String: Any])?["image"] as? Bool == true
            if let agentSessionID, capabilities?["loadSession"] as? Bool == true {
                return ([], [request(.load, "session/load", ["sessionId": agentSessionID, "cwd": directory.path, "mcpServers": []])])
            }
            return ([], [newSession()])
        case .load:
            if let failure {
                if failure == .signedOut { return ([.failed(failure, endsProcess: true)], []) }
                return ([], [newSession()])
            }
            return opened(result)
        case .new:
            if let failure { return ([.failed(failure, endsProcess: true)], []) }
            guard let id = result?["sessionId"] as? String, !id.isEmpty else {
                return ([.failed(.failed("No session id"), endsProcess: true)], [])
            }
            agentSessionID = id
            let (events, replies) = opened(result)
            return ([.sessionID(id)] + events, replies)
        case .setMode:
            if failure != nil { return ([.failed(.notWebOnly, endsProcess: true)], []) }
            return becameReady()
        case .prompt:
            prompting = false
            if let failure { return ([.failed(failure, endsProcess: false)], []) }
            let cancelled = result?["stopReason"] as? String == "cancelled"
            let ended = ClaudeSession.Event.result(error: false, interrupted: cancelled, text: "", status: nil)
            return ((Self.usage(result).map { [.usage($0)] } ?? []) + [ended], [])
        }
    }

    private func opened(_ result: [String: Any]?) -> (events: [ClaudeSession.Event], replies: [Data]) {
        if let refusal = refusal() { return ([.failed(refusal, endsProcess: true)], []) }
        guard let mode else { return becameReady() }
        let modes = result?["modes"] as? [String: Any]
        if modes?["currentModeId"] as? String == mode { return becameReady() }
        let offered = (modes?["availableModes"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        guard offered.contains(mode), let agentSessionID else { return ([.failed(.notWebOnly, endsProcess: true)], []) }
        return ([], [request(.setMode, "session/set_mode", ["sessionId": agentSessionID, "modeId": mode])])
    }

    private func becameReady() -> (events: [ClaudeSession.Event], replies: [Data]) {
        ready = true
        guard let text = queued else { return ([.started], []) }
        let images = queuedImages
        (queued, queuedImages) = (nil, [])
        if queuedCancelled { return ([.started, .result(error: false, interrupted: true, text: "", status: nil)], []) }
        return ([.started], [prompt(text, images: images)])
    }

    private func newSession() -> Data {
        request(.new, "session/new", ["cwd": directory.path, "mcpServers": []])
    }

    private func prompt(_ text: String, images: [PromptImage]) -> Data {
        prompting = true
        let blocks: [[String: Any]] = takesImages ? images.map { ["type": "image", "mimeType": $0.mediaType, "data": $0.base64] } : []
        return request(
            .prompt, "session/prompt", ["sessionId": agentSessionID ?? "", "prompt": blocks + [["type": "text", "text": text]]])
    }

    private func request(_ kind: Request, _ method: String, _ params: [String: Any]) -> Data {
        serial += 1
        requests[serial] = kind
        return ClaudeSession.line(["jsonrpc": "2.0", "id": serial, "method": method, "params": params])
    }

    static func usage(_ result: [String: Any]?) -> Int? {
        guard let usage = result?["usage"] as? [String: Any] else { return nil }
        if let total = (usage["totalTokens"] as? NSNumber)?.intValue { return ClaudeSession.tokens([total]) }
        return ClaudeSession.tokens(["inputTokens", "outputTokens"].compactMap { (usage[$0] as? NSNumber)?.intValue })
    }

    static func error(_ error: [String: Any]) -> ClaudeSessionError {
        let message = error["message"] as? String ?? ""
        let text = message.lowercased()
        if error["code"] as? Int == -32000 || text.contains("authentication required") || text.contains("not logged in") {
            return .signedOut
        }
        return .failed(message)
    }
}
