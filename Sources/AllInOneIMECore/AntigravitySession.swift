import Foundation

public struct AntigravityBackend: SessionBackend {
    public var acp: ACPBackend
    public var model: String

    public init(
        base: URL? = nil, model: String = Self.fastModel,
        signIn: @escaping @Sendable (_ environment: [String: String], _ home: URL) -> Bool = Self.signedIn
    ) {
        acp = ACPBackend(
            agent: .antigravity, folderName: "antigravity-session",
            launch: ["acp", "--agent", Self.agentName, "--disable-telemetry"],
            offlineLaunch: ["acp", "--agent", Self.offlineAgentName, "--disable-telemetry"],
            files: [
                SessionFile(path: ".agents/agents/\(Self.agentName).md", content: Self.agent, enforced: true),
                SessionFile(path: ".agents/agents/\(Self.offlineAgentName).md", content: Self.offlineAgent, enforced: true),
                SessionFile(
                    path: ".agents/\(AntigravityGate.current.file)", content: AntigravityGate.current.content,
                    earlier: AntigravityGate.current.earlier, enforced: true),
            ],
            availability: [], resume: ["--conversation"], start: [], followUp: ["-i"], base: base,
            environment: [Self.sessionVariable: "antigravity"], signIn: signIn)
        self.model = model
    }

    public static let fastModel = "gemini-3.8-flash-low"
    public static let agentName = "allinoneime"
    public static let offlineAgentName = "allinoneime-offline"
    public static let webTools: Set<String> = ["search_web"]
    public static let sessionVariable = "ALLINONEIME_SESSION"
    public static let offlineSessionValue = "antigravity-offline"
    static let gateFile = "allinoneime-web-only.sh"

    public static let agent = """
        ---
        name: \(agentName)
        description: The input method's own session. Answers questions; may search the web, nothing else.
        tools:
          - search_web
        mcpServers: []
        mainAgent: true
        subagent: false
        model: inherit
        ---
        # System Prompt

        \(ClaudeSession.instructions)

        \(Prompt.sessionDraftsRule)
        """

    public static let offlineAgent = """
        ---
        name: \(offlineAgentName)
        description: The input method's own session, for a question with text the user didn't type. No tools.
        tools: []
        mcpServers: []
        mainAgent: true
        subagent: false
        model: inherit
        ---
        # System Prompt

        \(ClaudeSession.instructions)

        \(Prompt.sessionDraftsRule)
        """

    public static func hooks(in directory: URL) -> String { hooks(in: directory, gate: .current) }

    static func hooks(in directory: URL, gate: AntigravityGate) -> String {
        let path = directory.appendingPathComponent(".agents/\(gate.file)").path
        let command = AIConfig.JSONValue.string(gate.command(path)).json
        return """
            {
              "allinoneime-web-only": {
                "PreToolUse": [
                  {"matcher": "*", "hooks": [{"type": "command", "command": \(command), "timeout": 10}]}
                ]
              }
            }

            """
    }

    static let earlierHooks = [
        """
        {
          "allinoneime-web-only": {
            "PreToolUse": [
              {"matcher": "*", "hooks": [{"type": "command", "command": "/bin/sh ./\(gateFile)", "timeout": 10}]}
            ]
          }
        }

        """
    ]

    public static let gate = """
        #!/bin/sh
        # AllInOneIME's own Antigravity session may search the web, nothing else (agy acp in this folder, with
        # \(sessionVariable) set); when set to \(offlineSessionValue), no tool is allowed at all. In Terminal
        # (agy as you set it up) this decides nothing: "allow" hands the call on to agy's own rules.
        name=$(/usr/bin/plutil -extract toolCall.name raw -o - - 2>/dev/null)
        if [ -z "${\(sessionVariable):-}" ]; then
          echo '{"decision":"allow"}'
        elif [ "${\(sessionVariable)}" = "\(offlineSessionValue)" ]; then
          echo '{"decision":"deny","reason":"In this session no tools are allowed."}'
        elif [ "$name" = "search_web" ]; then
          echo '{"decision":"allow"}'
        else
          echo '{"decision":"deny","reason":"In this session only searching the web is allowed."}'
        fi

        """

