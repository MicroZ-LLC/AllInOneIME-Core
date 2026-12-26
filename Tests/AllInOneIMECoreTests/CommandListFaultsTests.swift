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

    @Test func pageKeysTurnTheCommandListInsideACommandToo() {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        let words = ["ant", "bee", "cat", "dog", "elk", "fox", "gnu", "hen"]
        composer.commands = Command.catalog(words.map { CustomCommand(name: $0, type: .run, argv: [$0, "{input}"]) })
        for key in "@question " { _ = composer.handleKeyDown(key == "@" ? FakeHost.at : key == " " ? FakeHost.space : k(String(key))) }
        _ = composer.handleKeyDown(FakeHost.at)
        let draft = composer.draft, last = composer.paletteMatches.count - 1
        #expect(composer.oneAt == nil && last > Composer.paletteRows, "\(draft): \(last)")
        _ = composer.handleKeyDown(Self.pageDown)
        #expect(composer.paletteHighlighted == Composer.paletteRows && composer.draft == draft)
        for _ in 0..<5 { _ = composer.handleKeyDown(Self.pageDown) }
        #expect(composer.paletteHighlighted == last && composer.paletteVisible.last == composer.paletteMatches.last)
        for _ in 0..<5 { _ = composer.handleKeyDown(Self.pageUp) }
        #expect(composer.paletteHighlighted == 0 && composer.draft == draft)
    }

    @Test func aReportWithNothingWrittenNamesNoProblem() async throws {
        try await withInterfaceLanguage("en") {
            let invented = "Title: Input method crashes\n\n### What happened\n\nIt hung.\n\n### Steps to reproduce\n\n1. See the crash."
            let rig = ReportDraftRig(answer: .draft(invented))
            rig.type("ab")
            rig.press(FakeHost.escape)
            rig.report()
            #expect(rig.settle())
            let issue = try #require(rig.composer.pendingIssue)
            #expect(issue.title.isEmpty && issue.written == nil && !issue.trace.isEmpty)
            let text = issue.message.body
            #expect(!text.contains("crash") && !text.contains("hung") && text.contains(issue.trace[0]), "\(text)")
            #expect(rig.host.panel?.rows.first?.text == "(nothing written)")
        }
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

    @Test func aFailedTaskWhoseAnswerWasToComeBackSaysItFailed() async throws {
        try await withInterfaceLanguage("en") {
            let place = try #require(AgentPlace(app: "com.tinyspeck.slackmacgap", place: FieldPlace(window: "Ann (DM) - Acme - Slack", label: "Message")))
            let rows = SessionTasks.agentRows([(Self.failed, nil), (Self.done, "Hello.")],
                                              returns: ["a": AgentTaskReturn(to: place), "c": AgentTaskReturn(to: place)])
            #expect(rows.map(\.note) == ["Didn't finish", AgentTaskReturn(to: place).line])
        }
    }

    func improved(_ original: String, _ versions: [String]) -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        composer.commands = Command.catalog([])
        for key in "@improve " + original { _ = composer.handleKeyDown(key == "@" ? FakeHost.at : key == " " ? FakeHost.space : k(String(key))) }
        _ = composer.handleKeyDown(enterKey)
        let answer = "```drafts\n" + versions.joined(separator: "\n---\n") + "\n```"
        _ = composer.receive(ConversionResult(versions: [CandidateLine(answer)]), isFinal: true, id: 1)
        return composer
    }

    @Test func improveKeepsAVersionThatOnlyFixesPunctuationOrCase() {
        let versions = ["Let's go now?", "Shall we go?", "We can leave now."]
        #expect(improved("lets go now", versions).choices.filter { $0.kind == .version }.map(\.text) == versions)
    }

    @Test func improveDropsACopyWithAtMostAFullStopAddedAndARepeat() {
        #expect(improved("hello", ["hello", "hello.", "Good day.", "Good day!"]).choices.filter { $0.kind == .version }.map(\.text) == ["Good day."])
    }
}
