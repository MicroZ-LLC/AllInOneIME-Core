import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct ContinueButtonAcceptanceTests {
    typealias Effect = Composer.Effect
    typealias Destination = ChatHandoff.Destination

    static let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    static let listKey = PlatformTerms.mac.command(PlatformTerms.mac.enter)
    static let window = FrontContext(app: "Slack", source: .conversation(name: "general",
                                                                          messages: ["Alice: lunch at 12?", "Bob: ok"]))
    static let words = ["alpha", "beta", "gamma"]
    static let sessionNames: [SessionAgent: String] = [.claude: "Claude", .codex: "Codex", .antigravity: "Antigravity",
                                                        .kiro: "Kiro"]

    static func answer(_ word: String) -> String { "Answer \(word)." }

    static func optionDigit(_ n: Int) -> KeyEvent {
        KeyEvent(keyCode: [0x1D, 0x12][n], characters: ["º", "¡"][n], charactersIgnoringModifiers: String(n), modifiers: .option)
    }

    struct Setup: Sendable {
        var session: SessionAgent?
        var continueIn: [Destination]?
        var programs: Set<String> = ["claude"]
        var agent: AgentKind = .claude
        var agentCommand: [String] = []

        var config: Config {
            var config = Config.default
            config.questionContinueIn = continueIn
            config.agent = agent
            config.agentCommand = agentCommand
            return config
        }
    }

    static func composer(_ setup: Setup) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.setInputMode(.english)
        let config = setup.config, programs = setup.programs
        let installed: (AgentKind) -> Bool = { ChatHandoff.installed($0, in: config, program: programs.contains) }
        let choices = ChatHandoff.choices(config.questionContinueIn, picked: config.agent, installed: installed)
        c.questionSession = setup.session != nil
        c.questionSessionAgent = setup.session ?? .claude
        c.handoffChoices = setup.session.map { ChatHandoff.withSession(choices, agent: $0) } ?? choices
        c.pickedAgent = installed(config.agent) ? config.agent : nil
        c.chatMessages = .english
        return c
    }

    @discardableResult
    static func type(_ text: String, _ c: Composer) -> [Effect] {
        text.flatMap { c.handleKeyDown($0 == " " ? spaceKey : k(String($0))).effects }
    }

    static func requestID(_ effects: [Effect]) -> Int? {
        for effect in effects {
            switch effect {
            case let .startCommand(_, _, id), let .startRefine(_, id): return id
            default: continue
            }
        }
        return nil
    }

    static func ask(_ word: String, _ c: Composer, first: Bool = false) throws -> Int {
        if first {
            _ = c.handleKeyDown(at)
            type("question", c)
            _ = c.handleKeyDown(tab)
        }
        type(word, c)
        return try #require(requestID(c.handleKeyDown(enterKey).effects), "\(word) wasn't asked")
    }

    static func conversation(_ setup: Setup, rounds: Int = 1) throws -> Composer {
        let c = composer(setup)
        for (round, word) in words.prefix(rounds).enumerated() {
            let id = try ask(word, c, first: round == 0)
            _ = c.receive(ConversionResult(versions: [CandidateLine(answer(word), isComplete: true)]), isFinal: true, id: id)
        }
        try #require(c.isQuestionChat && c.phase == .choosing && c.chatRound == rounds,
                     "the premise: \(c.phase), round \(c.chatRound)")
        return c
    }

    static func askedWithTheWindow(_ setup: Setup) throws -> Composer {
        let c = composer(setup)
        try askAboutTheWindow(c)
        return c
    }

    static func askAboutTheWindow(_ c: Composer) throws {
        c.commands = Command.catalog([])
        c.readsFrontContext = { true }
        c.readsWindow = { true }
        _ = c.handleKeyDown(at)
        let typed = type("summarize this page", c)
        var pause: Int?, read: Int?
        for case let .frontPause(id) in typed { pause = id }
        let paused = c.frontPaused(id: try #require(pause, "no typing pause waited for: \(typed)"))
        for case let .readFrontContext(id) in paused where read == nil { read = id }
        _ = c.frontContextRead(window, id: try #require(read, "the window wasn't asked for: \(paused)"))
        let id = try #require(requestID(c.handleKeyDown(enterKey).effects), "nothing was asked")
        _ = c.receive(ConversionResult(versions: [CandidateLine("A plan for noon.", isComplete: true)]), isFinal: true, id: id)
        let withWindow: Bool
        if case .front? = c.attachment { withWindow = true } else { withWindow = false }
        try #require(withWindow && c.isQuestionChat && c.phase == .choosing, "the premise: asked with the window, \(c.phase)")
    }

    static func panel(_ c: Composer, _ setup: Setup, _ language: String = "en") -> PanelModel {
        let config = setup.config
        return PanelPresenter(config: config, language: language, terms: .mac, agent: config.agent,
                              agentCommand: config.agentCommand).model(for: c)
    }

    static func handedOver(_ effects: [Effect]) -> [String] {
        effects.compactMap { effect -> String? in
            switch effect {
            case .copy: return "copy"
            case let .openLink(url): return "open \(url.host ?? "")" + ((url.query ?? "").hasPrefix("q=") ? " with the text" : "")
            case .continueInClaudeCode: return "Claude Code"
            case let .continueInAgent(kind, _): return "agent \(kind.rawValue)"
            case let .continueClaudeSession(followUp): return followUp.isEmpty ? "session" : "session: \(followUp)"
            default: return nil
            }
        }
    }

    static func handedText(_ effects: [Effect]) -> String {
        effects.compactMap { effect -> String? in
            switch effect {
            case let .copy(text): return text
            case let .openLink(url):
                return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
            case let .continueInClaudeCode(prompt), let .continueInAgent(_, prompt): return prompt
            default: return nil
            }
        }.joined(separator: "\n")
    }

    static func inserted(_ effects: [Effect]) -> [String] {
        effects.compactMap { effect -> String? in
            switch effect {
            case let .commit(text), let .commitAfterKey(text), let .typeOut(text), let .replaceSelection(text, _): return text
            default: return nil
            }
        }
    }

    static func expectButton(on c: Composer, _ setup: Setup, naming name: String?,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        for language in ["en", "zh-Hans"] {
            let english = language == "en"
            let copy = english ? "Copy the conversation" : "复制对话"
            let said = name.map { english ? "Continue in \($0)" : "在 \($0) 中继续" } ?? copy
            guard let button = panel(c, setup, language).chat?.continueButton else {
                Issue.record("no button (\(language))", sourceLocation: sourceLocation)
                continue
            }
            #expect(button.label == (name == nil ? said : "↗ " + said), "\(language): \(button.label)",
                    sourceLocation: sourceLocation)
            #expect(button.accessibilityLabel == said, "\(language): \(button.accessibilityLabel)",
                    sourceLocation: sourceLocation)
            #expect(button.hint.contains(listKey), "\(language): \(button.hint)", sourceLocation: sourceLocation)
        }
    }

    static func expectNoButton(_ c: Composer, _ setup: Setup, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(c.continueTarget == nil, "\(when): \(String(describing: c.continueTarget))", sourceLocation: sourceLocation)
        #expect(panel(c, setup).chat?.continueButton == nil, "\(when): a button", sourceLocation: sourceLocation)
        #expect(c.handOff(digit: 0).isEmpty, "\(when): a click did something", sourceLocation: sourceLocation)
    }

    static func clickAndList(_ button: Composer, _ list: Composer) -> (clicked: [Effect], listed: [Effect]) {
        let clicked = button.handOff(digit: 0)
        _ = list.handleKeyDown(commandReturn)
        return (clicked, list.handOff(digit: 1))
    }

    @Test(arguments: SessionAgent.allCases)
    func target_aSessionsConversationGoesOnInThatSession(agent: SessionAgent) throws {
        let setup = Setup(session: agent, programs: ["claude", "kiro-cli"])
        let button = try Self.conversation(setup), list = try Self.conversation(setup)
        #expect(button.continueTarget == .claudeSession && button.handoffShown.first == .claudeSession, "\(button.handoffShown)")
        Self.expectButton(on: button, setup, naming: Self.sessionNames[agent])
        let (clicked, listed) = Self.clickAndList(button, list)
        #expect(clicked == listed, "clicked: \(clicked)\n⌘⏎ then its first: \(listed)")
        if agent == .kiro {
            #expect(Self.handedOver(clicked) == ["agent kiro"], "\(clicked)")
        } else {
            #expect(Self.handedOver(clicked) == ["session"], "\(clicked)")
            #expect(clicked.contains(.notice(Composer.ChatMessages.english.opened(agent))), "\(clicked)")
        }
        #expect(!button.isQuestionChat && Self.inserted(clicked).isEmpty, "the panel closes, nothing inserted: \(clicked)")
    }

    struct ProviderCase: Sendable, CustomTestStringConvertible {
        var name: String
        var setup: Setup
        var target: Destination
        var says: String?
        var handed: [String]
        var testDescription: String { name }
    }

    static let providerCases = [
        ProviderCase(name: "default list: @agent's Claude Code", setup: Setup(programs: ["claude", "gemini"]),
                     target: .claudeCode, says: "Claude Code", handed: ["Claude Code"]),
        ProviderCase(name: "default list: @agent's Gemini CLI", setup: Setup(programs: ["claude", "gemini"], agent: .gemini),
                     target: .geminiCLI, says: "Gemini CLI", handed: ["agent gemini"]),
        ProviderCase(name: "ChatGPT, then copy", setup: Setup(continueIn: [.chatgpt, .copy]), target: .chatgpt, says: "ChatGPT",
                     handed: ["open chatgpt.com with the text"]),
        ProviderCase(name: "Gemini on the web first", setup: Setup(continueIn: [.gemini, .copy]), target: .gemini, says: "Gemini",
                     handed: ["copy", "open gemini.google.com"]),
        ProviderCase(name: "Kiro CLI first", setup: Setup(continueIn: [.kiroCLI, .copy], programs: ["kiro-cli"]),
                     target: .kiroCLI, says: "Kiro CLI", handed: ["agent kiro"]),
        ProviderCase(name: "the custom agent first",
                     setup: Setup(continueIn: [.customAgent, .copy], programs: ["muse"], agentCommand: ["muse", "--"]),
                     target: .customAgent, says: "muse", handed: ["agent custom"]),
        ProviderCase(name: "only agents listed, none installed", setup: Setup(continueIn: [.claudeCode, .kiroCLI], programs: []),
                     target: .copy, says: nil, handed: ["copy"]),
    ]

    @Test(arguments: providerCases)
    func target_aProvidersConversationGoesOnWhereCommandReturnsListStarts(item: ProviderCase) throws {
        let config = item.setup.config, programs = item.setup.programs
        let choices = ChatHandoff.choices(config.questionContinueIn, picked: config.agent,
                                          installed: { ChatHandoff.installed($0, in: config, program: programs.contains) })
        #expect(choices.first == item.target, "the premise: \(choices)")
        let button = try Self.conversation(item.setup), list = try Self.conversation(item.setup)
        #expect(button.continueTarget == item.target && button.handoffShown.first == item.target, "\(button.handoffShown)")
        Self.expectButton(on: button, item.setup, naming: item.says)
        let (clicked, listed) = Self.clickAndList(button, list)
        #expect(!clicked.isEmpty && clicked == listed, "clicked: \(clicked)\n⌘⏎ then its first: \(listed)")
        #expect(Self.handedOver(clicked) == item.handed, "\(clicked)")
        let text = Self.handedText(clicked)
        #expect(text.contains("alpha") && text.contains(Self.answer("alpha")), "\(text)")
        #expect(!button.isQuestionChat && Self.inserted(clicked).isEmpty, "the panel closes, nothing inserted: \(clicked)")
    }

    @Test func click_whatIsTypedOnTheLineGoesAlong() throws {
        for setup in [Setup(session: .claude), Setup()] {
            let button = try Self.conversation(setup), list = try Self.conversation(setup)
            Self.type("and four", button)
            Self.type("and four", list)
            let answeredBy = setup.session == nil ? "a provider" : "the session"
            #expect(Self.panel(button, setup).chat?.continueButton != nil, "\(answeredBy): no button with text typed")
            let (clicked, listed) = Self.clickAndList(button, list)
            #expect(clicked == listed, "clicked: \(clicked)\n⌘⏎ then its first: \(listed)")
            if setup.session == nil {
                #expect(Self.handedOver(clicked) == ["Claude Code"] && Self.handedText(clicked).hasSuffix("and four"),
                        "\(clicked)")
            } else {
                #expect(Self.handedOver(clicked) == ["session: and four"], "\(clicked)")
            }
        }
    }

    @Test func target_askedWithTheWindowTheSessionsAgentStartsAfreshInItsPlace() throws {
        let cases: [(Setup, Destination, String, [String])] = [
            (Setup(session: .claude), .claudeCode, "Claude Code", ["Claude Code"]),
            (Setup(session: .kiro, programs: ["kiro-cli"]), .kiroCLI, "Kiro CLI", ["agent kiro"]),
        ]
        for (setup, target, name, handed) in cases {
            let button = try Self.askedWithTheWindow(setup), list = try Self.askedWithTheWindow(setup)
            #expect(button.continueTarget == target && button.handoffShown.first == target, "\(name): \(button.handoffShown)")
            Self.expectButton(on: button, setup, naming: name)
            let (clicked, listed) = Self.clickAndList(button, list)
            #expect(clicked == listed, "\(name): clicked \(clicked)\n⌘⏎ then its first: \(listed)")
            #expect(Self.handedOver(clicked) == handed, "\(name): \(clicked)")
            #expect(Self.handedText(clicked).contains("A plan for noon."), "\(name): \(clicked)")
        }
    }

    @Test func click_refusedWhereCommandReturnsFirstIsRefused() throws {
        let refusals: [(secure: Bool, noAI: String?)] = [(true, nil), (false, "No AI in this app")]
        for (secure, noAI) in refusals {
            let button = try Self.conversation(Setup()), list = try Self.conversation(Setup())
            for c in [button, list] {
                c.secureInputActive = { secure }
                c.aiRefusal = { noAI }
            }
            let (clicked, listed) = Self.clickAndList(button, list)
            #expect(clicked == listed, "clicked: \(clicked)\n⌘⏎ then its first: \(listed)")
            let said = secure ? Composer.ChatMessages.english.secureInput : noAI ?? ""
            #expect(clicked.contains(.notice(said)) && Self.handedOver(clicked).isEmpty, "\(clicked)")
            #expect(button.isQuestionChat && Self.inserted(clicked).isEmpty, "the conversation should stay: \(clicked)")
        }
    }

    @Test func none_outsideAConversationAndWhileAnAnswerComesIn() throws {
        let setup = Setup()
        let c = Self.composer(setup)
        Self.expectNoButton(c, setup, "nothing typed")
        _ = c.handleKeyDown(Self.at)
        Self.type("question", c)
        _ = c.handleKeyDown(Self.tab)
        Self.type("alpha", c)
        Self.expectNoButton(c, setup, "a question typed, not asked")
        let first = try #require(Self.requestID(c.handleKeyDown(enterKey).effects))
        Self.expectNoButton(c, setup, "asked")
        _ = c.receive(ConversionResult(versions: [CandidateLine("Answer al", isComplete: false)]), isFinal: false, id: first)
        try #require(c.isQuestionChat, "the premise: the conversation is up while its answer comes in")
        Self.expectNoButton(c, setup, "the first answer coming in")
        _ = c.receive(ConversionResult(versions: [CandidateLine(Self.answer("alpha"))]), isFinal: true, id: first)
        #expect(c.continueTarget == .claudeCode && Self.panel(c, setup).chat?.continueButton != nil, "the first answer in")
        let next = try Self.ask("beta", c)
        Self.expectNoButton(c, setup, "the next question asked")
        _ = c.receive(ConversionResult(versions: [CandidateLine("Answer b", isComplete: false)]), isFinal: false, id: next)
        Self.expectNoButton(c, setup, "the next answer coming in")
        _ = c.receive(ConversionResult(versions: [CandidateLine(Self.answer("beta"))]), isFinal: true, id: next)
        #expect(c.continueTarget == .claudeCode && Self.panel(c, setup).chat?.continueButton != nil, "the next answer in")
        _ = c.handleKeyDown(escKey)
        Self.expectNoButton(c, setup, "closed")

        let failed = Self.composer(setup)
        _ = failed.fail("boom", id: try Self.ask("alpha", failed, first: true))
        Self.expectNoButton(failed, setup, "the answer failed")
    }

    @Test func panel_commandReturnsListTakesTheButtonsPlaceUntilItIsHidden() throws {
        let setup = Setup(programs: ["claude", "gemini"])
        let c = try Self.conversation(setup, rounds: 2)
        let before = Self.panel(c, setup)
        #expect(before.chat?.continueButton != nil && before.handoff == nil)
        #expect(before.highlighted == nil && before.input != nil,
                "the next question's line selected, no row: \(String(describing: before.highlighted))")
        #expect(c.handOff(digit: 1).isEmpty && c.handOff(digit: 2).isEmpty && c.isQuestionChat, "a number without the list")
        let target = c.continueTarget
        let effects = c.handleKeyDown(Self.commandReturn).effects
        #expect(c.showsHandoff && c.isQuestionChat && Self.handedOver(effects).isEmpty, "\(effects)")
        let shown = Self.panel(c, setup)
        #expect(shown.handoff?.choices.count == c.handoffShown.count && c.handoffShown.first == target, "\(c.handoffShown)")
        #expect(shown.chat?.continueButton == nil, "a button with the list shown")
        _ = c.handleKeyDown(backspaceKey)
        #expect(!c.showsHandoff && Self.panel(c, setup).chat?.continueButton != nil, "the list hidden: no button")
        _ = c.handleKeyDown(Self.commandReturn)
        let zero = c.handleKeyDown(Self.optionDigit(0)).effects
        #expect(Self.handedOver(zero).isEmpty && c.isQuestionChat, "⌥0 with the list: \(zero)")
        let (clicked, listed) = Self.clickAndList(c, try Self.conversation(setup, rounds: 2))
        #expect(!clicked.isEmpty && clicked == listed, "clicked with the list shown: \(clicked)\n⌘⏎ then its first: \(listed)")
    }

    @Test func keys_theConversationsKeysAreUnchanged() throws {
        let setup = Setup()
        func up() throws -> Composer {
            let c = try Self.conversation(setup, rounds: 2)
            try #require(Self.panel(c, setup).chat?.continueButton != nil, "the premise: the button is there")
            return c
        }
        let enter = try up()
        let entered = enter.handleKeyDown(enterKey).effects
        #expect(Self.inserted(entered).isEmpty && Self.handedOver(entered).isEmpty && Self.requestID(entered) == nil,
                "⏎: \(entered)")
        #expect(enter.isQuestionChat, "⏎ with nothing typed: the panel stays")
        let shift = try up()
        let shifted = shift.handleKeyDown(acceptanceShiftReturn).effects
        #expect(Self.inserted(shifted) == [Self.answer("beta")] && Self.handedOver(shifted).isEmpty, "⇧⏎: \(shifted)")
        let digit = try up()
        let picked = digit.handleKeyDown(k("1")).effects
        #expect(Self.inserted(picked) == [Self.answer("alpha")] && Self.handedOver(picked).isEmpty, "1: \(picked)")
        let arrows = try up()
        let moved = arrows.handleKeyDown(upKey).effects
        #expect(arrows.chatHighlight != nil && Self.panel(arrows, setup).highlighted != nil, "↑ highlights a row")
        let back = arrows.handleKeyDown(escKey).effects
        #expect(arrows.chatHighlight == nil && arrows.isQuestionChat, "Esc on a row: back to the line")
        let closed = arrows.handleKeyDown(escKey).effects
        #expect(!arrows.isQuestionChat, "Esc on the line closes")
        let all = moved + back + closed
        #expect(Self.inserted(all).isEmpty && Self.handedOver(all).isEmpty, "\(all)")
    }

    @Test func keys_noKeyDoesWhatTheButtonDoes() throws {
        func returnWith(_ modifiers: KeyModifiers) -> KeyEvent {
            KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: modifiers)
        }
        let keys: [(String, KeyEvent)] = [("Tab", Self.tab), ("⌥1", Self.optionDigit(1)), ("⌥0", Self.optionDigit(0)),
                                          ("⌥⏎", returnWith(.option)), ("⌃⏎", returnWith(.control)),
                                          ("⇧⌘⏎", returnWith([.shift, .command]))]
        for (name, key) in keys {
            let c = try Self.conversation(Setup())
            let effects = c.handleKeyDown(key).effects
            #expect(Self.handedOver(effects).isEmpty, "\(name) handed the conversation over: \(effects)")
        }
    }

    @Test func aiCommand_theButtonIsInAnAICommandsConversationToo() async throws {
        func improved() async throws -> QCRig {
            let rig = QCRig()
            QCStubProtocol.enqueue(rig.host, .answer(AIDrafts.block(["Hello, world."])))
            await rig.pick("improve")
            await rig.type("helo wrld")
            await rig.key(enterKey)
            try #require(rig.c.isQuestionChat && rig.c.phase == .choosing, "the premise: @improve's conversation, \(rig.c.phase)")
            return rig
        }
        let button = try await improved(), list = try await improved()
        #expect(button.c.continueTarget == .claudeCode && button.c.handoffShown.first == .claudeCode, "\(button.c.handoffShown)")
        let model = PanelPresenter(config: button.config, language: "en", terms: .mac).model(for: button.c)
        #expect(model.chat?.continueButton?.label == "↗ Continue in Claude Code",
                "\(String(describing: model.chat?.continueButton))")
        let clicked = button.c.handOff(digit: 0)
        await list.key(Self.commandReturn)
        let listed = list.c.handOff(digit: 1)
        #expect(!clicked.isEmpty && clicked == listed, "clicked: \(clicked)\n⌘⏎ then its first: \(listed)")
        #expect(Self.handedOver(clicked) == ["Claude Code"] && Self.handedText(clicked).contains("helo wrld"), "\(clicked)")
    }

    @Test func session_theButtonClickedInAFieldGoesOn() async throws {
        try await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            config.provider = .apple
            config.questionContinueIn = [.chatgpt, .copy]
            let fixed = config, engine = FakeEngine()
            let model = StubAppleModel(answer: ["Rust is a language."])
            let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model)
            var services = SessionServices(converter: converter, loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            let host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
            host.press(FakeHost.at)
            host.type("question")
            host.press(FakeHost.tab)
            host.type("what is rust")
            host.press(FakeHost.enter)
            try #require(host.settle { host.composer.isQuestionChat && host.composer.phase == .choosing },
                         "the premise: answered, \(host.composer.phase)")
            #expect(host.composer.continueTarget == .chatgpt)
            #expect(host.panel?.chat?.continueButton?.accessibilityLabel == "Continue in ChatGPT",
                    "\(String(describing: host.panel?.chat?.continueButton))")
            host.send(.handoff(0))
            let opened = try #require(host.opened.last, "nothing opened")
            let q = URLComponents(string: opened)?.queryItems?.first { $0.name == "q" }?.value ?? ""
            #expect(opened.hasPrefix("https://chatgpt.com/") && q.contains("what is rust") && q.contains("Rust is a language."),
                    "\(opened)")
            #expect(!host.composer.isQuestionChat, "the panel should close")
        }
    }
}
