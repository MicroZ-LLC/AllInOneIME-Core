import Foundation

public struct AgentTaskReturn: Equatable, Sendable {
    public enum Stage: Equatable, Sendable { case working, waiting, putIn }

    private let chat: String?
    public let stage: Stage

    private init(chat: String?, stage: Stage) { (self.chat, self.stage) = (chat, stage) }

    public init(to place: AgentPlace) { self.init(chat: place.chat, stage: .working) }

    public var waiting: AgentTaskReturn { AgentTaskReturn(chat: chat, stage: .waiting) }
    public static let putIn = AgentTaskReturn(chat: nil, stage: .putIn)

    public var line: String {
        switch (stage, chat) {
        case (.putIn, _): return tr("已放回原来的输入框", "Back in its message box")
        case let (.working, chat?): return tr("做完放回「\(chat)」", "Comes back to \u{201C}\(chat)\u{201D}")
        case (.working, nil): return tr("做完放回原来的输入框", "Comes back to its message box")
        case let (.waiting, chat?): return tr("做完了，等你回到「\(chat)」", "Done; waits for you in \u{201C}\(chat)\u{201D}")
        case (.waiting, nil): return tr("做完了，等你回到原来的输入框", "Done; waits for you at its message box")
        }
    }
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
        public let title: String?
        public let rows: [AgentTaskRow]
        public var id: String { title ?? "" }
    }

    public static func groups(_ rows: [AgentTaskRow]) -> [Group] {
        let (returning, others) = (rows.filter { $0.returns != nil }, rows.filter { $0.returns == nil })
        guard !returning.isEmpty else { return rows.isEmpty ? [] : [Group(title: nil, rows: rows)] }
        return [
            Group(title: tr("放回输入框", "Back to the message box"), rows: returning),
            Group(title: tr("其他后台任务", "Other background tasks"), rows: others),
        ].filter { !$0.rows.isEmpty }
    }

    static func returningFirst<Task>(_ tasks: [Task], _ returns: (Task) -> AgentTaskReturn?) -> [Task] {
        tasks.filter { returns($0) != nil } + tasks.filter { returns($0) == nil }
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
        returns: [String: AgentTaskReturn] = [:]
    ) -> [SearchResult] {
        AgentTaskList.returningFirst(agents) { returns[$0.session.shortID] }.map { session, reply in
            var row = SearchResult(
                name: "\(AgentTaskMark(session).rawValue) \(session.name ?? session.shortID)",
                path: SearchResult.agentPrefix + session.shortID,
                detail: reply)
            row.note = session.isCutShort ? AgentTaskMark.cutShortLine(reply) : returns[session.shortID]?.line
            return row
        }
    }
}
