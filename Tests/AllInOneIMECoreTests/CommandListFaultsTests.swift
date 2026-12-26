import Foundation
import Testing
import AllInOneIMETestSupport
@testable import AllInOneIMECore

@Suite(.serialized)
struct CommandListFaultsTests {
    static let pageDown = KeyEvent(keyCode: VirtualKey.pageDown, characters: "\u{F72D}")
    static let pageUp = KeyEvent(keyCode: VirtualKey.pageUp, characters: "\u{F72C}")
    static let failed = AgentSession(id: "a", sessionId: "a-session", name: "clean the logs", state: "failed", startedAt: 30)
    static let stopped = AgentSession(id: "b", sessionId: "b-session", name: "sum it up", state: "stopped", startedAt: 20)
    static let done = AgentSession(id: "c", sessionId: "c-session", name: "say hello", state: "done", startedAt: 10)

    func host() -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.listAgents = { [(Self.failed, "Half of it."), (Self.stopped, nil), (Self.done, "Hello.")] }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    @Test func returnOnTheTasksCommandListsThemAtOnce() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.press(FakeHost.at)
            host.type("tasks")
            host.press(FakeHost.enter)
            #expect(host.settle { host.composer.choices.count == 3 }, "one Return lists them")
            #expect(host.composer.activeCommand == .tasks)
        }
    }

    @Test func aFailedOrStoppedTaskIsNotListedAsDone() async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.press(FakeHost.at)
            host.type("tasks")
            host.press(FakeHost.tab)
            host.press(FakeHost.enter)
            try #require(host.settle { host.composer.choices.count == 3 })
            let rows = try #require(host.panel?.rows)
            #expect(rows.map(\.text) == ["clean the logs", "sum it up", "say hello"])
            #expect(rows.map(\.comment) == ["Didn't finish · Half of it.", "Didn't finish", "Hello."])
            #expect(rows.map { $0.icon == .progress(.done) } == [false, false, true])
            #expect(host.composer.copyableText == "Half of it.", "⌘C copies the reply alone")
        }
    }

    @Test func pageKeysTurnTheCommandListAndKeepItOpen() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.press(FakeHost.at)
            let last = host.composer.oneAtRows.count - 1
            #expect(last > Composer.oneAtRowsShown)
            host.press(Self.pageDown)
            #expect(host.composer.draft == "@" && host.panel != nil)
            #expect(host.composer.oneAtHighlighted == Composer.oneAtRowsShown)
            for _ in 0..<5 { host.press(Self.pageDown) }
            #expect(host.composer.oneAtHighlighted == last, "stays on the last row")
            for _ in 0..<5 { host.press(Self.pageUp) }
            #expect(host.composer.oneAtHighlighted == 0 && host.composer.draft == "@")
        }
    }

    @Test func aReportWithNothingWrittenNamesNoProblem() throws {
        let diagnostics = IssueDraftTests().diagnostics
        let empty = IssueDraft.template(sentence: "", context: IssueDraftTests().context, diagnostics: diagnostics)
        let written = try #require(IssueDraft.written(IssueDraftTests.answer, onto: empty))
        #expect(written.title.isEmpty)
        let body = try #require(written.written)
        #expect(body.contains("The reporter didn't say what went wrong.") && body.contains("1. Type four letters of pinyin.\n2. Press ⇧⏎."))
        #expect(!body.contains("the panel stayed on screen") && !body.contains("The panel closes"))
        #expect(IssueDraft.written("Title: Crash\n\n### What happened\n\nIt crashed.", onto: empty) == nil, "the facts alone")
    }

    @Test(arguments: ["**What you expected**", "  ### What you expected", "What you expected:", "- The panel should close"])
    func onlyTheNumberedStepsAreKeptOfAReportWithNothingWritten(next: String) throws {
        let empty = IssueDraft.template(sentence: "", context: IssueDraft.Context(), diagnostics: IssueDraftTests().diagnostics)
        let answer = "Title: x\n\n### What happened\n\nIt hung.\n\n### Steps to reproduce\n\n1. Type pinyin.\n\n2. Press ⏎.\n\n\(next)\n\nIt closes."
        let body = try #require(IssueDraft.written(answer, onto: empty)?.written)
        #expect(body.hasSuffix("1. Type pinyin.\n2. Press ⏎."), "\(body)")
    }

    @Test func whileTheReportIsWrittenThePanelNamesNoProblemEither() async {
        await withInterfaceLanguage("en") {
            let composer = Composer(engine: FakeEngine(), actionKey: .enter)
            composer.report.usesAI = { true }
            _ = composer.reportIssue()
            guard case let .translating(id) = composer.phase else { Issue.record("the AI isn't asked"); return }
            _ = composer.receive(ConversionResult(versions: [CandidateLine(IssueDraftTests.answer, isComplete: false)]), isFinal: false, id: id)
            #expect(composer.choices.map(\.text) == [""])
        }
    }
}
