import Foundation

public struct CodexBackend: SessionBackend {
    public var base: URL?

    public init(base: URL? = nil) {
        self.base = base
    }

    public var agent: SessionAgent { .codex }
    public var directory: URL { (base ?? CorePaths.dataDir).appendingPathComponent("codex-session", isDirectory: true) }
    public var files: [SessionFile] { [SessionFile(path: "AGENTS.md", content: ClaudeSession.instructions)] }
    public var usesProviderSettings: Bool { false }
    public var retryTogglesResume: Bool { false }

    public static let lockdown = [
        "features.shell_tool=false", "features.view_image=false", "features.apps=false", "features.plugins=false",
        "features.tool_suggest=false", "features.multi_agent=false", "features.multi_agent_v2=false", "agents.enabled=false",
        "features.goals=false", "features.image_generation=false", "features.memories=false",
        "tools.experimental_request_user_input.enabled=false", "skills.include_instructions=false",
        "include_permissions_instructions=false", "web_search=\"live\"",
    ]

    public static let noWeb = "web_search=\"disabled\""

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String] {
        let settings = web == .open ? Self.lockdown : Self.lockdown.map { $0.hasPrefix("web_search=") ? Self.noWeb : $0 }
        return ["app-server"] + settings.flatMap { ["-c", $0] }
    }

    public var environment: [String: String] { ["CODEX_EXEC_SERVER_URL": "none"] }

    public func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver {
        driver(sessionID: sessionID, agentSessionID: agentSessionID, resume: resume, directory: directory, web: web, mcp: .none)
    }

    public func driver(
        sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb,
        mcp: SessionMCP
    ) -> any SessionDriver {
        let written = try? String(contentsOf: directory.appendingPathComponent("AGENTS.md"), encoding: .utf8)
        let instructions = written.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        return CodexDriver(
            directory: directory, threadID: agentSessionID, instructions: instructions ?? ClaudeSession.instructions,
            mcp: web == .open ? mcp : .none)
    }

    public func availabilityArguments(settings: URL?) -> [String] { ["app-server"] }

    static let accountRequest = 2

    public var availabilityInput: [Data] {
        [
            CodexDriver.line(["id": 1, "method": "initialize", "params": CodexDriver.initializeParams]),
            CodexDriver.line(["method": "initialized"]),
            CodexDriver.line(["id": Self.accountRequest, "method": "account/read", "params": [:] as [String: Any]]),
        ]
    }

    public func signedIn(line: Data) -> Bool? {
        guard let object = try? OutsideJSON.object(with: line) as? [String: Any],
            object["method"] == nil, object["id"] as? Int == Self.accountRequest
        else { return nil }
        guard let result = object["result"] as? [String: Any] else { return false }
        return result["account"] is [String: Any] || result["requiresOpenaiAuth"] as? Bool == false
    }

    public func signedIn(status: Int32, output: Data) -> Bool? { nil }

    public func terminalArguments(
        program: String, sessionID: String, agentSessionID: String?, resume: Bool,
        followUp: Bool
    ) -> [String] {
        [program] + (agentSessionID.map { ["resume", $0] } ?? []) + (followUp ? ["--"] : [])
    }
}

final class CodexDriver: SessionDriver {
    private enum Request {
        case initialize, config, resume, start, name, turn, interrupt
    }

    private let directory: URL
    private let instructions: String
    private var config: [String: Any] = [:]
    private var threadID: String?
    private var ready = false
    private var serial = 0
    private var requests: [Int: Request] = [:]
    private var queued: String?
    private var queuedImages: [PromptImage] = []
    private var queuedCancelled = false
    private var turnStarted = false
    private var turnID: String?
    private var interruptPending = false
    private var messageItem: String?
    private var tokensBefore: Int?

    private let mcp: SessionMCP

    init(directory: URL, threadID: String?, instructions: String = ClaudeSession.instructions, mcp: SessionMCP = .none) {
        self.directory = directory
        self.threadID = threadID
        self.instructions = instructions
        self.mcp = mcp
    }

