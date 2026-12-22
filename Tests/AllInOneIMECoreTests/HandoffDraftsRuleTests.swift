import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct HandoffDraftsRuleTests {
    let folder = TestScratch.temporary("handoff-drafts-\(UUID().uuidString)")

    static let flag = "--append-system-prompt"
    static let block = "<instructions>"
    static let question = "reply to Ann: yes"
    static let followUp = "shorter"
    static let webs: [SessionWeb] = [.open, .only([]), .only([URL(string: "https://example.com/a")!])]
    static let mcp = SessionMCP([.init(server: MCPServer(name: "docs", transport: .stdio(command: "/bin/echo", args: [], env: [:])),
                                       tools: ["search"])])

    func manager(_ backend: any SessionBackend, _ fake: FakeClaude) -> ClaudeSessionManager {
        backend.agent == .claude
            ? ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), userSettings: { nil })
            : ClaudeSessionManager(backend: backend, launcher: fake)
    }

    func converter(_ session: ClaudeSessionManager, _ agent: SessionAgent) -> Converter {
        var settings = Config.default
        settings.provider = .apple
        settings.questionBackend = QuestionBackend(agent)
        let config = settings
        return Converter(loadConfig: { config }, appleModel: StubAppleModel(answer: ["From the provider."]),
                         questionSessions: [agent: session])
    }

    func final(_ stream: AsyncThrowingStream<ConversionUpdate, Error>) async throws -> ConversionUpdate? {
        var last: ConversionUpdate?
        for try await update in stream { last = update }
        return last
    }

    func requests(_ process: FakeClaude.Process, _ method: String) -> [[String: Any]] {
        process.lines.filter { $0["method"] as? String == method }
    }

    func respond(_ process: FakeClaude.Process, _ method: String, result: [String: Any] = [:]) async throws {
        #expect(await Timing.eventually(within: 10) { !requests(process, method).isEmpty }, "\(method)")
        let id = try #require(requests(process, method).last?["id"])
        process.say(["jsonrpc": "2.0", "id": id, "result": result])
    }

    func sent(_ process: FakeClaude.Process, _ agent: SessionAgent) -> [String] {
        let (method, key): (String, String)
        switch agent {
        case .claude: return process.messages
        case .codex: (method, key) = ("turn/start", "input")
        case .kiro, .antigravity: (method, key) = ("session/prompt", "prompt")
        }
        return requests(process, method).compactMap {
            (($0["params"] as? [String: Any])?[key] as? [[String: Any]])?.first?["text"] as? String
        }
    }

    func open(_ process: FakeClaude.Process, _ agent: SessionAgent) async throws {
        switch agent {
        case .claude:
            return
        case .codex:
            try await respond(process, "initialize", result: ["userAgent": "test"])
            try await respond(process, "config/read", result: ["config": [:] as [String: Any]])
            try await respond(process, "thread/start", result: ["thread": ["id": "thread_1", "turns": []]])
        case .kiro:
            try await respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
            try await respond(process, "session/new", result: ["sessionId": "s1",
                                                               "modes": ["currentModeId": "vibe", "availableModes": [["id": ACPBackend.kiroMode]]]])
            try await respond(process, "session/set_mode")
        case .antigravity:
            try await respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
            try await respond(process, "session/new", result: ["sessionId": "s1", "models": ["availableModels": [["modelId": "gemini-4-argon-medium"]]]])
        }
    }

    func answer(_ process: FakeClaude.Process, _ agent: SessionAgent, _ text: String) async throws {
        switch agent {
        case .claude:
            process.started()
            process.messageStarted()
            process.text(text)
            process.done(text)
        case .codex:
            try await respond(process, "turn/start", result: ["turn": ["id": "turn_1", "items": [], "status": "inProgress"]])
            process.say(["method": "item/agentMessage/delta",
                         "params": ["threadId": "thread_1", "turnId": "turn_1", "itemId": "m1", "delta": text]])
            process.say(["method": "turn/completed",
                         "params": ["threadId": "thread_1", "turn": ["id": "turn_1", "items": [], "status": "completed"]]])
        case .kiro, .antigravity:
            process.say(["jsonrpc": "2.0", "method": "session/update", "params": [
                "sessionId": "s1", "update": ["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": text]]]])
            try await respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        }
    }

    func asksWithoutTheRule(_ backend: any SessionBackend) async throws {
        let fake = FakeClaude()
        let session = manager(backend, fake)
        defer { session.stop() }
        let agent = backend.agent
        let converter = converter(session, agent)
        let first = converter.generate(.question, input: Self.question)
        try #require(await Timing.eventually(within: 10) { fake.last != nil })
        let process = try #require(fake.last)
        try await open(process, agent)
        #expect(await Timing.eventually(within: 10) { sent(process, agent).count == 1 })
        #expect(sent(process, agent) == [Self.question])
        try await answer(process, agent, "Done.")
        let text = try await final(first)?.result.versions.first?.text ?? ""
        #expect(text == "Done.")
        let second = converter.generate(.question, input: Self.question, turns: [
            Refinement.Turn(answer: ConversionResult(versions: [CandidateLine(text)]), instruction: Self.followUp)])
        #expect(await Timing.eventually(within: 10) { sent(process, agent).count == 2 })
        #expect(sent(process, agent) == [Self.question, Self.followUp])
        try await answer(process, agent, "Yes.")
        _ = try await final(second)
        #expect(fake.processes.count == 1)
    }

    @Test func claudeIsAskedTheQuestionAlone() async throws {
        try await asksWithoutTheRule(ClaudeCodeBackend())
    }

    @Test func codexIsAskedTheQuestionAlone() async throws {
        try await asksWithoutTheRule(CodexBackend(base: folder))
    }

    @Test func kiroIsAskedTheQuestionAlone() async throws {
        var backend = ACPBackend.kiro
        backend.base = folder
        try await asksWithoutTheRule(backend)
    }

    @Test func antigravityIsAskedTheQuestionAlone() async throws {
        try await asksWithoutTheRule(AntigravityBackend(base: folder, signIn: { _, _ in true }))
    }

    @Test func theSessionMessageIsTheQuestionAndAnyGuideOnly() {
        #expect(ClaudeSession.message("q", guide: nil) == "q")
        #expect(ClaudeSession.message("q", guide: "EXCERPTS") == "q\n\n" + Prompt.userGuide("EXCERPTS"))
    }

    func appendsTheRule(_ arguments: [String], _ label: String) {
        guard let at = arguments.firstIndex(of: Self.flag), at + 1 < arguments.count else {
            Issue.record("no \(Self.flag) in \(label)")
            return
        }
        #expect(arguments[at + 1].contains(Prompt.draftsRule), "\(label)")
        #expect(arguments[at + 1].contains(Self.block), "\(label)")
    }

    @Test func claudeCodeGetsTheRuleAsASystemPromptInEveryWebModeNewAndResumed() {
        let backend = ClaudeCodeBackend()
        for web in Self.webs {
            for resume in [false, true] {
                appendsTheRule(backend.arguments(sessionID: "x", resume: resume, settings: nil, web: web), "\(web) resume \(resume)")
                appendsTheRule(backend.arguments(sessionID: "x", resume: resume, settings: nil, web: web, mcp: Self.mcp, directory: folder),
                               "\(web) resume \(resume) with MCP")
            }
        }
    }

    @Test func theStartedClaudeProcessHasTheRule() throws {
        let fake = FakeClaude()
        let session = manager(ClaudeCodeBackend(), fake)
        defer { session.stop() }
        let stream = session.ask("hi", in: nil)
        appendsTheRule(try #require(fake.last).arguments, "the started process")
        withExtendedLifetime(stream) {}
    }

    func carriesTheLimitedRule(_ instructions: Any?, after folderInstructions: String, _ label: String) {
        let text = instructions as? String ?? ""
        #expect(text.hasPrefix(folderInstructions), "\(label)")
        #expect(text.contains(Prompt.draftsRule), "\(label)")
        #expect(String(text.dropFirst(folderInstructions.count)).contains(Self.block), "\(label)")
    }

    @Test(arguments: [nil, "Answer in French.\n"])
    func codexGetsTheRuleAfterTheFoldersInstructionsOnStartAndResume(_ edited: String?) async throws {
        let backend = CodexBackend(base: folder)
        let store = ClaudeSessionStore(backend)
        try store.prepare()
        if let edited { try Data(edited.utf8).write(to: store.directory.appendingPathComponent("AGENTS.md")) }
        for method in ["thread/start", "thread/resume"] {
            if method == "thread/resume" {
                _ = try store.sessionID()
                store.setAgentSessionID("thread_kept")
            }
            let fake = FakeClaude()
            let session = ClaudeSessionManager(backend: backend, launcher: fake)
            defer { session.stop() }
            let stream = session.ask("hi", in: nil)
            let process = try #require(fake.last)
            try await respond(process, "initialize", result: ["userAgent": "test"])
            try await respond(process, "config/read", result: ["config": [:] as [String: Any]])
            #expect(await Timing.eventually(within: 10) { !requests(process, method).isEmpty })
            let params = requests(process, method).last?["params"] as? [String: Any]
            carriesTheLimitedRule(params?["developerInstructions"], after: edited ?? ClaudeSession.instructions, method)
            withExtendedLifetime(stream) {}
        }
    }

    @Test func everyKiroAgentFileHasTheRuleInItsPrompt() throws {
        let server = try #require(ACPBackend.kiro.mcpFiles(Self.mcp).first).content
        for (label, content) in [("web", ACPBackend.kiroAgent), ("offline", ACPBackend.kiroOfflineAgent), ("MCP", server)] {
            let agent = try #require(try JSONSerialization.jsonObject(with: Data(content.utf8)) as? [String: Any], "\(label)")
            let prompt = agent["prompt"] as? String ?? ""
            #expect(prompt.contains(Prompt.draftsRule), "\(label)")
            #expect(prompt.contains(Self.block), "\(label)")
        }
    }

    @Test func bothAntigravityAgentsHaveTheRule() {
        for (label, agent) in [("web", AntigravityBackend.agent), ("offline", AntigravityBackend.offlineAgent)] {
            #expect(agent.contains(Prompt.draftsRule), "\(label)")
            #expect(agent.replacingOccurrences(of: ClaudeSession.instructions, with: "").contains(Self.block), "\(label)")
        }
    }

    @Test func theFilesTheUserCanEditDoNotHaveTheRule() {
        let backends: [any SessionBackend] = [ClaudeCodeBackend(), CodexBackend(), ACPBackend.kiro, AntigravityBackend()]
        let editable = backends.flatMap { $0.files.filter { !$0.enforced } }
        #expect(Set(editable.map(\.path)) == ["CLAUDE.md", "AGENTS.md", ".kiro/steering/allinoneime.md"])
        for content in editable.map(\.content) + [ClaudeSession.instructions] {
            #expect(!content.contains(Prompt.draftsRule) && !content.contains("drafts"))
        }
    }

    @Test func theTerminalHandOffHasNeitherTheRuleNorTheFlag() {
        let backends: [any SessionBackend] = [ClaudeCodeBackend(), CodexBackend(), ACPBackend.kiro, AntigravityBackend()]
        for backend in backends {
            for (agentSessionID, resume, followUp) in [("a1", true, false), ("a1", true, true), (nil, false, false)] {
                let arguments = backend.terminalArguments(program: "/u/agent", sessionID: "x", agentSessionID: agentSessionID,
                                                          resume: resume, followUp: followUp)
                #expect(!arguments.contains { $0.contains(Prompt.draftsRule) || $0.contains(Self.flag) }, "\(backend.agent)")
            }
        }
    }

    @Test func theProviderRouteKeepsTheRule() {
        let system = Prompt.commandRequest(.question, input: "q", config: .default).system.first?.text ?? ""
        #expect(system.hasSuffix(" " + Prompt.liveDataRule + " " + Prompt.draftsRule) && !system.contains(Self.block))
    }
}