    static let earlierGates = [
        """
        #!/bin/sh
        # AllInOneIME's own Antigravity session may search the web, nothing else (agy acp in this folder, with
        # \(sessionVariable) set). In Terminal (agy as you set it up) this says nothing.
        name=$(/usr/bin/plutil -extract toolCall.name raw -o - - 2>/dev/null)
        if [ -z "${\(sessionVariable):-}" ]; then
          echo '{"decision":"ask"}'
        elif [ "$name" = "search_web" ]; then
          echo '{"decision":"allow"}'
        else
          echo '{"decision":"deny","reason":"In this session only searching the web is allowed."}'
        fi

        """
    ]

    public static func signedIn(environment: [String: String], home: URL) -> Bool {
        signedIn(environment: environment, home: home, keychain: keychainSignIn)
    }

    static func signedIn(environment: [String: String], home: URL, keychain: () -> Bool) -> Bool {
        let settings = home.appendingPathComponent(".gemini/antigravity-cli/settings.json")
        let object =
            (try? Data(contentsOf: settings))
            .flatMap { try? OutsideJSON.object(with: $0) as? [String: Any] } ?? [:]
        if object["gcp"] != nil { return true }
        if object["modelProvider"] as? String == "gemini" {
            return !(environment["GEMINI_API_KEY"] ?? "").isEmpty || !(environment["GOOGLE_API_KEY"] ?? "").isEmpty
        }
        return keychain()
    }

    static func keychainSignIn() -> Bool {
        #if canImport(Security)
        return loginKeychainHasSignIn()
        #elseif os(Windows)
        return credentialManagerHasSignIn()
        #else
        return false
        #endif
    }

    public var agent: SessionAgent { acp.agent }
    public var directory: URL { acp.directory }
    public var files: [SessionFile] {
        acp.files + [
            SessionFile(
                path: ".agents/hooks.json", content: Self.hooks(in: directory),
                earlier: Self.earlierHooks, enforced: true)
        ]
    }
    public var usesProviderSettings: Bool { false }
    public var retryTogglesResume: Bool { false }
    public var environment: [String: String] { acp.environment }
    public func environment(for web: SessionWeb) -> [String: String] {
        var env = acp.environment
        if web != .open { env[Self.sessionVariable] = Self.offlineSessionValue }
        return env
    }

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String] {
        acp.arguments(sessionID: sessionID, resume: resume, settings: settings, web: web)
    }

    public func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver {
        AntigravityDriver(
            ACPDriver(directory: directory, agentSessionID: agentSessionID, mode: nil), model: model,
            tools: web == .open ? Self.webTools : [], directory: directory,
            permissionFiles: files.filter(\.enforced))
    }

    public func effective(_ web: SessionWeb) -> SessionWeb? { acp.effective(web) }
    public func availabilityArguments(settings: URL?) -> [String] { [] }
    public func signedIn(environment: [String: String], home: URL) -> Bool? { acp.signedIn(environment: environment, home: home) }
    public func signedIn(status: Int32, output: Data) -> Bool? { status == 0 }

    public func terminalArguments(
        program: String, sessionID: String, agentSessionID: String?, resume: Bool,
        followUp: Bool
    ) -> [String] {
        acp.terminalArguments(
            program: program, sessionID: sessionID, agentSessionID: agentSessionID, resume: resume,
            followUp: followUp)
    }
}

final class AntigravityDriver: SessionDriver {
    private let inner: ACPDriver
    private let model: String
    private let tools: Set<String>
    private let directory: URL
    private let permissionFiles: [SessionFile]
    private var sent: [Int: (method: String, session: String?)] = [:]
    private var serial = 0
    private var setting: String?
    private var heldEvents: [ClaudeSession.Event] = []
    private var heldLines: [Data] = []
    private var loading = false

    init(_ inner: ACPDriver, model: String, tools: Set<String>, directory: URL, permissionFiles: [SessionFile]) {
        self.inner = inner
        self.model = model
        self.tools = tools
        self.directory = directory
        self.permissionFiles = permissionFiles
    }

    func opening() -> [Data] { pass(inner.opening()) }
    func message(_ text: String, images: [PromptImage]) -> [Data] { pass(inner.message(text, images: images)) }
    func interrupt() -> [Data] { pass(inner.interrupt()) }
    func newConversation() -> [Data]? { inner.newConversation().map(pass) }
    func refusal() -> ClaudeSessionError? { permissionFiles.kept(in: directory) ? nil : .notWebOnly }

