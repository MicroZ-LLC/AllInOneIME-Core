import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct Cleanup079HeaderAndRepeatsAcceptanceTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let controlV = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)

    func presenter(_ language: String, config: Config = .default, elapsed: TimeInterval? = nil, fromCache: Bool = false,
                   hidden: Int = 0, shortened: Bool = false, note: String? = nil, notice: String? = nil,
                   answer: PanelPresenter.Answer? = nil) -> PanelPresenter {
        PanelPresenter(config: config, language: language, terms: .mac, notice: notice, elapsed: elapsed, fromCache: fromCache,
                       hidden: hidden, shortened: shortened, note: note, answer: answer)
    }
    var en: PanelPresenter { presenter("en") }
    var zh: PanelPresenter { presenter("zh-Hans") }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == "@" ? at : ch == " " ? spaceKey : k(String(ch))) }
    }

    func title(_ model: PanelModel) -> String { model.chat?.title ?? "<no chat>" }

    func asked(session agent: SessionAgent? = nil) throws -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.questionSession = agent != nil
        if let agent { c.questionSessionAgent = agent }
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("what is rust", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("A language.")]), isFinal: true, id: 1)
        try #require(c.isQuestionChat && c.chatRound == 1, "the premise: round 1 answered")
        return c
    }

    func followUp(_ c: Composer, _ question: String = "who made it", answer: String = "Graydon Hoare.") throws {
        type(question, c)
        let id = c.handleKeyDown(enterKey).effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first
        let started = try #require(id, "the premise: the follow-up asked")
        _ = c.receive(ConversionResult(versions: [CandidateLine(answer)]), isFinal: true, id: started)
    }

    @Test func r3_1_roundOnesTitleIsTheModelsNameAlone() throws {
        let c = try asked()
        #expect(title(en.model(for: c)) == en.modelName, "was \"\(en.modelName) · Round 1\": \(title(en.model(for: c)))")
        #expect(title(zh.model(for: c)) == zh.modelName, "was 「\(zh.modelName) · 第 1 轮」: \(title(zh.model(for: c)))")
        var other = Config.default
        other.modelId = "a-model-nobody-names"
        #expect(presenter("en", config: other).modelName == "AI", "the premise: an unnamed model is \"AI\"")
        #expect(title(presenter("en", config: other).model(for: c)) == "AI", "was \"AI · Round 1\": \(title(presenter("en", config: other).model(for: c)))")
    }

    @Test(arguments: [SessionAgent.claude, .kiro])
    func r3_1_roundOnesTitleIsTheSessionsNameAlone(_ agent: SessionAgent) throws {
        let c = try asked(session: agent)
        #expect(title(en.model(for: c)) == agent.shortName, "was \"\(agent.shortName) · Round 1\": \(title(en.model(for: c)))")
        #expect(title(zh.model(for: c)) == agent.shortName, "\(title(zh.model(for: c)))")
    }

    @Test func r3_1_aSavedAnswersTitleInRoundOne() throws {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        var history = QuestionHistory()
        history.record(QuestionHistory.Entry(question: "what is 4 plus 5", answer: "9", date: Date().addingTimeInterval(-3600)))
        c.questionHistory = history
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        _ = c.handleKeyDown(k("1"))
        try #require(c.showsSavedAnswer && c.isQuestionChat && c.chatRound == 1, "the premise: the saved answer shown")
        #expect(title(en.model(for: c)) == "Saved answer", "was \"Saved answer · Round 1\": \(title(en.model(for: c)))")
        #expect(title(zh.model(for: c)) == "保存的回答", "was 「保存的回答 · 第 1 轮」: \(title(zh.model(for: c)))")
    }

    @Test func r3_1_fromRoundTwoTheTitleHasItsRound() throws {
        let c = try asked()
        try followUp(c)
        try #require(c.chatRound == 2, "the premise: round 2")
        #expect(title(en.model(for: c)) == en.modelName + " · Round 2", "\(title(en.model(for: c)))")
        #expect(title(zh.model(for: c)) == zh.modelName + " · 第 2 轮", "\(title(zh.model(for: c)))")
        let session = try asked(session: .claude)
        try followUp(session)
        #expect(title(en.model(for: session)) == SessionAgent.claude.shortName + " · Round 2", "\(title(en.model(for: session)))")
    }

    @Test func r3_1_theRoundMarksInsideStay() throws {
        let c = try asked()
        try followUp(c)
        let model = en.model(for: c)
        #expect(model.rows.compactMap(\.roundName) == ["Round 1", "Round 2"], "\(model.rows.compactMap(\.roundName))")
        #expect(zh.model(for: c).rows.compactMap(\.roundName) == ["第 1 轮", "第 2 轮"])
    }

    func aiCommand(_ name: String, commands: [Command], text: String = "did a and b") throws -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = commands
        _ = c.handleKeyDown(at)
        type(name, c)
        _ = c.handleKeyDown(tab)
        try #require(c.draftCommand?.name == name, "the premise: @\(name) picked: \(c.draft)")
        type(text, c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("```drafts\nDone: A.\n---\nDone: A, and B.\n```")]), isFinal: true, id: 1)
        try #require(c.isAIChat && c.chatRound == 1, "the premise: @\(name)'s round 1: \(c.choices.map(\.text))")
        return c
    }

    @Test func r3_1_anAICommandWithNoSummaryIsItsNameAlone() throws {
        let weekly = CustomCommand(name: "weekly", type: .prompt, prompt: "Make a weekly report.")
        let c = try aiCommand("weekly", commands: Command.catalog([weekly]))
        #expect(title(en.model(for: c)) == "@weekly", "was \"@weekly · Round 1\": \(title(en.model(for: c)))")
        #expect(title(zh.model(for: c)) == "@weekly", "was 「@weekly · 第 1 轮」: \(title(zh.model(for: c)))")
        try followUp(c, "one line", answer: "```drafts\nDone.\n```")
        #expect(title(en.model(for: c)) == "@weekly · Round 2", "\(title(en.model(for: c)))")
    }

    @Test func r3_1_anAICommandWithASummaryIsAsToday() throws {
        let c = try aiCommand("improve", commands: Command.catalog([]), text: "hello")
        #expect(title(en.model(for: c)) == "@improve · Polish", "\(title(en.model(for: c)))")
    }

    @Test func r3_2_theDetailDoesNotNameWhoAnswered() throws {
        let c = try asked(session: .claude)
        let claude = PanelPresenter.Answer(by: .claudeSession, newConversation: true, tokens: 12_345)
        #expect(presenter("en", elapsed: 2, answer: claude).model(for: c).detail == "new conversation · 12k tokens · 2.0s",
                "was \"Claude Code · new conversation · …\": \(String(describing: presenter("en", elapsed: 2, answer: claude).model(for: c).detail))")
        #expect(presenter("zh-Hans", elapsed: 2, answer: claude).model(for: c).detail == "新对话 · 12k tokens · 2.0s",
                "\(String(describing: presenter("zh-Hans", elapsed: 2, answer: claude).model(for: c).detail))")
        let kiro = try asked(session: .kiro)
        #expect(presenter("en", elapsed: 1.2, answer: .init(by: .kiroSession)).model(for: kiro).detail == "1.2s",
                "was \"Kiro CLI · 1.2s\": \(String(describing: presenter("en", elapsed: 1.2, answer: .init(by: .kiroSession)).model(for: kiro).detail))")
        let provider = try asked()
        #expect(presenter("en", elapsed: 2.6, answer: .init(by: .provider)).model(for: provider).detail == "2.6s",
                "was \"AI provider · 2.6s\": \(String(describing: presenter("en", elapsed: 2.6, answer: .init(by: .provider)).model(for: provider).detail))")
        #expect(presenter("zh-Hans", elapsed: 2.6, answer: .init(by: .provider)).model(for: provider).detail == "2.6s",
                "was 「AI 服务 · 2.6s」: \(String(describing: presenter("zh-Hans", elapsed: 2.6, answer: .init(by: .provider)).model(for: provider).detail))")
        #expect(presenter("en", fromCache: true, answer: .init(by: .provider)).model(for: provider).detail == "cached",
                "was \"AI provider · cached\": \(String(describing: presenter("en", fromCache: true, answer: .init(by: .provider)).model(for: provider).detail))")
    }

    @Test func r3_2_theOtherPartsOfTheDetailStay() throws {
        let c = try asked(session: .claude)
        let plain: PanelPresenter.Answer? = nil
        #expect(presenter("en", elapsed: 1, hidden: 1, answer: plain).model(for: c).detail == "1 item hidden from the AI · 1.0s",
                "\(String(describing: presenter("en", elapsed: 1, hidden: 1, answer: plain).model(for: c).detail))")
        #expect(presenter("en", elapsed: 1, shortened: true, answer: plain).model(for: c).detail == "earlier rounds shortened · 1.0s",
                "\(String(describing: presenter("en", elapsed: 1, shortened: true, answer: plain).model(for: c).detail))")
        let noTokens = presenter("en", elapsed: 1, answer: .init(by: .claudeSession, tokens: 0)).model(for: c).detail ?? ""
        #expect(!noTokens.contains("tokens") && !noTokens.contains("new conversation") && noTokens.hasSuffix("1.0s"), "\(noTokens)")
        let provider = try asked()
        #expect(presenter("en", elapsed: 1, note: "Claude Code couldn't answer", answer: .init(by: .provider)).model(for: provider).detail
                == "Claude Code couldn't answer · 1.0s")
        #expect(presenter("en", elapsed: 1, notice: "Something to say", answer: plain).model(for: c).detail == "Something to say")
    }

    @Test func r4_1_replysAnswerRowsHaveNoTag() throws {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.commands = Command.catalog([])
        c.inputLanguages = [.chinese, .english]
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("reply", c)
        _ = c.handleKeyDown(tab)
        guard case let .readClipboard(read)? = c.handleKeyDown(controlV).effects.last else {
            Issue.record("the premise: ⌃V reads the clipboard")
            return
        }
        _ = c.pasted(.text("Lunch?"), id: read)
        guard case let .startCommand(_, _, id)? = c.handleKeyDown(enterKey).effects.first else {
            Issue.record("the premise: ⏎ asks for the replies")
            return
        }
        _ = c.receive(ConversionResult(versions: [CandidateLine("Sure"), CandidateLine("OK"), CandidateLine("No")]), isFinal: true, id: id)
        for (language, presenter) in [("en", en), ("zh-Hans", zh)] {
            let rows = presenter.model(for: c).rows.filter { ["Sure", "OK", "No"].contains($0.text) }
            try #require(rows.count == 3, "the premise: three replies shown: \(presenter.model(for: c).rows.map(\.text))")
            #expect(rows.allSatisfy { $0.comment.isEmpty }, "\(language): was \"reply\" / 「回复」 on each: \(rows.map(\.comment))")
        }
    }

    @Test func r4_1_otherCommandsKeepTheirTags() throws {
        #expect(InterfaceWords(language: "en").answerLabel(nil) == "answer")
        #expect(InterfaceWords(language: "zh-Hans").answerLabel(nil) == "回答")
        let stock = try #require(Command.catalog([CustomCommand(name: "stock", type: .run, argv: ["stock", "{input}"])])
            .first { $0.name == "stock" })
        #expect(InterfaceWords(language: "en").answerLabel(stock) == "output")
    }

    @Test func r4_2_askAIsRowsHaveNoHintUnderThem() throws {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        c.readsFrontContext = { true }
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("move the meeting", c)
        try #require(!c.questionAskRows.isEmpty && !c.aheadSaysUnreadable, "the premise: Ask AI's rows offered: \(c.draft)")
        for presenter in [en, zh] {
            let status = presenter.model(for: c).status
            let said: String? = if case let .hint(text) = status { text } else { nil }
            #expect(status == .none || said?.isEmpty == true, "\(presenter.language): was \"⏎ → ask\" / 「⏎ → 提问」: \(status)")
        }
        #expect(en.model(for: c).rows.prefix(c.questionAskRows.count).allSatisfy { $0.action == "do it" },
                "\(en.model(for: c).rows.map { $0.action ?? "-" })")
    }

    @Test func r4_3_aValueRowSaysInsertOnce() throws {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("6*7", c)
        try #require(c.oneAtRows.first == .value("42"), "the premise: \"@6*7\" answers 42 first: \(c.oneAtRows)")
        let english = try #require(en.model(for: c).rows.first), chinese = try #require(zh.model(for: c).rows.first)
        #expect(english.text == "= 42" && english.lead == "6*7", "\(english.text) \(String(describing: english.lead))")
        #expect(english.comment.isEmpty, "was \"insert\" beside the action \"insert\": \(english.comment)")
        #expect(chinese.comment.isEmpty, "was 「上屏」 beside the action 「上屏」: \(chinese.comment)")
        #expect(english.action == "insert" && chinese.action == "上屏", "the action stays: \(String(describing: english.action)) \(String(describing: chinese.action))")
    }
}
