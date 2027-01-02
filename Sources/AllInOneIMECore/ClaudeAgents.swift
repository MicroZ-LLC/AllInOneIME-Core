import Foundation

public enum ClaudeAgents {
    public static func startArguments(_ prompt: String) -> [String] { ["--bg", "--", prompt] }
    public static let listArguments = ["agents", "--json", "--all"]

    public static func openArguments(_ session: AgentSession, isRunning: Bool) -> (arguments: [String], directory: String?) {
        isRunning ? (["attach", session.shortID], nil) : (["--resume", session.sessionId], session.cwd)
    }

    public static func startedID(in output: String) -> String? {
        let clean = output.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        guard let range = clean.range(of: #"backgrounded\s*·\s*([0-9a-f]{6,})"#, options: .regularExpression) else { return nil }
        return clean[range].components(separatedBy: CharacterSet(charactersIn: "· ")).last { !$0.isEmpty }
    }

    public static func sessions(from data: Data) -> [AgentSession] {
        ((try? JSONDecoder().decode([AgentSession].self, from: data)) ?? []).filter { $0.kind == "background" }.map { session in
            var named = session
            named.name = session.name.map(AgentPlace.question(inName:))
            return named
        }
    }

    public static func projectFolder(for cwd: String) -> String {
        String(cwd.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
    }

    public static var projectsRoot: URL {
        CorePaths.home.appendingPathComponent(".claude/projects", isDirectory: true)
    }

    public static func lastReply(sessionId: String, cwd: String?, root: URL = projectsRoot) -> String? {
        transcript(sessionId: sessionId, cwd: cwd, root: root).flatMap {
            AgentReplyCache.lastReply(tailOf: $0, bytes: AgentReplyCache.tailBytes)
        }
    }

    public static func transcript(sessionId: String, cwd: String?, root: URL = projectsRoot) -> URL? {
        let fm = FileManager.default
        let name = "\(sessionId).jsonl"
        if let cwd {
            let file = root.appendingPathComponent(projectFolder(for: cwd)).appendingPathComponent(name)
            if fm.fileExists(atPath: file.path) { return file }
        }
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.lazy.map { $0.appendingPathComponent(name) }.first { fm.fileExists(atPath: $0.path) }
    }

    public static func lastReply(in transcript: String) -> String? {
        for line in transcript.split(separator: "\n").reversed() {
            guard line.contains("\"assistant\""),
                let object = try? OutsideJSON.object(with: Data(line.utf8)) as? [String: Any],
                object["type"] as? String == "assistant",
                let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]]
            else { continue }
            let parts = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }
            let joined = parts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { return joined }
        }
        return nil
    }
}

public struct AgentSession: Codable, Equatable, Sendable {
    public var id: String?
    public var pid: Int?
    public var sessionId: String
    public var name: String?
    public var kind: String?
    public var status: String?
    public var state: String?
    public var startedAt: Double?
    public var cwd: String?
    public var openTurn: String?
    public var lastTurn: String?

    public init(
        id: String? = nil, pid: Int? = nil, sessionId: String, name: String? = nil, kind: String? = "background",
        status: String? = nil, state: String? = nil, startedAt: Double? = nil, cwd: String? = nil
    ) {
        self.id = id
        self.pid = pid
        self.sessionId = sessionId
        self.name = name
        self.kind = kind
        self.status = status
        self.state = state
        self.startedAt = startedAt
        self.cwd = cwd
    }

    public var shortID: String { id ?? String(sessionId.prefix(8)) }

    public enum Progress: Equatable, Sendable {
        case working, done, needsYou
    }

    public var progress: Progress {
        switch state?.lowercased() {
        case "done", "completed", "finished", "failed", "error", "errored", "cancelled", "canceled", "killed", "stopped",
            "exited":
            return .done
        case "working", "running", "starting", "queued", nil: return .working
        default: return .needsYou
        }
    }

    public var isCutShort: Bool {
        ["failed", "error", "errored", "cancelled", "canceled", "killed", "stopped"].contains(state?.lowercased() ?? "")
    }

    public func endedTitle(asked prompt: String) -> String {
        (isCutShort ? tr("Claude 没做完：", "Claude didn't finish: ") : tr("Claude 完成了：", "Claude is done: ")) + (name ?? prompt)
    }
}

public struct AgentWatch: Codable, Equatable, Sendable {
    public struct Task: Codable, Equatable, Sendable {
        public var id: String
        public var prompt: String
        public var started: Date
        public var toldWaiting = false
        public var toldTurn: String?
        public var restsOnReply: Bool?

        public init(id: String, prompt: String, started: Date = Platform.current.clock.now) {
            self.id = id
            self.prompt = prompt
            self.started = started
        }

        func isDone(by session: AgentSession) -> Bool { session.shortID == id || session.sessionId.hasPrefix(id) }
    }

    public enum Event: Equatable, Sendable {
        case done(Task, AgentSession)
        case needsYou(Task, AgentSession)
    }

    public var tasks: [Task] = []

    public init() {}

    public var isEmpty: Bool { tasks.isEmpty }

    public mutating func add(_ task: Task) { tasks.append(task) }

    public var allWaiting: Bool { tasks.allSatisfy(\.toldWaiting) }

    public mutating func update(with sessions: [AgentSession], now: Date = Platform.current.clock.now) -> [Event] {
        var events: [Event] = []
        var kept: [Task] = []
        for var task in tasks {
            guard let session = sessions.first(where: task.isDone) else {
                if now.timeIntervalSince(task.started) < 60 { kept.append(task) }
                continue
            }
            switch session.progress {
            case .done:
                let ended = session.openTurn ?? session.lastTurn
                if ended == nil || ended != task.toldTurn { events.append(.done(task, session)) }
                guard let turn = session.openTurn else { continue }
                (task.toldWaiting, task.toldTurn, task.restsOnReply) = (true, turn, true)
                if now.timeIntervalSince(task.started) < 86400 { kept.append(task) }
            case .needsYou:
                let stoppedSinceReply = task.restsOnReply == true ? session.status.map { $0 == "waiting" } : nil
                if stoppedSinceReply ?? !task.toldWaiting {
                    events.append(.needsYou(task, session))
                    task.restsOnReply = nil
                }
                task.toldWaiting = true
                if now.timeIntervalSince(task.started) < 86400 { kept.append(task) }
            case .working:
                task.toldWaiting = false
                if now.timeIntervalSince(task.started) < 86400 { kept.append(task) }
            }
        }
        tasks = kept
        return events
    }
}
