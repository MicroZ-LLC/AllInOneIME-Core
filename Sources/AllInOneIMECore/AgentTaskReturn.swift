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
        if let last = name.last, let opening = Self.closingBrackets[last], let start = name.lastIndex(of: opening), start > name.startIndex {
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
        return [Group(title: tr("放回输入框", "Back to the message box"), rows: returning),
                Group(title: tr("其他后台任务", "Other background tasks"), rows: others)].filter { !$0.rows.isEmpty }
    }

    static func returningFirst<Task>(_ tasks: [Task], _ returns: (Task) -> AgentTaskReturn?) -> [Task] {
        tasks.filter { returns($0) != nil } + tasks.filter { returns($0) == nil }
    }
}

extension SessionTasks {
    public static func agentRows(_ agents: [(session: AgentSession, reply: String?)],
                                 returns: [String: AgentTaskReturn] = [:]) -> [SearchResult] {
        AgentTaskList.returningFirst(agents) { returns[$0.session.shortID] }.map { session, reply in
            let mark = session.progress == .done ? "✓" : session.progress == .needsYou ? "⚠︎" : "…"
            var row = SearchResult(name: "\(mark) \(session.name ?? session.shortID)", path: SearchResult.agentPrefix + session.shortID,
                                   detail: reply)
            row.note = returns[session.shortID]?.line
            return row
        }
    }
}
