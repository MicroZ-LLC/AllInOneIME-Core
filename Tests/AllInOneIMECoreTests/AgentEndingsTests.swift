import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentEndingsTests {
    static func said(_ text: String, stop: String = "end_turn", turn: String = "t1") -> String {
        #"{"type":"assistant","uuid":"\#(turn)","message":{"stop_reason":"\#(stop)","content":[{"type":"text","text":"\#(text)"}]}}"#
    }

    static let asked = #"{"type":"user","message":{"content":"Ask them about Friday"}}"#
    static let unmarked =
        #"{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"type":"text","text":"Could we meet on Friday?"}]}}"#
    static let toolCall = #"{"type":"assistant","message":{"stop_reason":"tool_use","content":[{"type":"tool_use","name":"AskUserQuestion"}]}}"#
    static let note = #"{"type":"system","subtype":"turn_duration"}"#

    static func session(
        _ state: String, _ transcript: [String], status: String? = "idle", watchedBy watch: AgentWatch = AgentWatch(),
        id: String = "aaaa1111"
    ) async throws -> AgentSession {
        let root = TestScratch.temporary("projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("agent", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(transcript.joined(separator: "\n").utf8).write(to: folder.appendingPathComponent(id + ".jsonl"))
        let listed = try JSONEncoder().encode([AgentSession(id: id, sessionId: id, name: "Friday", status: status, state: state)])
        let output = String(decoding: listed, as: UTF8.self)
        return try #require(await ClaudeAgents.currentSessions(from: output, watchedBy: watch, root: root).first)
    }

    @Test(arguments: ["idle", nil] as [String?])
    func aReplyThatIsAQuestionIsAResult(status: String?) async throws {
        let session = try await Self.session("blocked", [Self.asked, Self.said("Could we meet on Friday?"), Self.note], status: status)
        #expect(session.succeeded, "asked in a message box, the draft doesn't go back there")
        #expect(!session.progress.isAnsweredInTerminal && session.openTurn == "t1", "a click opens Terminal and the draft stays there")
    }

    @Test(arguments: ["waiting", "busy"])
    func aPromptOfClaudeCodesIsAnsweredInTerminal(status: String) async throws {
        let session = try await Self.session("blocked", [Self.asked, Self.said("I need your approval.")], status: status)
        #expect(session.progress == .needsYou && session.progress.isAnsweredInTerminal && session.openTurn == nil)
    }

    @Test(arguments: [[asked, toolCall], [asked, said("Let me look.", stop: "tool_use")], [said("Hello?"), asked], [said("Hello?"), "{\"type\":"], [unmarked], []])
    func whatIsNotTheEndOfATurnIsNoReply(transcript: [String]) async throws {
        #expect(try await Self.session("blocked", transcript).progress == .needsYou)
    }

    @Test func workGoesOnUntilClaudeCodeSaysOtherwise() async throws {
        #expect(try await Self.session("working", [Self.asked, Self.said("Could we meet on Friday?")]).progress == .working)
        let wordless = try await Self.session("working", [Self.asked, Self.said("\u{1F44D}")])
        #expect(wordless.progress == .done && wordless.openTurn == nil)
        #expect(try await Self.session("working", [Self.asked, Self.said("\u{1F44D}")], status: "busy").progress == .working)
        #expect(try await Self.session("failed", [Self.asked, Self.said("Could we meet?")]).succeeded == false)
    }

    static func told(_ watch: inout AgentWatch, _ session: AgentSession, after seconds: TimeInterval) -> String {
        watch.update(with: [session], now: Date(timeIntervalSince1970: 1_800_000_000 + seconds)).map {
            switch $0 {
            case .done: return "done"
            case .needsYou: return "needs you"
            }
        }.joined(separator: ",")
    }

    @Test func aQuestionIsToldOnceAndWhatFollowsItsAnswerIsToldToo() async throws {
        let first = try await Self.session("blocked", [Self.said("Which Friday?", turn: "t1")])
        let second = try await Self.session("blocked", [Self.said("Morning or afternoon?", turn: "t2")])
        let prompt = try await Self.session("blocked", [Self.toolCall], status: "waiting")
        let working = try await Self.session("working", [Self.asked], status: "busy")
        let third = try await Self.session("blocked", [Self.said("In person?", turn: "t3")])
        let done = try await Self.session("done", [Self.said("See you on Friday at 3.", turn: "t4")])
        var watch = AgentWatch()
        watch.add(.init(id: "aaaa1111", prompt: "ask", started: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(Self.told(&watch, first, after: 10) == "done" && watch.allWaiting)
        #expect(Self.told(&watch, first, after: 20) == "" && Self.told(&watch, working, after: 30) == "")
        #expect(!watch.allWaiting && Self.told(&watch, first, after: 40) == "", "the same reply is told twice")
        #expect(Self.told(&watch, second, after: 50) == "done", "answered between two looks, the next question isn't told")
        let answered = try await Self.session("blocked", [Self.said("Morning or afternoon?", turn: "t2"), Self.asked], status: "busy")
        #expect(Self.told(&watch, answered, after: 55) == "", "an answer just given is taken for a prompt")
        #expect(Self.told(&watch, working, after: 56) == "" && Self.told(&watch, answered, after: 57) == "", "so is one Claude works on")
        #expect(Self.told(&watch, prompt, after: 60) == "needs you" && Self.told(&watch, prompt, after: 70) == "")
        #expect(Self.told(&watch, third, after: 80) == "done" && watch.tasks.first?.toldTurn == "t3", "after a prompt, the reply isn't told")
        watch = try JSONDecoder().decode(AgentWatch.self, from: JSONEncoder().encode(watch))
        #expect(Self.told(&watch, third, after: 90) == "" && Self.told(&watch, done, after: 100) == "done" && watch.isEmpty)
    }

    @Test(arguments: ["done", "stopped"])
    func aReplyToldIsNotToldAgainOnceClaudeCodeCallsTheTaskEnded(state: String) async throws {
        let reply = Self.said("Which Friday?")
        var watch = AgentWatch()
        watch.add(.init(id: "aaaa1111", prompt: "ask", started: Date(timeIntervalSince1970: 1_800_000_000)))
        let ended = try await Self.session(state, [reply, Self.note], watchedBy: watch)
        var untold = watch
        #expect(Self.told(&untold, ended, after: 10) == "done" && untold.isEmpty, "a task nobody was told of ends in silence")
        #expect(try await Self.told(&watch, Self.session("blocked", [reply]), after: 10) == "done")
        let goneOn = try await Self.session(state, [reply, Self.asked, Self.said("On Friday, then.", turn: "t2")], watchedBy: watch)
        var other = watch
        #expect(Self.told(&other, goneOn, after: 20) == "done" && other.isEmpty, "what follows the reply isn't told")
        other = watch
        let unreadable = try await Self.session(state, [], watchedBy: watch)
        #expect(Self.told(&other, unreadable, after: 20) == "done", "what may follow the reply is dropped in silence")
        let same = try await Self.session(state, [reply, Self.note], watchedBy: watch)
        #expect(Self.told(&watch, same, after: 20) == "" && watch.isEmpty, "the same reply is told twice")
    }

    @Test func aWatchSavedBeforeIsStillRead() throws {
        let saved = #"{"tasks":[{"id":"aaaa1111","prompt":"ask","started":0,"toldWaiting":true}]}"#
        #expect(try JSONDecoder().decode(AgentWatch.self, from: Data(saved.utf8)).tasks.map(\.id) == ["aaaa1111"])
    }

    @Test(arguments: [
        ([said("Which Friday?")], false), ([said("Which Friday?"), note], false), ([said("Which Friday?"), "{\"type\":\"sys"], false),
        ([said("Which Friday?"), asked], true), ([said("Which Friday?"), said("The next one.", turn: "t2"), note], true), ([said("Which Friday?"), unmarked], true), ([note], nil), ([], nil),
    ] as [([String], Bool?)])
    func aSessionHasGoneOnOnceSomebodySaidMore(transcript: [String], hasGoneOn: Bool?) throws {
        let root = TestScratch.temporary("projects-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("agent", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(transcript.joined(separator: "\n").utf8).write(to: folder.appendingPathComponent("a.jsonl"))
        #expect(ClaudeAgents.hasGoneOn(AgentSession(sessionId: "a"), after: "t1", root: root) == hasGoneOn)
        #expect(ClaudeAgents.hasGoneOn(AgentSession(sessionId: "b"), after: "t1", root: root) == nil)
    }

    @Test func aQuestionLetGoIsNotPutInItsBoxAnyMore() throws {
        let kept = try AgentReturnsTests.finished(["a": "Which Ann do you mean?"])
        kept.state.letGo("a")
        #expect(kept.draft(for: AgentReturnsTests.field("", front: true)) == nil && kept.isEmpty)
        #expect(!kept.ended("a", reply: "See you on Friday.", succeeded: true))
    }
}
