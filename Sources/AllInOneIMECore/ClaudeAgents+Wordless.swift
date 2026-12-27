import Foundation

extension ClaudeAgents {
    public static func currentSessions(from output: String, root: URL = projectsRoot) async -> [AgentSession] {
        await Task.detached(priority: .userInitiated) {
            sessions(from: Data(output.utf8)).map { asItsTranscriptTells($0, root: root) }
        }.value
    }

    private static func asItsTranscriptTells(_ session: AgentSession, root: URL) -> AgentSession {
        guard session.mayHaveEndedItsTurn,
            let file = transcript(sessionId: session.sessionId, cwd: session.cwd, root: root),
            let tail = AgentReplyCache.tail(of: file, bytes: AgentReplyCache.tailBytes),
            let ending = ending(of: tail)
        else { return session }
        switch (session.progress, ending) {
        case (.working, .withoutWords): return session.marked(AgentSession.doneState)
        case (.needsYou, .inWords): return session.marked(AgentSession.repliedState)
        default: return session
        }
    }

    enum Ending: Equatable { case inWords, withoutWords }

    static func ending(of transcript: String) -> Ending? {
        for line in transcript.split(separator: "\n").reversed() {
            guard let entry = try? OutsideJSON.object(with: Data(line.utf8)) as? [String: Any] else { return nil }
            guard let type = entry["type"] as? String, ["user", "assistant"].contains(type) else { continue }
            guard type == "assistant", let message = entry["message"] as? [String: Any],
                message["stop_reason"] as? String == "end_turn", let reply = lastReply(in: String(line))
            else { return nil }
            let hasWords = reply.contains { ($0.isLetter || $0.isNumber) && !$0.unicodeScalars.contains("\u{FE0F}") }
            return hasWords ? .inWords : .withoutWords
        }
        return nil
    }
}

extension AgentSession {
    static let doneState = "done"
    static let repliedState = "replied"

    fileprivate var mayHaveEndedItsTurn: Bool {
        switch progress {
        case .working: return status == "idle"
        case .needsYou: return status == nil || status == "idle"
        case .done, .replied: return false
        }
    }

    fileprivate func marked(_ state: String) -> AgentSession {
        var session = self
        session.state = state
        return session
    }

    public var takenAsResult: AgentSession { progress == .replied ? marked(Self.doneState) : self }
}