    static var initializeParams: [String: Any] { ["clientInfo": ["name": "allinoneime", "title": "AllInOneIME", "version": "1"]] }

    private var threadParams: [String: Any] {
        var params: [String: Any] = [
            "cwd": directory.path, "sandbox": "read-only", "approvalPolicy": "never",
            "developerInstructions": instructions + "\n\n" + Prompt.sessionDraftsRule,
        ]
        if !config.isEmpty { params["config"] = config }
        return params
    }

    static func mcpServersOff(_ config: [String: Any]?, keeping mcp: SessionMCP = .none) -> [String: Any] {
        let servers = mcp.codexServers(config?["mcp_servers"] as? [String: Any] ?? [:])
        return servers.isEmpty ? [:] : ["mcp_servers": servers]
    }

    func opening() -> [Data] {
        [request(.initialize, "initialize", Self.initializeParams)]
    }

    func message(_ text: String, images: [PromptImage]) -> [Data] {
        guard ready else {
            (queued, queuedImages, queuedCancelled) = (text, images, false)
            return []
        }
        return [turn(text, images: images)]
    }

    func newConversation() -> [Data]? {
        guard ready, !turnStarted, queued == nil else { return nil }
        (ready, threadID, messageItem) = (false, nil, nil)
        return [startThread()]
    }

    func interrupt() -> [Data] {
        if turnStarted {
            guard let turnID, let threadID else {
                interruptPending = true
                return []
            }
            return [request(.interrupt, "turn/interrupt", ["threadId": threadID, "turnId": turnID])]
        }
        if queued != nil { queuedCancelled = true }
        return []
    }

    func received(_ line: Data) -> (events: [ClaudeSession.Event], replies: [Data]) {
        guard let object = try? OutsideJSON.object(with: line) as? [String: Any] else { return ([], []) }
        let method = object["method"] as? String
        if let method, let id = object["id"] {
            return ([.permissionRequest(id: "\(id)")], [Self.line(["id": id].merging(Self.refusal(method)) { $1 })])
        }
        if let method {
            return (notification(method, object["params"] as? [String: Any] ?? [:]), [])
        }
        guard let id = object["id"] as? Int, let request = requests.removeValue(forKey: id) else { return ([], []) }
        return response(request, result: object["result"] as? [String: Any], error: object["error"] as? [String: Any])
    }

