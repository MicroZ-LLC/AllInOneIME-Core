import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentAcceptanceTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)

    static let refusal = "AI is off in this app"

    func field(_ config: Config = .default, commands: [Command] = Command.builtins, secureInput: Bool = false,
               aiOff: Bool = false) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.commands = commands
        c.inputLanguages = [.chinese, .english]
        c.setInputMode(.english)
        c.claudeInBackground = config.claudeInBackground && config.agent == .claude
        c.secureInputActive = { secureInput }
        c.aiAllowed = { !aiOff }
        c.aiRefusal = { aiOff ? Self.refusal : nil }
        return c
    }

    func typeKeys(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(ch == "@" ? at : ch == " " ? spaceKey : k(String(ch))) }
    }

    func run(_ text: String, _ c: Composer) -> [Composer.Effect] {
        typeKeys(text, c)
        return c.handleKeyDown(enterKey).effects
    }

    func terminal(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .runInTerminal(prompt) = $0 { return prompt } else { return nil } }
    }

    func background(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .startBackgroundAgent(prompt) = $0 { return prompt } else { return nil } }
    }

    func launched(_ effects: [Composer.Effect]) -> [[String]] {
        effects.compactMap { if case let .launchInTerminal(argv) = $0 { return argv } else { return nil } }
    }

    func notices(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .notice(s) = $0 { return s } else { return nil } }
    }

    func startsAnything(_ effects: [Composer.Effect]) -> Bool {
        effects.contains { effect in
            switch effect {
            case .startConversion, .startCommand, .startPlan, .runInTerminal, .startBackgroundAgent, .launchInTerminal:
                return true
            default: return false
            }
        }
    }

    func inserted(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { effect in
            switch effect {
            case let .commit(s), let .typeOut(s): return s.isEmpty ? Optional<String>.none : s
            case let .replaceSelection(s, _): return s
            default: return Optional<String>.none
            }
        }
    }

    func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func encodeObject(_ config: Config) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try #require(JSONSerialization.jsonObject(with: encoder.encode(config)) as? [String: Any])
    }

    func config(_ agent: AgentKind, _ command: [String] = [], background: Bool = true) -> Config {
        var config = Config.default
        config.agent = agent
        config.agentCommand = command
        config.claudeInBackground = background
        return config
    }

    @Test func s1_agentIsABuiltInTerminalCommandAndClaudeIsNot() {
        #expect(Command.agent.name == "agent")
        #expect(Command.agent.kind == .terminal)
        #expect(Command.agent.custom == nil && Command.agent.plugin == nil && Command.agent.script == nil)
        #expect(Command.builtins.filter { $0.name == "agent" } == [.agent])
        #expect(!Command.builtins.contains { $0.name == "claude" })
        let catalog = Command.catalog([])
        #expect(catalog.contains(.agent))
        #expect(!catalog.contains { $0.name == "claude" })
        #expect(Command.agent.usesAI)
    }

    @Test func s1_parseAndMatching() throws {
        let parsed = try #require(Command.parse("@agent fix the bug"))
        #expect(parsed.command == .agent && parsed.content == "fix the bug")
        let upper = try #require(Command.parse("@Agent fix the bug"))
        #expect(upper.command == .agent)
        #expect(Command.parse("@claude fix the bug") == nil)
        #expect(Command.parse("@claude fix the bug", in: Command.catalog([])) == nil)
        #expect(Command.matching("ag").contains(.agent))
        #expect(Command.matching("cl").isEmpty || !Command.matching("cl").contains { $0.name == "claude" })
        #expect(!Command.matching("claude").contains { $0.name == "claude" })
    }

    @Test func s1_paletteListsAgentAndNoClaude() {
        let catalog = Command.catalog([])
        #expect(Command.palette("agent", in: catalog, usage: CommandUsage()).first == .agent)
        #expect(Command.palette("ag", in: catalog, usage: CommandUsage()).first == .agent)
        #expect(!Command.palette("claude", in: catalog, usage: CommandUsage()).contains { $0.name == "claude" })
        #expect(!Command.palette("cla", in: catalog, usage: CommandUsage()).contains { $0.name == "claude" })
        let all = Command.palette("", in: catalog, usage: CommandUsage(), limit: catalog.count)
        #expect(all == catalog)
    }

    func typeIntoField(_ text: String, _ c: Composer, then finish: KeyEvent = enterKey) -> (field: String, effects: [Composer.Effect]) {
        var field = "", effects: [Composer.Effect] = []
        for ch in text {
            let response = c.handleKeyDown(ch == "@" ? at : ch == " " ? spaceKey : k(String(ch)))
            effects += response.effects
            field += inserted(response.effects).joined()
            if !response.handled { field.append(ch) }
        }
        let enter = c.handleKeyDown(finish)
        effects += enter.effects
        field += inserted(enter.effects).joined()
        return (field + c.draft, effects)
    }

    @Test func s1_typedClaudeIsPlainText() {
        let typed = typeIntoField("@claude fix the bug", field(), then: escKey)
        #expect(!startsAnything(typed.effects), "\(typed.effects)")
        #expect(typed.field == "@claude fix the bug", "\(typed.effects)")
        let unknown = typeIntoField("@zzqx fix the bug", field(), then: escKey)
        #expect(!startsAnything(unknown.effects))
        #expect(unknown.field == "@zzqx fix the bug")
        #expect(notices(typed.effects).allSatisfy { !$0.contains("Claude Code") }, "\(typed.effects)")
        let entered = typeIntoField("@claude fix the bug", field()), unknownEntered = typeIntoField("@zzqx fix the bug", field())
        #expect(terminal(entered.effects).isEmpty && background(entered.effects).isEmpty && launched(entered.effects).isEmpty,
                "\(entered.effects)")
        #expect(entered.field.replacingOccurrences(of: "claude", with: "NAME")
                    == unknownEntered.field.replacingOccurrences(of: "zzqx", with: "NAME")
                    && startsAnything(entered.effects) == startsAnything(unknownEntered.effects),
                "\(entered.field) / \(unknownEntered.field)")
        #expect(notices(entered.effects).allSatisfy { !$0.contains("Claude Code") }, "\(entered.effects)")
    }

    @Test func s1_typedClaudeIsPlainTextEvenWithAIOffOrSecureInput() {
        let off = typeIntoField("@claude fix the bug", field(aiOff: true))
        #expect(!notices(off.effects).contains(Self.refusal), "\(off.effects)")
        let offLeft = typeIntoField("@claude fix the bug", field(aiOff: true), then: escKey)
        #expect(!notices(offLeft.effects).contains(Self.refusal), "\(offLeft.effects)")
        #expect(!startsAnything(offLeft.effects) && offLeft.field == "@claude fix the bug")
        let secure = typeIntoField("@claude fix the bug", field(secureInput: true), then: escKey)
        #expect(!startsAnything(secure.effects) && secure.field == "@claude fix the bug", "\(secure.effects)")
        let secureEntered = typeIntoField("@claude fix the bug", field(secureInput: true))
        #expect(terminal(secureEntered.effects).isEmpty && background(secureEntered.effects).isEmpty
                    && launched(secureEntered.effects).isEmpty, "\(secureEntered.effects)")
    }

    @Test func s1_aCustomCommandNamedClaudeIsAllowedAndRuns() throws {
        let mine = CustomCommand(name: "claude", type: .prompt, prompt: "Answer like a pirate.")
        #expect(mine.problem(among: []) == nil)
        let catalog = Command.catalog([mine])
        let command = try #require(catalog.first { $0.name == "claude" })
        #expect(command.custom == mine && command.kind == .generate)
        let parsed = try #require(Command.parse("@claude hello", in: catalog))
        #expect(parsed.command == command && parsed.content == "hello")
        let c = field(commands: catalog)
        let effects = run("@claude hello", c)
        #expect(terminal(effects).isEmpty && background(effects).isEmpty, "\(effects)")
        #expect(effects.contains { if case .startCommand = $0 { return true } else { return false } }, "\(effects)")

        let term = CustomCommand(name: "claude", type: .terminal, argv: ["claude", "-p", CustomCommand.placeholder])
        #expect(term.problem(among: []) == nil)
        let termCatalog = Command.catalog([term])
        let tc = field(commands: termCatalog)
        let termEffects = run("@claude fix", tc)
        #expect(launched(termEffects) == [term.arguments(for: "fix")], "\(termEffects)")
        #expect(terminal(termEffects).isEmpty && background(termEffects).isEmpty)
    }

    @Test func s1_aCustomCommandNamedAgentIsTakenAndHidden() {
        let mine = CustomCommand(name: "agent", type: .prompt, prompt: "Something else.")
        #expect(mine.problem(among: []) == .nameTaken)
        #expect(CustomCommand(name: "Agent", type: .prompt, prompt: "x").problem(among: []) == .nameTaken)
        let catalog = Command.catalog([mine])
        #expect(catalog.filter { $0.name == "agent" } == [.agent])
    }

    @Test func s2_theFourKinds() {
        #expect(AgentKind.allCases == [.claude, .gemini, .kiro, .custom])
        #expect(AgentKind.allCases.map(\.rawValue) == ["claude", "gemini", "kiro", "custom"])
    }

    @Test func s2_namesShown() {
        #expect(AgentKind.claude.displayName() == "Claude Code")
        #expect(AgentKind.gemini.displayName() == "Gemini CLI")
        #expect(AgentKind.kiro.displayName() == "Kiro CLI")
        #expect(AgentKind.custom.displayName(custom: ["muse", "--"]) == "muse")
        #expect(AgentKind.custom.displayName(custom: ["/opt/homebrew/bin/muse", "--"]) == "muse")
        #expect(AgentKind.custom.displayName(custom: ["~/bin/my-agent"]) == "my-agent")
        #expect(AgentKind.gemini.displayName(custom: ["muse", "--"]) == "Gemini CLI")
        #expect(AgentKind.claude.displayName(custom: ["muse"]) == "Claude Code")
        #expect(!AgentKind.custom.displayName().isEmpty)
        #expect(!AgentKind.custom.displayName(custom: []).isEmpty)
    }

    @Test func s2_programs() {
        #expect(AgentKind.claude.program() == "claude")
        #expect(AgentKind.gemini.program() == "gemini")
        #expect(AgentKind.kiro.program() == "kiro-cli")
        #expect(AgentKind.custom.program(custom: ["muse", "--"]) == "muse")
        #expect(AgentKind.custom.program(custom: ["/opt/homebrew/bin/muse", "--"]) == "/opt/homebrew/bin/muse")
        #expect(AgentKind.kiro.program(custom: ["muse"]) == "kiro-cli")
        #expect(AgentKind.custom.program() == nil)
        #expect(AgentKind.custom.program(custom: []) == nil)
        #expect(AgentKind.custom.program(custom: [""]) == nil)
        #expect(AgentKind.custom.program(custom: ["   ", "--"]) == nil)
    }

    @Test func s2_terminalArgumentsWithoutThePrompt() {
        #expect(AgentKind.claude.terminalArguments() == ["claude", "--"])
        #expect(AgentKind.gemini.terminalArguments() == ["gemini", "-i"])
        #expect(AgentKind.kiro.terminalArguments() == ["kiro-cli", "chat"])
        #expect(AgentKind.custom.terminalArguments(custom: ["muse", "--"]) == ["muse", "--"])
        #expect(AgentKind.custom.terminalArguments(custom: ["muse"]) == ["muse"])
        #expect(AgentKind.custom.terminalArguments(custom: ["/usr/local/bin/aider", "--yes", "--message"])
                == ["/usr/local/bin/aider", "--yes", "--message"])
        #expect(AgentKind.gemini.terminalArguments(custom: ["muse", "--"]) == ["gemini", "-i"])
        #expect(AgentKind.custom.terminalArguments() == nil)
        #expect(AgentKind.custom.terminalArguments(custom: []) == nil)
        #expect(AgentKind.custom.terminalArguments(custom: ["", "--"]) == nil)
        #expect(AgentKind.custom.terminalArguments(custom: [" \t", "--"]) == nil)
    }

    @Test func s2_onlyClaudeCodeRunsInTheBackground() {
        #expect(AgentKind.claude.supportsBackground)
        #expect(!AgentKind.gemini.supportsBackground)
        #expect(!AgentKind.kiro.supportsBackground)
        #expect(!AgentKind.custom.supportsBackground)
    }

    @Test func s2_defaults() throws {
        #expect(Config.default.agent == .claude)
        #expect(Config.default.agentCommand == [])
        let empty = try decode("{}")
        #expect(empty.agent == .claude && empty.agentCommand == [])
    }

    @Test func s2_decodesEveryKind() throws {
        #expect(try decode(#"{"agent":"claude"}"#).agent == .claude)
        #expect(try decode(#"{"agent":"gemini"}"#).agent == .gemini)
        #expect(try decode(#"{"agent":"kiro"}"#).agent == .kiro)
        let custom = try decode(#"{"agent":"custom","agentCommand":["muse","--"]}"#)
        #expect(custom.agent == .custom && custom.agentCommand == ["muse", "--"])
        let commandOnly = try decode(#"{"agentCommand":["muse","--"]}"#)
        #expect(commandOnly.agent == .claude && commandOnly.agentCommand == ["muse", "--"])
    }

    @Test func s2_unknownKindIsClaudeCodeAndTheRestStillReads() throws {
        for value in [#""martian""#, #""Claude""#, #""""#, "null"] {
            let config = try decode(#"{"agent":\#(value),"maxTokens":900,"claudeInBackground":false}"#)
            #expect(config.agent == .claude, "\(value)")
            #expect(config.maxTokens == 900 && !config.claudeInBackground, "\(value)")
            #expect(try encodeObject(config)["agent"] as? String == "claude", "\(value)")
        }
    }

    @Test func s2_bothKeysAreWrittenBack() throws {
        let defaults = try encodeObject(.default)
        #expect(defaults["agent"] as? String == "claude")
        #expect(defaults["agentCommand"] as? [String] == [])
        let old = try encodeObject(decode(#"{"maxTokens":900}"#))
        #expect(old["agent"] as? String == "claude" && old["agentCommand"] as? [String] == [])
        for kind in AgentKind.allCases {
            let object = try encodeObject(config(kind, ["muse", "--"]))
            #expect(object["agent"] as? String == kind.rawValue)
            #expect(object["agentCommand"] as? [String] == ["muse", "--"])
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let text = String(decoding: try encoder.encode(config(.custom, ["/opt/bin/muse", "--"])), as: UTF8.self)
        #expect(text.contains(#""agent":"custom","agentCommand":["/opt/bin/muse","--"]"#), "\(text)")
    }

    @Test func s2_roundTrips() throws {
        for kind in AgentKind.allCases {
            for command in [[], ["muse", "--"], ["/Applications/My Agent.app/Contents/MacOS/agent", "--prompt"]] {
                let original = config(kind, command, background: false)
                let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(original))
                #expect(back.agent == kind && back.agentCommand == command && !back.claudeInBackground)
                #expect(back == original)
            }
        }
    }

    @Test func s3_thePromptGoesWholeAndAsTyped() {
        let long = String(repeating: "refactor the parser and keep the tests green ", count: 60)
            .trimmingCharacters(in: .whitespaces)
        for prompt in [long, "-rf everything", "fix \"quotes\" and $HOME and `ticks`; rm -rf /"] {
            let c = field(config(.gemini))
            let effects = run("@agent " + prompt, c)
            #expect(terminal(effects) == [prompt], "\(prompt.prefix(20)): \(effects)")
        }
    }

    @Test func s3_theBuiltInAgentsTakeThePromptAsTheirLastArgumentsValue() {
        #expect(AgentKind.claude.terminalArguments()?.last == "--")
        #expect(AgentKind.kiro.terminalArguments()?.last == "chat")
        #expect(AgentKind.gemini.terminalArguments()?.last == "-i")
        #expect(AgentKind.gemini.terminalArguments()?.contains("--") == false)
    }

    @Test func s4_theProgramAgentNeedsIsTheChosenAgents() throws {
        for kind in [AgentKind.claude, .gemini, .kiro] {
            #expect(Command.agent.program(agent: kind) == kind.program(), "\(kind)")
        }
        #expect(Command.agent.program(agent: .gemini) == "gemini")
        #expect(Command.agent.program(agent: .kiro) == "kiro-cli")
        #expect(Command.agent.program(agent: .custom, custom: ["muse", "--"]) == "muse")
        #expect(Command.agent.program == "claude")
        #expect(AgentKind.custom.program(custom: []) == nil && AgentKind.custom.terminalArguments(custom: []) == nil)
        let tr = try #require(Command.catalog([CustomCommand(name: "tr", type: .run, argv: ["tr", "a-z", "A-Z"])])
            .first { $0.name == "tr" })
        #expect(tr.program == "tr")
        #expect(tr.program(agent: .gemini) == tr.program && tr.program(agent: .custom, custom: ["muse", "--"]) == tr.program)
        #expect(Command.question.program(agent: .kiro) == nil)
    }

    @Test func s5_claudeCodeInTheBackground() {
        let c = field(config(.claude, background: true))
        let effects = run("@agent fix the bug", c)
        #expect(background(effects) == ["fix the bug"], "\(effects)")
        #expect(terminal(effects).isEmpty)
        #expect(inserted(effects).isEmpty)
    }

    @Test func s5_claudeCodeInTerminalWithBackgroundOff() {
        let c = field(config(.claude, background: false))
        let effects = run("@agent fix the bug", c)
        #expect(terminal(effects) == ["fix the bug"], "\(effects)")
        #expect(background(effects).isEmpty)
        #expect(inserted(effects).isEmpty)
    }

    @Test(arguments: [AgentKind.gemini, .kiro, .custom])
    func s5_otherAgentsAlwaysOpenTerminal(_ kind: AgentKind) {
        for on in [true, false] {
            let c = field(config(kind, ["muse", "--"], background: on))
            #expect(!c.claudeInBackground)
            let effects = run("@agent fix the bug", c)
            #expect(terminal(effects) == ["fix the bug"], "\(kind) \(on): \(effects)")
            #expect(background(effects).isEmpty && launched(effects).isEmpty)
            #expect(inserted(effects).isEmpty)
        }
    }

    @Test func s5_theBackgroundSettingStaysWithItsKey() throws {
        #expect(Config.default.claudeInBackground)
        let picked = try decode(#"{"agent":"gemini","claudeInBackground":true}"#)
        #expect(picked.agent == .gemini && picked.claudeInBackground)
        let object = try encodeObject(picked)
        #expect(object["claudeInBackground"] as? Bool == true)
        #expect(try decode(#"{"agent":"kiro","claudeInBackground":false}"#).claudeInBackground == false)
    }

    @Test func s6_tasksIsUnchanged() {
        #expect(Command.tasks.name == "tasks" && Command.tasks.kind == .agents)
        #expect(Command.builtins.contains(.tasks))
        let c = field()
        let effects = run("@tasks ", c)
        #expect(effects.contains { if case .listAgents = $0 { return true } else { return false } }, "\(effects)")
    }

    @Test func s6_theComposersTextSaysAgentNotClaude() {
        for messages in [Composer.Messages.chinese, Composer.Messages.english] {
            let text = String(describing: messages)
            #expect(!text.contains("@claude"), "\(text)")
        }
    }

    @Test(arguments: [AgentKind.claude, .gemini, .kiro, .custom])
    func s8_refusedDuringSecureInput(_ kind: AgentKind) {
        for on in [true, false] {
            let c = field(config(kind, ["muse", "--"], background: on), secureInput: true)
            let effects = run("@agent fix the bug", c)
            #expect(!startsAnything(effects), "\(kind) \(on): \(effects)")
            #expect(!notices(effects).isEmpty, "\(kind): no notice")
            #expect(inserted(effects).isEmpty, "\(kind): \(effects)")
        }
    }

    @Test(arguments: [AgentKind.claude, .gemini, .kiro, .custom])
    func s8_refusedInAnAppWithAIOff(_ kind: AgentKind) {
        for on in [true, false] {
            let c = field(config(kind, ["muse", "--"], background: on), aiOff: true)
            let effects = run("@agent fix the bug", c)
            #expect(!startsAnything(effects), "\(kind) \(on): \(effects)")
            #expect(notices(effects).contains(Self.refusal), "\(kind): \(effects)")
            #expect(inserted(effects).isEmpty)
            #expect(c.draft == "@agent fix the bug")
        }
    }

    @Test func s8_nothingTypedAfterAgentStartsNothing() {
        let c = field()
        let effects = run("@agent ", c)
        #expect(!startsAnything(effects), "\(effects)")
    }

    @Test func s9_theScoreMoves() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var usage = CommandUsage()
        for _ in 0..<3 { usage.record("claude", now: now) }
        usage.record("note", now: now)
        let before = usage.score("claude", now: now)
        #expect(before > 2.9)
        usage.migrateRenamed(from: "claude", to: "agent")
        #expect(abs(usage.score("agent", now: now) - before) < 1e-9)
        #expect(usage.score("claude", now: now) == 0)
        #expect(abs(usage.score("note", now: now) - 1) < 1e-9)
    }

    @Test func s9_onlyOnce() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var usage = CommandUsage()
        for _ in 0..<3 { usage.record("claude", now: now) }
        usage.migrateRenamed(from: "claude", to: "agent")
        let moved = usage.score("agent", now: now)
        usage.migrateRenamed(from: "claude", to: "agent")
        usage.migrateRenamed(from: "claude", to: "agent")
        #expect(abs(usage.score("agent", now: now) - moved) < 1e-9, "the score was moved more than once")
        var none = CommandUsage()
        none.record("note", now: now)
        let copy = none
        none.migrateRenamed(from: "claude", to: "agent")
        #expect(none == copy)
    }

    @Test func s9_thePaletteOrderStaysAsItWas() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var usage = CommandUsage()
        for _ in 0..<5 { usage.record("claude", now: now) }
        for _ in 0..<3 { usage.record("note", now: now) }
        usage.record("translate", now: now)
        var stored = (try? JSONDecoder().decode(CommandUsage.self, from: JSONEncoder().encode(usage))) ?? CommandUsage()
        #expect(stored == usage)
        stored.migrateRenamed(from: "claude", to: "agent")
        let catalog = Command.catalog([])
        let top = Command.palette("", in: catalog, usage: stored, now: now)
        #expect(Array(top.prefix(3)) == [.agent, .note, .translate], "\(top.map(\.name))")
        let unmoved = Command.palette("", in: catalog, usage: usage, now: now)
        #expect(unmoved.first == .note)
    }
}
