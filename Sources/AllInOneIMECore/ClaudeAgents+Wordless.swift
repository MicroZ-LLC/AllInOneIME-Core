import Foundation

extension ClaudeAgents {
    public static func currentSessions(
        from output: String, watchedBy watch: AgentWatch = AgentWatch(), root: URL = projectsRoot
    ) async -> [AgentSession] {
        await Task.detached(priority: .userInitiated) {
            sessions(from: Data(output.utf8)).map { session in
                let told = watch.tasks.first { $0.isDone(by: session) }?.toldTurn
                return asItsTranscriptTells(session, told: told, root: root)
            }
        }.value
    }

    public static func hasGoneOn(_ session: AgentSession, after turn: String, root: URL = projectsRoot) -> Bool? {
        guard let file = transcript(sessionId: session.sessionId, cwd: session.cwd, root: root),
            let tail = AgentReplyCache.tail(of: file, bytes: AgentReplyCache.tailBytes)
        else { return nil }
        for line in tail.split(separator: "\n").reversed() {
            guard let entry = try? OutsideJSON.object(with: Data(line.utf8)) as? [String: Any],
                let type = entry["type"] as? String, ["user", "assistant"].contains(type)
            else { continue }
            return entry["uuid"] as? String != turn
        }
        return nil
    }

    private static func asItsTranscriptTells(_ session: AgentSession, told: String?, root: URL) -> AgentSession {
        if let told, session.progress == .done, hasGoneOn(session, after: told, root: root) == false {
            var ended = session
            ended.lastTurn = told
            return ended
        }
        guard session.mayHaveEndedItsTurn,
            let file = transcript(sessionId: session.sessionId, cwd: session.cwd, root: root),
            let ending = AgentReplyCache.tail(of: file, bytes: AgentReplyCache.tailBytes).flatMap(ending),
            session.progress == .needsYou ? ending.turn != nil : !ending.hasWords
        else { return session }
        var ended = session
        (ended.state, ended.openTurn) = ("done", session.progress == .needsYou ? ending.turn : nil)
        return ended
    }

    struct Ending: Equatable {
        let turn: String?
        let hasWords: Bool
    }

    static func ending(of transcript: String) -> Ending? {
        for line in transcript.split(separator: "\n").reversed() {
            guard let entry = try? OutsideJSON.object(with: Data(line.utf8)) as? [String: Any] else { return nil }
            guard let type = entry["type"] as? String, ["user", "assistant"].contains(type) else { continue }
            guard type == "assistant", let message = entry["message"] as? [String: Any],
                message["stop_reason"] as? String == "end_turn", let reply = lastReply(in: String(line))
            else { return nil }
            let hasWords = reply.contains { ($0.isLetter || $0.isNumber) && !$0.unicodeScalars.contains("\u{FE0F}") }
            return Ending(turn: entry["uuid"] as? String, hasWords: hasWords)
        }
        return nil
    }
}

extension AgentSession {
    fileprivate var mayHaveEndedItsTurn: Bool {
        switch progress {
        case .working: return status == "idle"
        case .needsYou: return status == nil || status == "idle"
        case .done: return false
        }
    }
}
