import Foundation

extension ClaudeAgents {
    public static func currentSessions(from output: String, root: URL = projectsRoot) async -> [AgentSession] {
        await Task.detached(priority: .userInitiated) {
            sessions(from: Data(output.utf8)).map { endedWithoutWords($0, root: root) ? $0.markedDone : $0 }
        }.value
    }

    private static func endedWithoutWords(_ session: AgentSession, root: URL) -> Bool {
        guard session.progress == .working, session.status == "idle",
            let file = transcript(sessionId: session.sessionId, cwd: session.cwd, root: root),
            let tail = AgentReplyCache.tail(of: file, bytes: AgentReplyCache.tailBytes)
        else { return false }
        return endsWithoutWords(tail)
    }

    static func endsWithoutWords(_ transcript: String) -> Bool {
        for line in transcript.split(separator: "\n").reversed() {
            guard let entry = try? OutsideJSON.object(with: Data(line.utf8)) as? [String: Any] else { return false }
            guard let type = entry["type"] as? String, ["user", "assistant"].contains(type) else { continue }
            guard type == "assistant", let message = entry["message"] as? [String: Any],
                message["stop_reason"] as? String == "end_turn", let reply = lastReply(in: String(line))
            else { return false }
            return !reply.contains { ($0.isLetter || $0.isNumber) && !$0.unicodeScalars.contains("\u{FE0F}") }
        }
        return false
    }
}

extension AgentSession {
    fileprivate var markedDone: AgentSession {
        var session = self
        session.state = "done"
        return session
    }
}
