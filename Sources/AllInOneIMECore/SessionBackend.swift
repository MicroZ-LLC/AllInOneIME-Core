import Foundation

public protocol SessionBackend: Sendable {
    var agent: SessionAgent { get }
    var directory: URL { get }
    var files: [SessionFile] { get }
    var usesProviderSettings: Bool { get }
    var retryTogglesResume: Bool { get }
    func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String]
    func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver
    func effective(_ web: SessionWeb) -> SessionWeb?
    var environment: [String: String] { get }
    func environment(for web: SessionWeb) -> [String: String]
    func signedIn(environment: [String: String], home: URL) -> Bool?
    func availabilityArguments(settings: URL?) -> [String]
    var availabilityInput: [Data] { get }
    func signedIn(line: Data) -> Bool?
    func signedIn(status: Int32, output: Data) -> Bool?
    func terminalArguments(program: String, sessionID: String, agentSessionID: String?, resume: Bool, followUp: Bool) -> [String]
    func mcpFiles(_ mcp: SessionMCP) -> [SessionFile]
    func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb, mcp: SessionMCP, directory: URL) -> [String]
    func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb,
                mcp: SessionMCP) -> any SessionDriver
}

extension SessionBackend {
    public func effective(_ web: SessionWeb) -> SessionWeb? {
        if case .only = web { return .only([]) }
        return .open
    }

    public var environment: [String: String] { [:] }
    public func environment(for web: SessionWeb) -> [String: String] { environment }
    public func mcpFiles(_ mcp: SessionMCP) -> [SessionFile] { [] }

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb, mcp: SessionMCP,
                          directory: URL) -> [String] {
        arguments(sessionID: sessionID, resume: resume, settings: settings, web: web)
    }

    public func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb,
                       mcp: SessionMCP) -> any SessionDriver {
        driver(sessionID: sessionID, agentSessionID: agentSessionID, resume: resume, directory: directory, web: web)
    }

    public func signedIn(environment: [String: String], home: URL) -> Bool? { nil }
    public var availabilityInput: [Data] { [] }
    public func signedIn(line: Data) -> Bool? { nil }
}

public struct SessionFile: Equatable, Sendable {
    public var path: String
    public var content: String
    public var earlier: [String] = []
    public var enforced = false

    public init(path: String, content: String, earlier: [String] = [], enforced: Bool = false) {
        self.path = path
        self.content = content
        self.earlier = earlier
        self.enforced = enforced
    }
}

extension Array where Element == SessionFile {
    func kept(in directory: URL) -> Bool {
        allSatisfy { file in (try? Data(contentsOf: directory.appendingPathComponent(file.path))) == Data(file.content.utf8) }
    }
}

public protocol SessionDriver: AnyObject {
    func opening() -> [Data]
    func message(_ text: String, images: [PromptImage]) -> [Data]
    func interrupt() -> [Data]
    func received(_ line: Data) -> (events: [ClaudeSession.Event], replies: [Data])
    func newConversation() -> [Data]?
    func refusal() -> ClaudeSessionError?
}

extension SessionDriver {
    public func newConversation() -> [Data]? { nil }
    public func refusal() -> ClaudeSessionError? { nil }
}

extension ClaudeSession {
    static func tokens(_ counts: [Int]) -> Int? {
        var sum = 0
        for count in counts {
            guard count >= 0 else { return nil }
            let (next, overflow) = sum.addingReportingOverflow(count)
            guard !overflow else { return nil }
            sum = next
        }
        return counts.isEmpty ? nil : sum
    }
}

public struct ClaudeCodeBackend: SessionBackend {
    public init() {}

    public var agent: SessionAgent { .claude }
    public var directory: URL { ClaudeSession.directory }
    public var files: [SessionFile] { ClaudeSession.files }
    public var usesProviderSettings: Bool { true }
    public var retryTogglesResume: Bool { true }

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb) -> [String] {
        ClaudeSession.arguments(sessionID: sessionID, resume: resume, settings: settings, web: web)
    }

    public func mcpFiles(_ mcp: SessionMCP) -> [SessionFile] {
        [SessionFile(path: ClaudeSession.mcpFile, content: mcp.isEmpty ? "" : mcp.claudeConfig)]
    }

    public func arguments(sessionID: String, resume: Bool, settings: URL?, web: SessionWeb, mcp: SessionMCP,
                          directory: URL) -> [String] {
        ClaudeSession.arguments(sessionID: sessionID, resume: resume, settings: settings, web: web, mcp: mcp,
                                mcpConfig: directory.appendingPathComponent(ClaudeSession.mcpFile))
    }

    public func driver(sessionID: String, agentSessionID: String?, resume: Bool, directory: URL, web: SessionWeb) -> any SessionDriver {
        ClaudeStreamDriver()
    }

    public func effective(_ web: SessionWeb) -> SessionWeb? { web }

    public func availabilityArguments(settings: URL?) -> [String] { ClaudeSession.authStatusArguments(settings: settings) }

    public func signedIn(status: Int32, output: Data) -> Bool? { ClaudeSession.signedIn(authStatus: output) }

    public func terminalArguments(program: String, sessionID: String, agentSessionID: String?, resume: Bool,
                                  followUp: Bool) -> [String] {
        ClaudeSession.terminalArguments(claude: program, sessionID: sessionID, resume: resume) + (followUp ? ["--"] : [])
    }
}

final class ClaudeStreamDriver: SessionDriver {
    private var interrupts = 0

    func opening() -> [Data] { [] }

    func message(_ text: String, images: [PromptImage]) -> [Data] { [ClaudeSession.userMessage(text, images: images)] }

    func interrupt() -> [Data] {
        interrupts += 1
        return [ClaudeSession.interrupt(requestID: "interrupt-\(interrupts)")]
    }

    func received(_ line: Data) -> (events: [ClaudeSession.Event], replies: [Data]) {
        let event = ClaudeSession.event(line)
        if event == .other, !Self.isStreamJSON(line) { return ([], []) }
        if case let .permissionRequest(id) = event { return ([event], [ClaudeSession.deny(requestID: id)]) }
        if case .result = event, let tokens = ClaudeSession.usage(line) { return ([.usage(tokens), event], []) }
        return ([event], [])
    }

    private static func isStreamJSON(_ line: Data) -> Bool {
        (try? OutsideJSON.object(with: line) as? [String: Any])?["type"] is String
    }
}
