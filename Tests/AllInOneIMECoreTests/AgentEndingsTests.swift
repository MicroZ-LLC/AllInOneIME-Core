import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentEndingsTests {
    static func said(_ text: String, stop: String = "end_turn") -> String {
        #"{"type":"assistant","message":{"stop_reason":"\#(stop)","content":[{"type":"text","text":"\#(text)"}]}}"#
    }

    static let asked = #"{"type":"user","message":{"content":"Ask them about Friday"}}"#
    static let toolCall = #"{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"AskUserQuestion"}]}}"#
    static let note = #"{"type":"system","subtype":"turn_duration"}"#

    static func session(
        _ state: String, _ transcript: [String], status: String? = "idle", id: String = "aaaa1111"
    ) async throws -> AgentSession {
        let root = TestScratch.temporary("projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("agent", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(transcript.joined(separator: "\n").utf8).write(to: folder.appendingPathComponent(id + ".jsonl"))
        let listed = try JSONEncoder().encode([AgentSession(id: id, sessionId: id, name: "Friday", status: status, state: state)])
        return try #require(await ClaudeAgents.currentSessions(from: String(decoding: listed, as: UTF8.self), root: root).first)
    }

    @Test(arguments: ["idle", nil] as [String?])
    func aReplyThatIsAQuestionIsAReply(status: String?) async throws {
        let session = try await Self.session("blocked", [Self.asked, Self.said("Could we meet on Friday?"), Self.note], status: status)
        #expect(session.progress == .replied && session.progress.hasReply && session.progress.waitsForYou)
        #expect(!session.progress.isAnsweredInTerminal, "a click opens Terminal and the draft stays there")
        #expect(session.takenAsResult.succeeded, "asked in a message box, the draft doesn't go back there")
    }

    @Test(arguments: ["waiting", "busy"])
    func aPromptOfClaudeCodesIsAnsweredInTerminal(status: String) async throws {
        let session = try await Self.session("blocked", [Self.asked, Self.said("I need your approval.")], status: status)
        #expect(session.progress == .needsYou && session.progress.isAnsweredInTerminal && session.takenAsResult == session)
    }

    @Test(arguments: [[asked, toolCall], [asked, said("Let me look.", stop: "tool_use")], [said("Hello?"), asked], [said("Hello?"), "{\"type\":"], []])
    func whatIsNotTheEndOfATurnIsNoReply(transcript: [String]) async throws {
        #expect(try await Self.session("blocked", transcript).progress == .needsYou)
    }

    @Test func workGoesOnUntilClaudeCodeSaysOtherwise() async throws {
        #expect(try await Self.session("working", [Self.asked, Self.said("Could we meet on Friday?")]).progress == .working)
        #expect(try await Self.session("working", [Self.asked, Self.said("\u{1F44D}")]).progress == .done)
        #expect(try await Self.session("working", [Self.asked, Self.said("\u{1F44D}")], status: "busy").progress == .working)
        #expect(try await Self.session("failed", [Self.asked, Self.said("Could we meet?")]).progress == .done)
    }

    @Test func aReplyIsToldOnceAndTheTaskWatchedOn() async throws {
        let replied = try await Self.session("blocked", [Self.asked, Self.said("Which Friday?")])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var watch = AgentWatch()
        watch.add(.init(id: "aaaa1111", prompt: "ask", started: start))
        #expect(watch.update(with: [replied], now: start + 10).count == 1 && watch.allWaiting)
        #expect(watch.update(with: [replied], now: start + 20).isEmpty && watch.tasks.count == 1, "answered in Terminal, it can go on")
    }

    @Test func aReplyIsListedWithTheTasksThatWaitForTheUserAndGoesBack() async throws {
        let replied = try await Self.session("blocked", [Self.asked, Self.said("Could we meet on Friday?")])
        let working = AgentSession(id: "bbbb2222", sessionId: "bbbb2222", name: "Build", state: "working", startedAt: 1)
        let rows = AgentTaskList.rows([working, replied], replies: [:], askedIn: { _ in "com.apple.TextEdit" })
        #expect(rows.map(\.id) == ["aaaa1111", "bbbb2222"] && rows.first?.goesBack == true)
        let listed = SessionTasks.agentRows([(working, nil), (replied, "Could we meet on Friday?")], spots: ["aaaa1111"])
        #expect(listed.map(\.goesBack) == [true, false] && listed.first?.name.hasPrefix("\u{26A0}\u{FE0E} Friday") == true)
        #expect(IconToken.progress(.replied) == IconToken.progress(.needsYou))
    }
}
