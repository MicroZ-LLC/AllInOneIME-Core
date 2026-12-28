import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct TasksAtOnceTests {
    final class Run: @unchecked Sendable {
        private let lock = NSLock()
        private var answer: Result<[(session: AgentSession, reply: String?)], Error>?
        func answer(_ result: Result<[(session: AgentSession, reply: String?)], Error>) { lock.withLock { answer = result } }
        func list() async throws -> [(session: AgentSession, reply: String?)] {
            while true {
                if let answer = lock.withLock({ answer }) { return try answer.get() }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
        }
    }

    struct Failed: Error, LocalizedError {
        var errorDescription: String? { "claude isn't there" }
    }

    static func session(_ id: String, _ state: String, started: Double) -> AgentSession {
        AgentSession(id: id, sessionId: id + "-session", name: "task " + id, state: state, startedAt: started)
    }

    static let last: [(session: AgentSession, reply: String?)] = [
        (session("b", "working", started: 20), nil), (session("a", "done", started: 10), "Fixed it."),
    ]

    func host(run: Run, last: [(session: AgentSession, reply: String?)]? = Self.last, returns: [String: AgentTaskReturn] = [:],
              spots: Set<String> = []) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.listAgents = { try await run.list() }
        services.lastAgents = { last }
        services.agentReturns = { returns }
        services.agentSpots = { spots }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    func tasks(_ host: FakeHost) {
        host.press(FakeHost.at)
        host.type("tasks")
        host.press(FakeHost.tab)
        host.press(FakeHost.enter)
    }

    @Test func theLastListShowsAtOnceAndIsReplaced() async {
        await withInterfaceLanguage("en") {
            let run = Run()
            let host = host(run: run)
            tasks(host)
            #expect(host.composer.choices.map(\.text) == ["… task b", "✓ task a"], "at once, before Claude Code answers")
            #expect(host.panel?.rows.map(\.text) == ["task b", "task a"])
            host.press(FakeHost.down)
            #expect(host.composer.highlighted == 1, "task a")
            run.answer(.success([(Self.session("c", "working", started: 30), nil), (Self.session("b", "done", started: 20), "Done."),
                                 (Self.session("a", "done", started: 10), "Fixed it.")]))
            #expect(host.settle { host.composer.choices.count == 3 })
            #expect(host.composer.choices.map(\.text) == ["… task c", "✓ task b", "✓ task a"])
            #expect(host.composer.highlighted == 2, "task a, picked with ↓, where it is now")
            host.press(FakeHost.enter)
            #expect(host.openedAgents == ["a"])
        }
    }

    @Test func aTaskWhoseResultGoesBackToItsBoxComesFirstAndSaysSo() async {
        await withInterfaceLanguage("en") {
            let run = Run()
            let host = host(run: run, returns: ["a": .putIn], spots: ["a"])
            tasks(host)
            #expect(host.panel?.rows.map(\.text) == ["task a", "task b"], "at once, before Claude Code answers")
            #expect(host.panel?.rows.first?.comment == "Back in its message box")
            #expect(host.panel?.footer.contains("go back to where you asked") == true)
            host.press(FakeHost.down)
            #expect(host.panel?.footer.contains("open in Terminal") == true, "nobody knows where task b was asked")
            host.press(FakeHost.up)
            run.answer(.success([(Self.session("c", "working", started: 30), nil), (Self.session("a", "done", started: 10), "Fixed it.")]))
            #expect(host.settle { host.composer.choices.map(\.text) == ["✓ task a", "… task c"] })
            #expect(host.composer.copyableText == "Fixed it.", "⌘C copies the reply, not where it went")
            host.press(FakeHost.enter)
            #expect(host.openedAgents == ["a"])
        }
    }

    @Test func aFailedRunLeavesTheLastList() async {
        await withInterfaceLanguage("en") {
            let run = Run()
            let host = host(run: run)
            tasks(host)
            run.answer(.failure(Failed()))
            #expect(host.settle { host.session.notice == "claude isn't there" })
            #expect(host.composer.choices.map(\.text) == ["… task b", "✓ task a"] && host.composer.phase == .choosing)
        }
    }

    @Test func aLateAnswerLeavesAnotherCommandAlone() async {
        await withInterfaceLanguage("en") {
            let run = Run()
            let host = host(run: run)
            tasks(host)
            #expect(host.composer.activeCommand == .tasks && host.composer.phase == .choosing)
            host.press(FakeHost.escape)
            #expect(host.composer.phase != .choosing)
            run.answer(.success([]))
            _ = host.settle(timeout: 0.3) { false }
            #expect(host.composer.phase != .failed(host.composer.messages.nothingFound), "no \"nothing found\" for a list gone")
        }
    }

    @Test func noneSeenYetWaits() async {
        await withInterfaceLanguage("en") {
            let run = Run()
            let host = host(run: run, last: nil)
            tasks(host)
            #expect(host.composer.choices.isEmpty && host.composer.phase == .translating(id: 1))
            run.answer(.success(Self.last))
            #expect(host.settle { host.composer.choices.count == 2 })
        }
    }
}
