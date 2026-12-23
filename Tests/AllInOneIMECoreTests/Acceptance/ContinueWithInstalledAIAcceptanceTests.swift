import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ContinueWithInstalledAIAcceptanceTests {
    typealias Destination = ChatHandoff.Destination
    typealias Maker = ContinueByMakerAcceptanceTests

    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    static let everyCLI: Set<String> = ["claude", "codex", "gemini", "kiro-cli"]
    static let claudeApp = "com.anthropic.claudefordesktop", codexApp = "com.openai.codex", chatGPTApp = "com.openai.chat"
    static let everyApp: Set<String> = [claudeApp, codexApp, chatGPTApp]
    static let companies = ["Claude", "Anthropic", "ChatGPT", "OpenAI", "Codex", "Gemini", "Google", "Kiro", "Antigravity"]
    static let region = "us-west-2"
    static let said = "It is by the sea."

    struct Model: Sendable, CustomTestStringConvertible {
        var name: String
        var provider: Provider
        var model: String?
        var baseURL: String?
        var testDescription: String { name }
    }

    static let cloud = Model(name: "AllInOneIME Cloud", provider: .hosted)
    static let apple = Model(name: "Apple's on-device model", provider: .apple)
    static let deepSeek = Model(name: "DeepSeek", provider: .openai, model: "deepseek-chat", baseURL: "https://api.deepseek.com/v1")
    static let llama = Model(name: "Llama", provider: .openai, model: "meta-llama/llama-3.3-70b-instruct", baseURL: Maker.openRouter)
    static let nova = Model(name: "Bedrock's Nova", provider: .bedrock, model: "amazon.nova-pro-v1:0")
    static let noMaker = [cloud, apple, deepSeek, llama, nova]

    struct Mac: Sendable {
        var programs: Set<String> = []
        var apps: Set<String> = []
        var agent: AgentKind = .claude
        var command: [String] = []
        var order: [Destination]?
    }

    final class Rig {
        let host: FakeHost
        let config: Locked<Config>
        let programs: Locked<Set<String>>
        let apps: Locked<Set<String>>
        let started = Locked<[(arguments: [String], prompt: String)]>(initialState: [])
        let resumed = Locked<[String]>(initialState: [])
        let stub = StubHTTP()
        let fake = FakeClaude()
        let session: ClaudeSessionManager

        init(_ model: Model, _ mac: Mac, hidden: [String] = [], session agent: SessionAgent? = nil) throws {
            var config = Config.default
            config.uiLanguage = "en"
            config.setOrder([Language.chinese, .english])
            config.provider = model.provider
            config.region = ContinueWithInstalledAIAcceptanceTests.region
            if model.provider == .bedrock, let id = model.model { config.modelId = id }
            if model.provider == .openai { config.openai = ProviderSettings(model: model.model, baseURL: model.baseURL) }
            config.agent = mac.agent
            config.agentCommand = mac.command
            config.questionContinueIn = mac.order
            config.redaction = RedactionSettings(enabled: !hidden.isEmpty, customWords: hidden)
            if let agent { config.questionBackend = QuestionBackend(agent) }
            let (box, programs, apps) = (Locked(initialState: config), Locked(initialState: mac.programs), Locked(initialState: mac.apps))
            (self.config, self.programs, self.apps) = (box, programs, apps)
            let folder = TestScratch.temporary("continue-\(UUID().uuidString)")
            if agent == .kiro {
                var kiro = ACPBackend.kiro
                kiro.base = folder
                session = ClaudeSessionManager(backend: kiro, launcher: fake, answerClock: ManualClock())
            } else {
                session = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), answerClock: ManualClock(),
                                               userSettings: { nil })
            }
            let session = self.session
            try Self.answers(stub)
            let said = ContinueWithInstalledAIAcceptanceTests.said
            let onDevice = model.provider == .apple ? StubAppleModel(answer: [said]) : StubAppleModel(.appleIntelligenceNotEnabled)
            let converter = Converter(
                client: BedrockClient(session: stub.session()), loadConfig: { box.withLock { $0 } },
                loadCredentials: TemperatureRetryTests.credentials, loadKey: { _, _ in "v1.session" }, loadJargon: { _ in [] },
                appleModel: onDevice, questionSessions: agent.map { [$0: session] } ?? [:], hasAWSProfile: { _ in false })
            var services = SessionServices(converter: converter, loadSettings: { box.withLock { $0 } })
            let engine = FakeEngine()
            services.levelOne = { .engine(engine) }
            services.agentInstalled = { kind, custom in
                kind.program(custom: custom).map { program in programs.withLock { $0.contains(program) } } ?? false
            }
            services.appInstalled = { id in apps.withLock { $0.contains(id) } }
            let (started, resumed) = (started, resumed)
            services.continueInAgent = { arguments, prompt in started.withLock { $0.append((arguments, prompt)) } }
            services.continueClaudeSession = { followUp in resumed.withLock { $0.append(followUp) } }
            host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
        }

        deinit { session.stop() }

        static func answers(_ stub: StubHTTP) throws {
            func stream(_ events: String...) -> StubURLProtocol.Response {
                StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                         chunks: events.map { Data("data: \($0)\n\n".utf8) })
            }
            let said = ContinueWithInstalledAIAcceptanceTests.said
            stub.register(host: try #require(HostedService.host), stream(#"{"text":"\#(said)"}"#, #"{"stop":"end_turn"}"#))
            for host in ["api.deepseek.com", "openrouter.ai", "api.openai.com"] {
                stub.register(host: host, stream(#"{"choices":[{"index":0,"delta":{"content":"\#(said)"},"finish_reason":null}]}"#,
                                                 #"{"choices":[{"index":0,"delta":{},"finish_reason":"stop"}]}"#, "[DONE]"))
            }
            stub.register(host: "generativelanguage.googleapis.com",
                          stream(#"{"candidates":[{"content":{"parts":[{"text":"\#(said)"}]},"finishReason":"STOP"}]}"#))
            stub.register(host: "api.anthropic.com", StubURLProtocol.Response(
                status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [RedactionTests.claudeAnswer(said)]))
            stub.register(host: "bedrock-runtime.\(ContinueWithInstalledAIAcceptanceTests.region).amazonaws.com",
                          try TemperatureRetryTests.bedrockAnswer())
        }

        func ask(_ question: String) {
            host.press(FakeHost.at)
            host.type("question")
            host.press(FakeHost.tab)
            host.type(question)
            host.press(FakeHost.enter)
        }

        func answered(by backend: QuestionBackend = .provider) -> Bool {
            let host = self.host
            return host.settle { host.composer.isQuestionChat && host.composer.phase == .choosing } && host.session.lastAnswer?.by == backend
        }

        func applied(programs: Set<String> = [], apps: Set<String> = []) {
            self.programs.withLock { $0 = programs }
            self.apps.withLock { $0 = apps }
            host.send(.configChanged)
        }

        func button(_ language: String) -> PanelModel.Chat.ContinueButton? {
            let config = self.config.withLock { $0 }
            return PanelPresenter(config: config, language: language, terms: .mac, agent: config.agent, agentCommand: config.agentCommand)
                .model(for: host.composer).chat?.continueButton
        }

        func click(_ digit: Int = 0) -> (went: String, text: String) {
            let (copied, opened, ran) = (host.copied.count, host.opened.count, started.withLock { $0.count })
            host.send(.handoff(digit))
            let copies = Array(host.copied.dropFirst(copied))
            let links = host.opened.dropFirst(opened).compactMap(URL.init(string:))
            let runs = Array(started.withLock { $0 }.dropFirst(ran))
            let went = copies.map { _ in "copy" } + links.map { "open " + Maker.base($0) } + runs.map { "run " + ($0.arguments.first ?? "") }
            let texts = copies + links.compactMap { Maker.linkText($0) } + runs.map(\.prompt)
            return (went.joined(separator: ", "), texts.joined(separator: "\n"))
        }
    }

    static func expectButton(_ rig: Rig, says name: String?, _ when: String = "", panel: Bool = true,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        for (language, copy) in [("en", "Copy the conversation"), ("zh-Hans", "复制对话")] {
            let said = name.map { language == "en" ? "Continue in \($0)" : "在 \($0) 中继续" } ?? copy
            let button = rig.button(language)
            #expect(button?.accessibilityLabel == said, "\(when) \(language): \(String(describing: button))", sourceLocation: sourceLocation)
            #expect(button?.label == (name == nil ? said : "↗ " + said), "\(when) \(language): \(String(describing: button))",
                    sourceLocation: sourceLocation)
            guard name == nil, let button else { continue }
            #expect(!companies.contains { button.hint.contains($0) }, "\(when) \(language): \(button.hint)", sourceLocation: sourceLocation)
        }
        guard panel else { return }
        #expect(rig.host.panel?.chat?.continueButton == rig.button("en"), "\(when): not what the panel shows", sourceLocation: sourceLocation)
    }

    static func expectClick(_ rig: Rig, goes: String, asked: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = rig.host.composer.chatRounds.last?.answer ?? ""
        let (went, text) = rig.click()
        #expect(went == goes, "\(went)", sourceLocation: sourceLocation)
        #expect(!answer.isEmpty && text.contains(asked) && text.contains(answer), "handed on: \(text)", sourceLocation: sourceLocation)
        #expect(rig.resumed.withLock { $0.isEmpty } && !rig.host.composer.isQuestionChat, "the panel should close",
                sourceLocation: sourceLocation)
        #expect(!rig.host.document.contains(answer), "inserted: \(rig.host.document)", sourceLocation: sourceLocation)
    }

    struct MacCase: Sendable, CustomTestStringConvertible {
        var name: String
        var mac: Mac
        var says: String?
        var goes: String
        var testDescription: String { name }
    }

    static let macCases = [
        MacCase(name: "@agent's Kiro CLI before all", mac: Mac(programs: everyCLI, apps: everyApp, agent: .kiro),
                says: "Kiro CLI", goes: "run kiro-cli"),
        MacCase(name: "@agent's Gemini CLI before all", mac: Mac(programs: everyCLI, apps: everyApp, agent: .gemini),
                says: "Gemini CLI", goes: "run gemini"),
        MacCase(name: "@agent's own command before all",
                mac: Mac(programs: everyCLI.union(["muse"]), apps: everyApp, agent: .custom, command: ["muse", "--"]),
                says: "muse", goes: "run muse"),
        MacCase(name: "@agent's is not here: Claude Code", mac: Mac(programs: ["claude", "codex", "kiro-cli"], apps: everyApp, agent: .gemini),
                says: "Claude Code", goes: "run claude"),
        MacCase(name: "no Claude Code: Codex", mac: Mac(programs: ["codex", "gemini", "kiro-cli"], apps: everyApp), says: "Codex", goes: "run codex"),
        MacCase(name: "@agent's own command is not here: Codex",
                mac: Mac(programs: ["codex", "gemini"], apps: everyApp, agent: .custom, command: ["muse"]), says: "Codex", goes: "run codex"),
        MacCase(name: "no Codex: Gemini CLI", mac: Mac(programs: ["gemini", "kiro-cli"], apps: everyApp), says: "Gemini CLI", goes: "run gemini"),
        MacCase(name: "only Kiro CLI, before the apps", mac: Mac(programs: ["kiro-cli"], apps: everyApp), says: "Kiro CLI", goes: "run kiro-cli"),
        MacCase(name: "no CLI: the Claude app", mac: Mac(apps: everyApp), says: "Claude Code", goes: "open claude://code/new"),
        MacCase(name: "no Claude app: the Codex app", mac: Mac(apps: [codexApp, chatGPTApp], agent: .kiro),
                says: "Codex", goes: "open codex://threads/new"),
        MacCase(name: "only the ChatGPT app", mac: Mac(apps: [chatGPTApp]), says: "ChatGPT", goes: "open https://chatgpt.com/"),
        MacCase(name: "none is here", mac: Mac(), says: nil, goes: "copy"),
        MacCase(name: "none is here, @agent is a command never filled in", mac: Mac(agent: .custom), says: nil, goes: "copy"),
    ]

    @Test(arguments: noMaker, macCases)
    func wish1_anAnswerOfNoKnownMakerGoesOnInAnAIThatIsHere(model: Model, item: MacCase) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(model, item.mac)
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            Self.expectButton(rig, says: item.says)
            Self.expectClick(rig, goes: item.goes, asked: "where is the pier")
        }
    }

    static let orderCases = [
        MacCase(name: "Gemini on the web", mac: Mac(programs: everyCLI, apps: everyApp, order: [.gemini, .claudeCode]), says: "Gemini",
                goes: "copy, open https://gemini.google.com/app"),
        MacCase(name: "copy", mac: Mac(programs: everyCLI, apps: everyApp, order: [.copy, .claudeCode]), says: nil, goes: "copy"),
        MacCase(name: "@agent's", mac: Mac(programs: everyCLI, agent: .gemini, order: [.atAgent, .copy]), says: "Gemini CLI", goes: "run gemini"),
        MacCase(name: "Claude on the web, as the user said", mac: Mac(programs: ["codex"], order: [.claudeWeb, .copy]), says: "Claude",
                goes: "open https://claude.ai/new"),
        MacCase(name: "a CLI that is not here, then ChatGPT", mac: Mac(programs: ["claude"], order: [.kiroCLI, .chatgpt]), says: "ChatGPT",
                goes: "open https://chatgpt.com/"),
    ]

    @Test(arguments: [cloud, apple, deepSeek], orderCases)
    func wish2_theOrderTheUserSetCounts(model: Model, item: MacCase) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(model, item.mac)
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            #expect(rig.host.composer.continueTarget == rig.host.composer.handoffShown.first, "\(rig.host.composer.handoffShown)")
            Self.expectButton(rig, says: item.says)
            Self.expectClick(rig, goes: item.goes, asked: "where is the pier")
        }
    }

    struct MakerCase: Sendable, CustomTestStringConvertible {
        var model: Model
        var mac: Mac
        var says: String
        var goes: String
        var testDescription: String { model.name + " → " + says }
    }

    static let makerCases = [
        MakerCase(model: Model(name: "Claude API", provider: .anthropic), mac: Mac(programs: ["claude", "gemini"], agent: .gemini),
                  says: "Claude Code", goes: "run claude"),
        MakerCase(model: Model(name: "Claude API, no Claude here", provider: .anthropic), mac: Mac(programs: ["gemini"], agent: .gemini),
                  says: "Claude", goes: "open https://claude.ai/new"),
        MakerCase(model: Model(name: "Bedrock's Claude, no Claude here", provider: .bedrock), mac: Mac(programs: ["codex"], apps: [codexApp]),
                  says: "Claude", goes: "open https://claude.ai/new"),
        MakerCase(model: Model(name: "OpenAI's GPT", provider: .openai, model: "gpt-5"), mac: Mac(programs: ["claude"], apps: [claudeApp]),
                  says: "ChatGPT", goes: "open https://chatgpt.com/"),
        MakerCase(model: Model(name: "Gemini API", provider: .gemini), mac: Mac(programs: ["claude"], apps: everyApp),
                  says: "Gemini", goes: "copy, open https://gemini.google.com/app"),
    ]

    @Test(arguments: makerCases)
    func wish3_aKnownMakersAnswerGoesOnWithThatMaker(item: MakerCase) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(item.model, item.mac)
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            Self.expectButton(rig, says: item.says)
            Self.expectClick(rig, goes: item.goes, asked: "where is the pier")
        }
    }

    @Test(arguments: [cloud, apple])
    func wish5_theListKeepsItsEntriesAndTheirOrder(model: Model) async throws {
        let lists: [(Mac, [String])] = [
            (Mac(programs: Self.everyCLI, apps: Self.everyApp, agent: .gemini),
             ["Gemini CLI", "Claude Code", "Kiro CLI", "Claude", "ChatGPT", "Copy"]),
            (Mac(programs: ["codex"], apps: Self.everyApp), ["Claude", "ChatGPT", "Copy"]),
            (Mac(), ["Claude", "ChatGPT", "Copy"]),
            (Mac(programs: Self.everyCLI, order: [.copy, .kiroCLI, .gemini]), ["Copy", "Kiro CLI", "Gemini"]),
        ]
        try await withInterfaceLanguage("en") {
            for (mac, names) in lists {
                let rig = try Rig(model, mac)
                rig.ask("where is the pier")
                try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
                rig.host.press(Self.commandReturn)
                let shown = rig.host.panel?.handoff?.choices.map(\.name)
                #expect(shown == names, "\(String(describing: shown))")
            }
        }
    }

    @Test func wish5_theListsTitleNamesNoCompanyInAnyLanguage() async throws {
        let catalog = InterfaceTextTests.root.appendingPathComponent("Resources/Localizable.xcstrings")
        let tables = try StringCatalog.tables(from: Data(contentsOf: catalog))
        try await withInterfaceLanguage("en") {
            let rig = try Rig(Self.cloud, Mac())
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            rig.host.press(Self.commandReturn)
            func title(_ language: String) -> String? {
                PanelPresenter(config: .default, language: language, terms: .mac).model(for: rig.host.composer).handoff?.title
            }
            #expect(title("en") == "Continue in another AI" && title("zh-Hans") == "在别的 AI 里接着聊")
            for language in StringCatalogCheck.languages {
                let translated = tables[language]?["Continue in another AI"]
                #expect(translated?.isEmpty == false && translated != "Continue in another AI", "\(language): \(translated ?? "none")")
                #expect(!Self.companies.contains { translated?.contains($0) == true }, "\(language): \(translated ?? "none")")
            }
        }
    }

    static let hiddenCases = macCases.filter { ["run gemini", "run codex", "open claude://code/new", "open codex://threads/new",
                                                "open https://chatgpt.com/"].contains($0.goes) }

    @Test(arguments: [cloud, apple], hiddenCases)
    func wish6_whatIsHiddenStaysHidden(model: Model, item: MacCase) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(model, item.mac, hidden: ["zanzibar"])
            rig.ask("how far is zanzibar from the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            Self.expectButton(rig, says: item.says)
            let (went, text) = rig.click()
            #expect(went == item.goes && text.contains("how far is") && text.contains("from the pier"), "\(went): \(text)")
            #expect(text.contains(Self.said), "no answer: \(text)")
            #expect(!text.lowercased().contains("zanzibar"), "in clear: \(text)")
            #expect(!rig.host.opened.contains { $0.lowercased().contains("zanzibar") }, "in clear: \(rig.host.opened)")
        }
    }

    @Test(arguments: [cloud, apple])
    func wish6_theCopyIsWhatTheListsCopyIs(model: Model) async throws {
        try await withInterfaceLanguage("en") {
            func answered() throws -> Rig {
                let rig = try Rig(model, Mac(), hidden: ["zanzibar"])
                rig.ask("how far is zanzibar from the pier")
                try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
                return rig
            }
            let button = try answered(), list = try answered()
            list.host.press(Self.commandReturn)
            let place = try #require(list.host.composer.handoffShown.firstIndex(of: .copy), "the premise: ⌘⏎ has Copy")
            let clicked = button.click(), listed = list.click(place + 1)
            #expect(clicked.went == "copy" && clicked == listed, "clicked: \(clicked)\n⌘⏎'s Copy: \(listed)")
            #expect(clicked.text.contains("from the pier") && clicked.text.contains(Self.said), "\(clicked.text)")
        }
    }

    @Test func wish6_whatIsTypedGoesAlong() async throws {
        try await withInterfaceLanguage("en") {
            let cases = [(Mac(programs: ["codex"]), "run codex"), (Mac(apps: [Self.chatGPTApp]), "open https://chatgpt.com/"), (Mac(), "copy")]
            for (mac, goes) in cases {
                let rig = try Rig(Self.cloud, mac)
                rig.ask("where is the pier")
                try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
                rig.host.type("and the light")
                let (went, text) = rig.click()
                #expect(went == goes && text.contains(Self.said) && text.hasSuffix("and the light"), "\(went): \(text)")
            }
        }
    }

    @Test(arguments: [cloud, deepSeek])
    func wish6_theButtonFollowsWhatIsInstalledAndRemoved(model: Model) async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(model, Mac())
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            Self.expectButton(rig, says: nil, "none")
            rig.applied(programs: ["kiro-cli"])
            Self.expectButton(rig, says: "Kiro CLI", "Kiro CLI installed")
            rig.applied(programs: ["kiro-cli", "codex"], apps: [Self.claudeApp])
            Self.expectButton(rig, says: "Codex", "Codex installed too")
            rig.applied(programs: ["claude", "kiro-cli", "codex"])
            Self.expectButton(rig, says: "Claude Code", "Claude Code installed too")
            rig.applied(apps: [Self.chatGPTApp])
            Self.expectButton(rig, says: "ChatGPT", "the CLIs removed, ChatGPT's app here")
            rig.applied()
            Self.expectButton(rig, says: nil, "all removed")
            rig.applied(programs: ["gemini"])
            Self.expectButton(rig, says: "Gemini CLI", "Gemini CLI installed")
            Self.expectClick(rig, goes: "run gemini", asked: "where is the pier")
        }
    }

    @Test func wish6_thePanelIsSentAgainOnlyWhenItSaysSomethingElse() async throws {
        try await withInterfaceLanguage("en") {
            let rig = try Rig(Self.cloud, Mac(programs: ["codex"]))
            rig.ask("where is the pier")
            try #require(rig.answered(), "the premise: answered, \(rig.host.composer.phase)")
            rig.host.type("and the li")
            func panels() -> Int { rig.host.outputs.filter { if case .panel = $0 { true } else { false } }.count }
            let before = panels()
            for _ in 0..<3 { rig.applied(programs: ["codex"]) }
            #expect(panels() == before, "sent again \(panels() - before) times with nothing changed")
            rig.applied()
            #expect(panels() == before + 1, "sent \(panels() - before) times when Codex was removed")
            Self.expectButton(rig, says: nil, "Codex removed while typing")
            #expect(rig.host.panel?.input?.text == "and the li", "\(String(describing: rig.host.panel?.input))")
        }
    }
}