    func received(_ line: Data) -> (events: [ClaudeSession.Event], replies: [Data]) {
        let object = (try? OutsideJSON.object(with: line)) as? [String: Any] ?? [:]
        if let setting, object["method"] == nil, object["id"] as? String == setting {
            self.setting = nil
            let (events, lines) = (heldEvents, heldLines)
            (heldEvents, heldLines) = ([], [])
            return (events, lines)
        }
        if !loading, strayTool(object) {
            return ([.failed(.notWebOnly, endsProcess: true)], [])
        }
        let request = object["method"] == nil ? (object["id"] as? Int).flatMap { sent.removeValue(forKey: $0) } : nil
        let opened = request.map { $0.method == "session/new" || $0.method == "session/load" } == true
        if request?.method == "session/load" { loading = false }
        if opened, let refusal = refusal() { return ([.failed(refusal, endsProcess: true)], []) }
        let (events, replies) = inner.received(line)
        let lines = pass(replies)
        if setting != nil {
            heldEvents += events
            heldLines += lines
            return ([], [])
        }
        guard opened, let result = object["result"] as? [String: Any],
            let sessionID = result["sessionId"] as? String ?? request?.session,
            let model = Self.model(model, in: result)
        else { return (events, lines) }
        serial += 1
        let id = "agy-model-\(serial)"
        setting = id
        (heldEvents, heldLines) = (events, lines)
        return (
            [],
            [
                ClaudeSession.line([
                    "jsonrpc": "2.0", "id": id, "method": "session/set_model",
                    "params": ["sessionId": sessionID, "modelId": model],
                ])
            ]
        )
    }

    private func pass(_ lines: [Data]) -> [Data] {
        for line in lines {
            guard let object = (try? OutsideJSON.object(with: line)) as? [String: Any],
                let id = object["id"] as? Int, let method = object["method"] as? String
            else { continue }
            sent[id] = (method, (object["params"] as? [String: Any])?["sessionId"] as? String)
            if method == "session/load" { loading = true }
        }
        guard setting == nil else {
            heldLines += lines
            return []
        }
        return lines
    }

    private func strayTool(_ object: [String: Any]) -> Bool {
        guard object["method"] as? String == "session/update",
            let update = (object["params"] as? [String: Any])?["update"] as? [String: Any],
            ["tool_call", "tool_call_update"].contains(update["sessionUpdate"] as? String ?? ""),
            update["status"] as? String == "completed"
        else { return false }
        return !tools.contains(update["name"] as? String ?? update["title"] as? String ?? "")
    }

    static func model(_ preferred: String, in result: [String: Any]) -> String? {
        guard let models = (result["models"] as? [String: Any])?["availableModels"] as? [[String: Any]] else {
            return preferred
        }
        let ids = models.compactMap { $0["modelId"] as? String }
        if ids.contains(preferred) { return preferred }
        return ids.first { $0.lowercased().contains("flash") && $0.lowercased().contains("low") }
    }
}

extension Config {
    @discardableResult
    public static func migrateGeminiCLISession(at url: URL = defaultURL, antigravityInstalled: () -> Bool) throws -> Bool {
        AIConfig.fileLock.lock(); defer { AIConfig.fileLock.unlock() }
        guard let data = try? Data(contentsOf: url),
            let file = (try? OutsideJSON.object(with: data)) as? [String: Any],
            file["questionBackend"] as? String == QuestionBackend.geminiCLISession
        else { return false }
        let old = try load(from: url)
        var new = old
        new.questionBackend = antigravityInstalled() ? .antigravitySession : nil
        try AIConfig.writing(new, from: old, keys: ["questionBackend"], at: url)
        return true
    }
}

extension SessionAgent {
    @available(*, deprecated, message: "Gemini CLI's session is Antigravity's now")
    public static let gemini = SessionAgent.antigravity
}

extension QuestionBackend {
    @available(*, deprecated, message: "Gemini CLI's session is Antigravity's now")
    public static let geminiSession = QuestionBackend.antigravitySession
}

extension ACPBackend {
    @available(*, deprecated, message: "Gemini CLI's session is Antigravity's now (AntigravityBackend)")
    public static var gemini: ACPBackend { AntigravityBackend().acp }
}
