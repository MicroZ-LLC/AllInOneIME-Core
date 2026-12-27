import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentQuestionReplyTests {
    @Test(arguments: ["idle", nil] as [String?])
    func aDraftThatEndsInAQuestionIsAResult(status: String?) async throws {
        let root = TestScratch.temporary("projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("agent", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let transcript = [
            #"{"type":"user","message":{"content":"Ask them about Friday"}}"#,
            #"{"type":"assistant","uuid":"t1","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Could we meet on Friday?"}]}}"#,
            #"{"type":"system","subtype":"turn_duration"}"#,
        ]
        try Data(transcript.joined(separator: "\n").utf8).write(to: folder.appendingPathComponent("aaaa1111.jsonl"))
        let listed = try JSONEncoder().encode([AgentSession(id: "aaaa1111", sessionId: "aaaa1111", status: status, state: "blocked")])
        let sessions = await ClaudeAgents.currentSessions(from: String(decoding: listed, as: UTF8.self), root: root)
        #expect(sessions.map(\.succeeded) == [true], "asked in a message box, the draft doesn't go back there")
    }
}
