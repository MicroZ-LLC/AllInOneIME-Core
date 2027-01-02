import Foundation

public struct AgentTaskReturn: Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case working, waiting, putIn }

    private let chat: String?
    public private(set) var isMail = false
    public private(set) var stage: Stage

    private init(chat: String?, stage: Stage) { (self.chat, self.stage) = (chat, stage) }

    public init(to place: AgentPlace) {
        self.init(chat: place.isMail ? nil : place.chat, stage: .working)
        isMail = place.isMail
    }

    public var waiting: AgentTaskReturn { at(.waiting) }
    public var putIn: AgentTaskReturn { at(.putIn) }
    public static let putIn = AgentTaskReturn(chat: nil, stage: .putIn)

    private func at(_ stage: Stage) -> AgentTaskReturn {
        var now = self
        now.stage = stage
        return now
    }

    private var lineInMail: String {
        switch stage {
        case .putIn: return tr("已放回原来的邮件", "Back in its email")
        case .working: return tr("做完放回原来的邮件", "Comes back to its email")
        case .waiting: return tr("做完了，等你回到原来的邮件", "Done; waits for you at its email")
        }
    }

    public var line: String { isMail ? lineInMail : lineInChat }

    private var lineInChat: String {
        switch (stage, chat) {
        case let (.putIn, chat?): return tr("已放回「\(chat)」", "Back in \u{201C}\(chat)\u{201D}")
        case (.putIn, nil): return tr("已放回原来的输入框", "Back in its message box")
        case let (.working, chat?): return tr("做完放回「\(chat)」", "Comes back to \u{201C}\(chat)\u{201D}")
        case (.working, nil): return tr("做完放回原来的输入框", "Comes back to its message box")
        case let (.waiting, chat?): return tr("做完了，等你回到「\(chat)」", "Done; waits for you in \u{201C}\(chat)\u{201D}")
        case (.waiting, nil): return tr("做完了，等你回到原来的输入框", "Done; waits for you at its message box")
        }
    }
}

extension AgentSession.Progress {
    public var isAnsweredInTerminal: Bool { self == .needsYou }
}

extension AgentTaskRow {
    public var goesBack: Bool { askedIn != nil && !progress.isAnsweredInTerminal }
}

extension AgentPlace {
    private static let closingBrackets: [Character: Character] = [")": "(", "）": "（"]

    var chat: String? {
        guard let title = place.window?.components(separatedBy: " - "), title.count > 1 else { return nil }
        var name = title[0].drop { !$0.isLetter && !$0.isNumber }
        if let last = name.last, let opening = Self.closingBrackets[last], let start = name.lastIndex(of: opening), start > name.startIndex
        {
            name = name[..<start]
        }
        let chat = name.trimmingCharacters(in: .whitespaces)
        return chat.isEmpty ? nil : chat
    }
}

extension AgentTaskList {
    public struct Group: Equatable, Sendable, Identifiable {
        public enum Kind: Equatable, Sendable { case returning, others }

        public let kind: Kind
        public let rows: [AgentTaskRow]
        public let shown: Int
        public var id: Kind { kind }

        public var title: String {
            switch kind {
            case .returning: return tr("放回输入框", "Back to the message box")
            case .others: return tr("其他后台任务", "Other background tasks")
            }
        }

        public var heading: String { rows.count > shown ? "\(title) · \(rows.count)" : title }

        public func emptyLine(agentRunsInBackground: Bool) -> String {
            kind == .returning && agentRunsInBackground
                ? tr(
                    "在 Slack 的输入框或 Outlook 的邮件里用 @agent，结果会放回那里",
                    "Use @agent in a Slack message box or an Outlook email, and its result goes back there")
                : tr("现在没有", "None right now")
        }
    }

    public static func groups(_ rows: [AgentTaskRow], matching query: String = "") -> [Group] {
        let found = matching(rows, query)
        guard !found.isEmpty else { return [] }
        let (returning, others) = (found.filter { $0.returns != nil }, found.filter { $0.returns == nil })
        let returningShown = min(returning.count, max(shown - others.count, returningShownAtLeast))
        let groups = [
            Group(kind: .returning, rows: returning, shown: returningShown),
            Group(kind: .others, rows: others, shown: min(others.count, shown - returningShown)),
        ]
        return query.allSatisfy(\.isWhitespace) ? groups : groups.filter { !$0.rows.isEmpty }
    }

    private static let returningShownAtLeast = 2

    static func returningFirst<Task>(_ tasks: [Task], _ progress: (Task) -> AgentSession.Progress, _ returns: (Task) -> AgentTaskReturn?)
        -> [Task]
    {
        let ordered = [AgentSession.Progress.needsYou, .working, .done].flatMap { stage in tasks.filter { progress($0) == stage } }
        return ordered.filter { returns($0) != nil } + ordered.filter { returns($0) == nil }
    }
}

enum AgentTaskMark: String, CaseIterable {
    case done = "✓"
    case cutShort = "✕"
    case needsYou = "⚠︎"
    case working = "…"

    init(_ session: AgentSession) {
        switch session.progress {
        case .done: self = session.isCutShort ? .cutShort : .done
        case .needsYou: self = .needsYou
        case .working: self = .working
        }
    }

    var icon: IconToken {
        switch self {
        case .done: return .progress(.done)
        case .cutShort: return .cutShort
        case .needsYou: return .progress(.needsYou)
        case .working: return .progress(.working)
        }
    }

    static func cutShortLine(_ reply: String?) -> String {
        let told = tr("没做完", "Didn't finish")
        guard let reply, !reply.isEmpty else { return told }
        return told + " · " + reply
    }
}

extension AgentTaskRow {
    public var line: String? { isCutShort ? AgentTaskMark.cutShortLine(reply) : returns?.line ?? reply }
}

extension SessionTasks {
    public static func agentRows(
        _ agents: [(session: AgentSession, reply: String?)],
        returns: [String: AgentTaskReturn] = [:], spots: Set<String> = []
    ) -> [SearchResult] {
        AgentTaskList.returningFirst(agents, \.session.progress) { returns[$0.session.shortID] }.map { session, reply in
            var row = SearchResult(
                name: "\(AgentTaskMark(session).rawValue) \(session.name ?? session.shortID)",
                path: SearchResult.agentPrefix + session.shortID,
                detail: reply)
            row.note = session.isCutShort ? AgentTaskMark.cutShortLine(reply) : returns[session.shortID]?.line
            row.goesBack = spots.contains(session.shortID) && !session.progress.isAnsweredInTerminal
            return row
        }
    }
}
