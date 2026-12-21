import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

extension FrontContextAskRowsTests {
    static let window = FrontContext(app: "Slack", source: .conversation(name: "general", messages: ["Alice: lunch at 12?", "Bob: ok"]))
    static let windowWords = ["Alice", "lunch at 12", "Bob: ok", "general"]
    static let secondRow = "Ask AI · with what's in front"

    func host(reads: Locked<Int>, read: @escaping @Sendable (Int) -> FrontContext?) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        var services = SessionServices(loadSettings: { config })
        services.frontContext = { _ in { @Sendable in read(reads.withLock { $0 += 1; return $0 }) } }
        services.frontPause = 0.1
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    func secondRow(_ host: FakeHost) -> PanelModel.Row? {
        host.panel?.rows.first { $0.text == Self.secondRow }
    }

    @Test(arguments: ["", "question"])
    func b1_aKeyActsOnTheRowsAsLastShownWhateverChangedSince(command: String) throws {
        func answeredLate() -> Composer {
            var reads = false
            let c = composer()
            c.readsFrontContext = { reads }
            if command.isEmpty {
                _ = c.handleKeyDown(at)
                type("what does this page say", c)
            } else {
                _ = question("what does this page say", c)
            }
            #expect(!c.offersAhead)
            c.panelShown(true)
            reads = true
            _ = c.aheadGateChanged()
            let now = command.isEmpty ? c.oneAtRows.first : c.questionAskRows.first
            #expect(now == withFront, "the rows now: \(c.oneAtRows) \(c.questionAskRows)")
            return c
        }
        let key = answeredLate(), effects = key.handleKeyDown(enterKey).effects
        #expect(asks(effects).isEmpty, "read for a key on a panel without the row: \(effects)")
        let (sent, input) = try #require(started(effects), "\(effects)")
        #expect(sent == .question && input == "what does this page say" && key.attachment == nil, "\(input)")
        let click = answeredLate(), clicked = click.choose(index: 0)
        #expect(asks(clicked).isEmpty && click.attachment == nil, "\(clicked)")
        #expect(command.isEmpty ? started(clicked)?.1 == "what does this page say" : started(clicked) == nil, "\(clicked)")

        let shown = composer()
        _ = shown.handleKeyDown(at)
        type("what does this page say", shown)
        shown.panelShown(true)
        #expect(shown.oneAtRows.first == withFront)
        let picked = shown.handleKeyDown(enterKey).effects
        #expect(asks(picked).count == 1 && started(picked) == nil, "the second row shown, picked: \(picked)")
    }