    static func refusal(_ method: String) -> [String: Any] {
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            return ["result": ["decision": "decline"]]
        case "execCommandApproval", "applyPatchApproval":
            return ["result": ["decision": "denied"]]
        case "mcpServer/elicitation/request":
            return ["result": ["action": "decline"]]
        default:
            return ["error": ["code": -32601, "message": "Not supported by the input method"]]
        }
    }

    private func notification(_ method: String, _ params: [String: Any]) -> [ClaudeSession.Event] {
        guard turnStarted, params["threadId"] as? String == threadID else { return [] }
        switch method {
        case "item/agentMessage/delta":
            guard let delta = params["delta"] as? String else { return [] }
            let item = params["itemId"] as? String
            defer { messageItem = item }
            return (messageItem != nil && item != messageItem ? [.messageStarted] : []) + [.text(delta)]
        case "item/started":
            let type = (params["item"] as? [String: Any])?["type"] as? String
            if type == "contextCompaction" { return [.compacting] }
            return type == "userMessage" ? [] : [.working]
        case "thread/compacted":
            return [.compacting]
        case "thread/tokenUsage/updated":
            let usage = params["tokenUsage"] as? [String: Any]
            func tokens(_ key: String) -> Int? { ((usage?[key] as? [String: Any])?["totalTokens"] as? NSNumber)?.intValue }
            guard let total = tokens("total") else { return [] }
            if tokensBefore == nil, case let (before, false) = total.subtractingReportingOverflow(tokens("last") ?? 0) {
                tokensBefore = before
            }
            guard let before = tokensBefore, case let (turn, false) = total.subtractingReportingOverflow(before) else { return [] }
            return [.usage(turn)]
        case "item/reasoning/summaryTextDelta", "item/reasoning/textDelta", "item/reasoning/summaryPartAdded":
            return [.working]
        case "turn/completed":
            let turn = params["turn"] as? [String: Any] ?? [:]
            (turnStarted, turnID, interruptPending, messageItem) = (false, nil, false, nil)
            switch turn["status"] as? String {
            case "interrupted":
                return [.result(error: false, interrupted: true, text: "", status: nil)]
            case "failed":
                return [.failed(Self.error(turn["error"] as? [String: Any] ?? [:]), endsProcess: false)]
            default:
                return [.result(error: false, interrupted: false, text: "", status: nil)]
            }
        default:
            return [.other]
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
            return ([], [Self.line(["method": "initialized"]), request(.config, "config/read", ["cwd": directory.path])])
        case .config:
            guard failure == nil, let read = result?["config"] as? [String: Any] else {
                return ([.failed(.notWebOnly, endsProcess: true)], [])
            }
            config = Self.mcpServersOff(read, keeping: mcp)
            if let threadID {
                return ([], [request(.resume, "thread/resume", threadParams.merging(["threadId": threadID]) { $1 })])
            }
            return ([], [startThread()])
        case .resume:
            if let failure {
                if failure == .signedOut { return ([.failed(failure, endsProcess: true)], []) }
                return ([], [startThread()])
            }
            let thread = result?["thread"] as? [String: Any]
            let named = thread?["name"] as? String == SessionAgent.sessionName
            return becameReady(naming: !named)
        case .start:
            if let failure { return ([.failed(failure, endsProcess: true)], []) }
            guard let id = (result?["thread"] as? [String: Any])?["id"] as? String, !id.isEmpty else {
                return ([.failed(.failed("No thread id"), endsProcess: true)], [])
            }
            threadID = id
            let (events, replies) = becameReady(naming: true)
            return ([.sessionID(id)] + events, replies)
        case .name, .interrupt:
            return ([], [])
        case .turn:
            if let failure {
                (turnStarted, interruptPending) = (false, false)
                return ([.failed(failure, endsProcess: false)], [])
            }
            guard turnStarted, let id = (result?["turn"] as? [String: Any])?["id"] as? String else { return ([], []) }
            turnID = id
            if interruptPending {
                interruptPending = false
                return ([], interrupt())
            }
            return ([], [])
        }
    }

    private func becameReady(naming: Bool) -> (events: [ClaudeSession.Event], replies: [Data]) {
        ready = true
        let name =
            naming && threadID != nil
            ? [request(.name, "thread/name/set", ["threadId": threadID ?? "", "name": SessionAgent.sessionName])] : []
        guard let text = queued else { return ([.started], name) }
        let images = queuedImages
        (queued, queuedImages) = (nil, [])
        if queuedCancelled { return ([.started, .result(error: false, interrupted: true, text: "", status: nil)], name) }
        return ([.started], name + [turn(text, images: images)])
    }

    private func startThread() -> Data {
        request(.start, "thread/start", threadParams)
    }

    private func turn(_ text: String, images: [PromptImage]) -> Data {
        (turnStarted, turnID, interruptPending, messageItem, tokensBefore) = (true, nil, false, nil, nil)
        let input: [[String: Any]] = images.map { ["type": "image", "url": $0.dataURL] } + [["type": "text", "text": text]]
        return request(.turn, "turn/start", ["threadId": threadID ?? "", "input": input])
    }

    private func request(_ kind: Request, _ method: String, _ params: [String: Any]) -> Data {
        serial += 1
        requests[serial] = kind
        return Self.line(["id": serial, "method": method, "params": params])
    }

    static func line(_ object: [String: Any]) -> Data { ClaudeSession.line(object) }

    static func error(_ error: [String: Any]) -> ClaudeSessionError {
        let message = error["message"] as? String ?? ""
        let info = error["codexErrorInfo"] as? String
        let text = message.lowercased()
        if info == "unauthorized" || text.contains("not logged in") || text.contains("unauthorized") || text.contains("codex login") {
            return .signedOut
        }
        if info == "usageLimitExceeded" || info == "sessionBudgetExceeded" { return .limitReached(message) }
        return .failed(message)
    }
}