    @Test func b1_aLateAnswerRedrawsThePanelAtOnce() {
        let reads = Locked(initialState: 0)
        let host = host(reads: reads) { _ in Self.window }
        host.fieldReadsWait = true
        var pending = host.context
        (pending.passwordFieldUnknown, pending.passwordFieldFollows) = (true, true)
        for character in "@what does this page say" {
            let key = character == "@" ? FakeHost.at : character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
            host.press(key, with: pending)
        }
        _ = host.settle(timeout: 0.3) { false }
        #expect(secondRow(host) == nil && reads.withLock { $0 } == 0, "\(host.panel?.rows.map(\.text) ?? [])")
        host.answerFieldReads()
        #expect(host.panel?.rows.first?.text == Self.secondRow && host.panel?.highlighted == 0,
                "not redrawn at the answer: \(host.panel?.rows.map(\.text) ?? [])")
        #expect(host.settle(timeout: 60) { secondRow(host)?.comment == "Slack: conversation, 2 messages" },
                "not read after the answer: \(secondRow(host)?.comment ?? "no row")")
        #expect(reads.withLock { $0 } == 1)
    }

    func refineID(_ effects: [Effect]) -> Int? {
        for case let .startRefine(_, id) in effects { return id }
        return nil
    }

    func handed(_ effects: [Effect]) -> String {
        effects.compactMap { effect -> String? in
            switch effect {
            case let .copy(text): return text
            case let .openLink(url):
                return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? url.absoluteString
            case let .continueInClaudeCode(prompt), let .continueInAgent(_, prompt): return prompt
            default: return nil
            }
        }.joined(separator: "\n")
    }

    func askedWithTheWindow(_ choices: [ChatHandoff.Destination], session: SessionAgent? = nil) throws -> Composer {
        let c = composer()
        c.handoffChoices = choices
        c.remembersQuestions = true
        if let session { (c.questionSession, c.questionSessionAgent) = (true, session) }
        _ = c.handleKeyDown(at)
        _ = c.frontContextRead(Self.window, id: try pause(after: type("summarize this page", c), c))
        let sent = try #require(startedWithID(c.handleKeyDown(enterKey).effects))
        try #require(sent.input == withContext("summarize this page", Self.window, c), "the premise: \(sent.input)")
        let first = c.receive(ConversionResult(versions: [CandidateLine("A plan for noon.")]), isFinal: true, id: sent.id)
        try #require(c.isQuestionChat)
        type("and then", c)
        let next = try #require(refineID(c.handleKeyDown(enterKey).effects))
        let second = c.receive(ConversionResult(versions: [CandidateLine("Then a walk.")]), isFinal: true, id: next)
        #expect(!(first + second).contains { if case .rememberQuestion = $0 { true } else { false } }, "kept: \(first + second)")
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
        try #require(c.showsHandoff)
        return c
    }

    func expectContextOnce(_ text: String, _ c: Composer) {
        let sent = Self.window.text(limit: FrontContext.limit(c.provider))
        #expect(text.contains("**Context (Slack: conversation):**"), "\(text)")
        #expect(text.components(separatedBy: "Bob: ok").count - 1 == 1, "the window's text isn't there exactly once: \(text)")
        #expect(sent.split(separator: "\n").allSatisfy { text.contains($0) }, "not the text first sent: \(text)")
        #expect(!text.contains("front_window"), "\(text)")
    }

    @Test(arguments: [ChatHandoff.Destination.copy, .claudeWeb, .chatgpt, .gemini, .claudeCode, .geminiCLI, .kiroCLI])
    func s1_aHandOffCarriesTheQuestionsAsShownAndTheFirstSentWindowOnce(destination: ChatHandoff.Destination) throws {
        let c = try askedWithTheWindow([destination])
        let text = handed(c.handOff(digit: 1))
        #expect(text.contains("summarize this page") && text.contains("and then"), "\(text)")
        #expect(text.contains("A plan for noon.") && text.contains("Then a walk."), "\(text)")
        expectContextOnce(text, c)
    }

    @Test func s1_theSessionsOwnIsNotOfferedForAConversationWithTheWindow() throws {
        let choices = ChatHandoff.withSession([.claudeCode, .claudeWeb, .copy])
        let claude = try askedWithTheWindow(choices, session: .claude)
        #expect(claude.handoffShown == [.claudeCode, .claudeWeb, .copy], "\(claude.handoffShown)")
        #expect(claude.handOff(to: .claudeSession).isEmpty)
        let text = handed(claude.handOff(digit: 1))
        #expect(text.contains("A plan for noon."), "\(text)")
        expectContextOnce(text, claude)
        let codex = try askedWithTheWindow(choices, session: .codex)
        #expect(codex.handoffShown == [.claudeWeb, .copy], "\(codex.handoffShown)")

        let plain = composer()
        plain.handoffChoices = choices
        (plain.questionSession, plain.questionSessionAgent) = (true, .claude)
        _ = plain.handleKeyDown(at)
        type("summarize briefly", plain)
        let sent = try #require(startedWithID(plain.handleKeyDown(enterKey).effects))
        _ = plain.receive(ConversionResult(versions: [CandidateLine("Short.")]), isFinal: true, id: sent.id)
        _ = plain.handleKeyDown(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
        #expect(plain.handoffShown == choices && plain.handOff(digit: 1).contains { if case .continueClaudeSession = $0 { true } else { false } })
    }

    @Test func s2_aKeyHeldForTheReadGoesWithTheFocusThoughTheDraftIsKept() async {
        let reads = Locked(initialState: 0)
        let first = DispatchSemaphore(value: 0)
        defer { first.signal() }
        let host = host(reads: reads) { read in
            if read == 1 { first.wait() }
            return Self.window
        }
        host.type("@summarize this page")
        #expect(await host.settled { reads.withLock { $0 } == 1 }, "not read")
        #expect(host.composer.oneAtRows.first == withFront && secondRow(host)?.comment == "Reading…")
        host.press(FakeHost.enter)
        host.send(.blur)
        #expect(host.session.keepsDraft)
        host.focus()
        #expect(!host.session.keepsDraft && host.composer.draft == "@summarize this page")
        host.send(.passwordField(false, focus: host.session.fieldSession))
        first.signal()
        #expect(await Timing.eventually {
            host.waitForAnswer(timeout: 0) { if case .task(_, .front) = $0 { true } else { false } }
        }, "the held read never answered")
        host.settle(timeout: 0) { true }
        #expect(host.composer.attachment == nil && !host.composer.isLevelTwo, "sent after the focus came back")
    }

    @Test func n3_aReadOlderThanItsBoundIsNamedNoMore() throws {
        let c = composer()
        let clock = clocked(c)
        _ = c.handleKeyDown(at)
        let id = try pause(after: type("summarize briefly", c), c)
        _ = c.frontContextRead(slack, id: id)
        #expect(row(Self.secondRow, in: panel(c))?.comment == "Slack: conversation, 2 messages")
        clock.now += Composer.aheadFor + 0.5
        #expect(row(Self.secondRow, in: panel(c))?.comment == "Reading…", "\(panel(c).rows)")

        let told = composer()
        _ = told.handleKeyDown(at)
        let read = try pause(after: type("summarize briefly", told), told)
        _ = told.frontContextRead(slack, id: read)
        #expect(told.frontPaused(id: read) == [.showPanel], "the end of the read's bound redraws nothing")
        #expect(row(Self.secondRow, in: panel(told))?.comment == "Reading…", "\(panel(told).rows)")
        try highlight(withFront, told)
        let picked = told.handleKeyDown(enterKey).effects
        let again = try #require(asks(picked).first, "not read again: \(picked)")
        #expect(started(picked) == nil)
        let (_, input) = try #require(started(told.frontContextRead(later, id: again)))
        #expect(input == withContext("summarize briefly", later, told), "\(input)")
    }

    @Test func n3_aKeptDraftWhoseReadWasDroppedIsReadAgainOnReturn() {
        let reads = Locked(initialState: 0)
        let first = DispatchSemaphore(value: 0)
        defer { first.signal() }
        let host = host(reads: reads) { read in
            if read == 1 { first.wait() }
            return Self.window
        }
        host.type("@summarize briefly")
        #expect(host.settle { reads.withLock { $0 } == 1 }, "not read")
        host.send(.blur)
        first.signal()
        _ = host.settle(timeout: 0.3) { false }
        host.focus()
        host.send(.passwordField(false, focus: host.session.fieldSession))
        #expect(secondRow(host)?.comment == "Reading…")
        #expect(host.settle { secondRow(host)?.comment == "Slack: conversation, 2 messages" },
                "not read again: read \(reads.withLock { $0 }) times; \(secondRow(host)?.comment ?? "no row")")
        #expect(reads.withLock { $0 } == 2)
    }
}
