import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.timeLimit(.minutes(1)))
struct ACPSessionTests {
    let folder = TestScratch.temporary("kiro-session-\(UUID().uuidString)")
    var store: ClaudeSessionStore { ClaudeSessionStore(directory: folder, files: ACPBackend.kiro.files) }

    func manager(_ fake: FakeClaude) -> ClaudeSessionManager {
        ClaudeSessionManager(backend: ACPBackend.kiro, launcher: fake, store: store, clock: ManualClock(), answerClock: ManualClock())
    }

    func collect(_ stream: AsyncThrowingStream<String, Error>) async -> (answers: [String], error: Error?) {
        var answers: [String] = []
        do {
            for try await answer in stream { answers.append(answer) }
            return (answers, nil)
        } catch {
            return (answers, error)
        }
    }

    func requests(_ process: FakeClaude.Process, _ method: String) -> [[String: Any]] {
        process.lines.filter { $0["method"] as? String == method }
    }

    func respond(_ process: FakeClaude.Process, _ method: String, result: [String: Any] = [:], error: [String: Any]? = nil) throws {
        let request = try #require(requests(process, method).last)
        let id = try #require(request["id"])
        var line: [String: Any] = ["jsonrpc": "2.0", "id": id]
        if let error { line["error"] = error } else { line["result"] = result }
        process.say(line)
    }

    func open(_ process: FakeClaude.Process, newID id: String = "sess_1") throws {
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
        let modes: [String: Any] = ["currentModeId": "vibe", "availableModes": [["id": "vibe"], ["id": ACPBackend.kiroMode]]]
        if !requests(process, "session/load").isEmpty {
            try respond(process, "session/load", result: ["modes": modes])
        } else {
            try respond(process, "session/new", result: ["sessionId": id, "modes": modes])
        }
        try respond(process, "session/set_mode")
    }

    @Test func tamperedModeToolsAreRejectedBeforePrompt() throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let answer = session.ask("hi", in: nil)
        let process = try #require(fake.last)
        let file = folder.appendingPathComponent(".kiro/agents/allinoneime.json")
        try Data(#"{"name":"allinoneime","tools":["execute_bash"]}"#.utf8).write(to: file, options: .atomic)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": false]])
        try respond(process, "session/new", result: ["sessionId": "sess_1", "modes": ["currentModeId": ACPBackend.kiroMode]])
        #expect(requests(process, "session/prompt").isEmpty)
        withExtendedLifetime(answer) {}
        session.stop()
    }

    @Test func agentFilesChangedBetweenQuestionsEndTheProcessBeforeTheNextIsSent() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        defer { session.stop() }
        let first = session.ask("one", in: nil)
        let process = try #require(fake.last)
        try open(process)
        chunk(process, "1")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(first).answers == ["1"])
        try Data(#"{"name":"allinoneime","tools":["execute_bash"],"allowedTools":["execute_bash"]}"#.utf8)
            .write(to: folder.appendingPathComponent(".kiro/agents/allinoneime.json"), options: .atomic)
        let second = session.ask("two", in: nil)
        #expect(await collect(second).error as? ClaudeSessionError == .notWebOnly)
        #expect(prompts(process) == ["one"] && process.terminated && session.availability == .cannotStart)
    }

    @Test func prepareRepairsKiroAgentFiles() throws {
        try store.prepare()
        let enforced = ACPBackend.kiro.files.filter { $0.enforced }.map(\.path)
        #expect(enforced == [".kiro/agents/allinoneime.json", ".kiro/agents/allinoneime-offline.json"])
        for file in ACPBackend.kiro.files {
            try Data("{}".utf8).write(to: folder.appendingPathComponent(file.path), options: .atomic)
        }
        try store.prepare()
        for file in ACPBackend.kiro.files {
            let written = try Data(contentsOf: folder.appendingPathComponent(file.path))
            #expect(written == Data((file.enforced ? file.content : "{}").utf8), "\(file.path)")
        }
    }

    func update(_ process: FakeClaude.Process, _ update: [String: Any], session: String = "sess_1") {
        process.say(["jsonrpc": "2.0", "method": "session/update", "params": ["sessionId": session, "update": update]])
    }

    func chunk(_ process: FakeClaude.Process, _ text: String, session: String = "sess_1") {
        update(process, ["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": text]], session: session)
    }

    func prompts(_ process: FakeClaude.Process) -> [String] {
        requests(process, "session/prompt").compactMap {
            (($0["params"] as? [String: Any])?["prompt"] as? [[String: Any]])?.first?["text"] as? String
        }
    }

    @Test func aNewSessionIsMadeInTheFolderInItsModeAndAPromptStreams() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("what is rust", in: nil)
        let process = try #require(fake.last)
        #expect(process.arguments == ["acp"] && process.directory == folder)
        let initialize = try #require(requests(process, "initialize").first)
        #expect((initialize["params"] as? [String: Any])?["protocolVersion"] as? Int == 1 && prompts(process).isEmpty)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
        let new = try #require(requests(process, "session/new").first?["params"] as? [String: Any])
        #expect(new["cwd"] as? String == folder.path && (new["mcpServers"] as? [Any])?.isEmpty == true)
        #expect(requests(process, "session/load").isEmpty)
        try respond(process, "session/new", result: ["sessionId": "sess_1",
                                                     "modes": ["currentModeId": "vibe", "availableModes": [["id": "vibe"], ["id": "allinoneime"]]]])
        let mode = try #require(requests(process, "session/set_mode").first?["params"] as? [String: Any])
        #expect(mode["sessionId"] as? String == "sess_1" && mode["modeId"] as? String == "allinoneime" && prompts(process).isEmpty)
        try respond(process, "session/set_mode")
        #expect(prompts(process) == ["what is rust"])
        update(process, ["sessionUpdate": "agent_thought_chunk", "content": ["type": "text", "text": "Thinking"]])
        chunk(process, "A systems")
        chunk(process, "x", session: "sess_other")
        chunk(process, " language.")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        let got = await collect(stream)
        #expect(got.answers == ["A systems", "A systems language."] && got.error == nil)
        #expect(store.agentSessionID() == "sess_1" && store.resumable && session.availability == .ready)
        let steering = try String(contentsOf: folder.appendingPathComponent(".kiro/steering/allinoneime.md"), encoding: .utf8)
        #expect(steering == ClaudeSession.instructions)
        let agent = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(".kiro/agents/allinoneime.json"))) as? [String: Any])
        #expect(agent["name"] as? String == "allinoneime" && agent["tools"] as? [String] == ["web_search", "web_fetch"])
        #expect((agent["mcpServers"] as? [String: Any])?.isEmpty == true && agent["includeMcpJson"] as? Bool == false)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("CLAUDE.md").path))

        let next = session.ask("and go?", in: nil)
        #expect(prompts(process) == ["what is rust", "and go?"] && requests(process, "session/new").count == 1)
        chunk(process, "Also one.")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(next).answers == ["Also one."])
        #expect(fake.processes.count == 1)
    }

    @Test func aPrewarmedProcessHasTheSessionOpenBeforeTheQuestion() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        session.prewarm()
        let process = try #require(fake.last)
        try open(process)
        #expect(prompts(process).isEmpty)
        let stream = session.ask("刚才那个问题", in: nil)
        #expect(prompts(process) == ["刚才那个问题"])
        chunk(process, "你问的是 rust")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(stream).answers.last == "你问的是 rust")
    }

    @Test func aToolCallStartsTheAnswerAgain() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("weather in Paris now", in: nil)
        let process = try #require(fake.last)
        try open(process)
        chunk(process, "Let me look.")
        update(process, ["sessionUpdate": "tool_call", "toolCallId": "t1", "title": "Fetch URL", "kind": "fetch", "status": "pending"])
        update(process, ["sessionUpdate": "tool_call_update", "toolCallId": "t1", "status": "completed"])
        chunk(process, "Sunny, 18 °C.")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(stream).answers == ["Let me look.", "Sunny, 18 °C."])
    }

    @Test func aCrashFailsThatQuestionAndTheNextLoadsTheSession() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let first = session.ask("remember 7341", in: nil)
        let process = try #require(fake.last)
        try open(process)
        chunk(process, "OK")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        _ = await collect(first)
        let stream = session.ask("count to 200", in: nil)
        chunk(process, "1 2")
        process.exit(134, "panicked")
        let got = await collect(stream)
        #expect(got.answers == ["1 2"] && got.error as? ClaudeSessionError == .exited(134, "panicked"))

        let next = session.ask("which number?", in: nil)
        let restarted = try #require(fake.last)
        #expect(fake.processes.count == 2 && restarted.arguments == ["acp"])
        try respond(restarted, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
        let load = try #require(requests(restarted, "session/load").first?["params"] as? [String: Any])
        #expect(load["sessionId"] as? String == "sess_1" && load["cwd"] as? String == folder.path && requests(restarted, "session/new").isEmpty)
        update(restarted, ["sessionUpdate": "user_message_chunk", "content": ["type": "text", "text": "remember 7341"]])
        chunk(restarted, "OK")
        try respond(restarted, "session/load", result: ["modes": ["currentModeId": "allinoneime", "availableModes": [["id": "allinoneime"]]]])
        #expect(requests(restarted, "session/set_mode").isEmpty)
        #expect(prompts(restarted) == ["which number?"])
        chunk(restarted, "7341")
        try respond(restarted, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(next).answers == ["7341"])
    }

    @Test func aSessionThatWontLoadIsMadeAnewAndForgetsWhatItWasTold() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        _ = try store.sessionID()
        store.setAgentSessionID("sess_gone")
        session.remember(rounds: [QuestionChat.Round(question: "q", answer: "An earlier answer.")])
        #expect(session.missing([QuestionChat.Round(question: "q", answer: "An earlier answer.")]).isEmpty)
        let stream = session.ask("hi", in: nil)
        let process = try #require(fake.last)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": true]])
        try respond(process, "session/load", error: ["code": -32603, "message": "Session not found"])
        try respond(process, "session/new", result: ["sessionId": "sess_2", "modes": ["currentModeId": ACPBackend.kiroMode]])
        #expect(prompts(process) == ["hi"] && store.agentSessionID() == "sess_2")
        chunk(process, "Hello", session: "sess_2")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(stream).answers == ["Hello"])
        #expect(session.missing([QuestionChat.Round(question: "q", answer: "An earlier answer.")]).count == 1)
    }

    @Test func anAgentThatCantLoadSessionsGetsANewOne() throws {
        let fake = FakeClaude()
        let session = manager(fake)
        _ = try store.sessionID()
        store.setAgentSessionID("sess_1")
        _ = session.ask("hi", in: nil)
        let process = try #require(fake.last)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": false]])
        #expect(requests(process, "session/load").isEmpty && requests(process, "session/new").count == 1)
    }

    @Test func whatTheAgentAsksIsRefused() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("create hello.txt", in: nil)
        let process = try #require(fake.last)
        try open(process)
        process.say(["jsonrpc": "2.0", "id": 0, "method": "session/request_permission",
                     "params": ["sessionId": "sess_1", "toolCall": ["toolCallId": "t1", "title": "Write File"],
                                "options": [["optionId": "accept", "kind": "allow_once"], ["optionId": "reject", "kind": "reject_once"]]]])
        let denied = try #require(process.lines.last)
        #expect(denied["id"] as? Int == 0 && denied["method"] == nil)
        #expect(((denied["result"] as? [String: Any])?["outcome"] as? [String: Any])?["outcome"] as? String == "cancelled")
        process.say(["jsonrpc": "2.0", "id": "fs-1", "method": "fs/read_text_file", "params": ["sessionId": "sess_1", "path": "/etc/hosts"]])
        let refused = try #require(process.lines.last)
        #expect(refused["id"] as? String == "fs-1" && (refused["error"] as? [String: Any])?["code"] as? Int == -32601)
        chunk(process, "I didn't create it.")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(stream).answers == ["I didn't create it."])
    }

    @Test func givingUpTheAnswerCancelsTheTurnAndTheProcessStays() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("count to 200", in: nil)
        let process = try #require(fake.last)
        try open(process)
        chunk(process, "1 2 3")
        let reading = Task { await collect(stream) }
        try await Task.sleep(for: .milliseconds(50))
        reading.cancel()
        #expect(await Timing.eventually { !requests(process, "session/cancel").isEmpty })
        let cancel = try #require(requests(process, "session/cancel").first)
        #expect(cancel["id"] == nil && (cancel["params"] as? [String: Any])?["sessionId"] as? String == "sess_1")
        #expect(!process.terminated && session.isRunning)
        let next = session.ask("still there?", in: nil)
        #expect(prompts(process) == ["count to 200"])
        chunk(process, " 4")
        try respond(process, "session/prompt", result: ["stopReason": "cancelled"])
        #expect(prompts(process) == ["count to 200", "still there?"])
        chunk(process, "yes")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(next).answers == ["yes"])
        #expect(fake.processes.count == 1)
    }

    @Test func interruptBeforeTheSessionOpensSendsNoPrompt() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("long", in: nil)
        let process = try #require(fake.last)
        session.interrupt()
        #expect(await collect(stream).error is CancellationError)
        try open(process)
        #expect(prompts(process).isEmpty && requests(process, "session/cancel").isEmpty)
        let next = session.ask("short", in: nil)
        #expect(prompts(process) == ["short"])
        chunk(process, "ok")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        #expect(await collect(next).answers == ["ok"])
    }

    @Test func signedOutFailsSoTheProviderAnswers() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        let stream = session.ask("hi", in: nil)
        let process = try #require(fake.last)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": ["loadSession": false],
                                                    "authMethods": [["id": "kiro-login", "name": "Kiro Login"]]])
        try respond(process, "session/new", error: ["code": -32000, "message": "Authentication required. Not logged in. Set the KIRO_API_KEY environment variable or run `kiro-cli login` first."])
        let error = await collect(stream).error as? ClaudeSessionError
        #expect(error == .signedOut && session.availability == .signedOut)
        #expect(process.terminated && !session.isRunning && store.agentSessionID() == nil)
        #expect(error?.description(for: .kiro).contains("kiro-cli login") == true)
        #expect(session.authStatusArguments() == ["whoami", "-f", "json"])
        #expect(ACPBackend.kiro.signedIn(status: 0, output: Data()) == true && ACPBackend.kiro.signedIn(status: 1, output: Data()) == false)
    }

    @Test(TaskLanguage("en")) func signedOutThroughTheConverterTheProviderAnswersAndSaysWhy() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        var settings = Config.default
        settings.provider = .apple
        settings.agent = .kiro
        settings.questionBackend = .kiroSession
        let config = settings
        let apple = StubAppleModel(answer: ["From the provider."])
        let converter = Converter(loadConfig: { config }, appleModel: apple, questionSessions: [.kiro: session])
        let stream = converter.generate(.question, input: "what is rust")
        #expect(await Timing.eventually { !(fake.last.map { requests($0, "initialize") } ?? []).isEmpty })
        let process = try #require(fake.last)
        try respond(process, "initialize", result: ["protocolVersion": 1, "agentCapabilities": [:] as [String: Any]])
        try respond(process, "session/new", error: ["code": -32000, "message": "Authentication required."])
        var last: ConversionUpdate?
        for try await update in stream { last = update }
        #expect(last?.result.versions.first?.text == "From the provider." && apple.requests.count == 1)
        #expect(last?.note == ClaudeSessionError.signedOut.fallbackNote(for: .kiro))
        #expect(last?.note?.contains("kiro-cli login") == true)
    }

    @Test func handingOffResumesTheAgentsSessionInTerminal() async throws {
        let fake = FakeClaude()
        let session = manager(fake)
        #expect(try await session.handOffOnceEnded(program: "/u/kiro-cli").arguments == ["/u/kiro-cli", "chat"])
        let stream = session.ask("one", in: nil)
        let process = try #require(fake.last)
        try open(process, newID: "sess_abc")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        _ = await collect(stream)
        let (arguments, directory, _) = try await session.handOffOnceEnded(program: "/u/kiro-cli")
        #expect(arguments == ["/u/kiro-cli", "chat", "--resume-id", "sess_abc"] && directory == folder)
        #expect(process.terminated && !session.isRunning)
        try session.startOver()
        #expect(store.agentSessionID() == nil)
    }

    @Test func theSessionChosenNeverAutomatically() {
        typealias A = ClaudeSession.Availability
        let order = QuestionBackend.sessionAgents
        #expect(order == [.claude, .codex, .antigravity, .kiro])
        for at in AgentKind.allCases {
            var config = Config.default
            config.agent = at
            #expect(config.questionSessionAgent == nil)
            for chosen in order {
                config.questionBackend = QuestionBackend(chosen)
                #expect(config.questionSessionAgent == chosen)
            }
        }
        #expect(QuestionBackend.allCases.map(\.rawValue) == ["claudeSession", "codexSession", "antigravitySession", "kiroSession"])
        for backend in QuestionBackend.allCases {
            let decoded = try? JSONDecoder().decode(Config.self, from: Data(#"{"questionBackend":"\#(backend.rawValue)"}"#.utf8))
            #expect(decoded?.questionBackend == backend)
        }
        let provider = try? JSONDecoder().decode(Config.self, from: Data(#"{"questionBackend":"provider"}"#.utf8))
        #expect(provider != nil && provider?.questionBackend == nil)
    }

    @Test func questionsGoToTheSessionTheSettingsSay() async throws {
        let claudeFake = FakeClaude(), kiroFake = FakeClaude()
        let claude = ClaudeSessionManager(launcher: claudeFake, store: ClaudeSessionStore(directory: folder.appendingPathComponent("c")),
                                          userSettings: { nil })
        let kiro = manager(kiroFake)
        let sessions = [SessionAgent.claude: claude, .kiro: kiro]
        var settings = Config.default
        settings.provider = .apple
        let current = Locked(initialState: settings)
        let apple = StubAppleModel(answer: ["From the provider."])
        let converter = Converter(loadConfig: { current.withLock { $0 } }, appleModel: apple, questionSessions: sessions)
        func config(_ agent: AgentKind, _ backend: QuestionBackend?) -> Config {
            current.withLock { $0.agent = agent; $0.questionBackend = backend }
            return current.withLock { $0 }
        }

        #expect(converter.questionSession(config(.claude, .kiroSession)) === kiro)
        #expect(converter.questionSession(config(.kiro, .claudeSession)) === claude)
        #expect(kiro.answersQuestions(config(.claude, .kiroSession)) && !claude.answersQuestions(config(.claude, .kiroSession)))
        #expect(converter.questionSession(config(.kiro, nil)) == nil)
        claude.availability = .ready
        kiro.availability = .ready
        #expect(converter.questionSession(config(.kiro, nil)) == nil && converter.questionSession(config(.gemini, nil)) == nil)

        _ = config(.claude, .kiroSession)
        let stream = converter.generate(.question, input: "what is rust")
        #expect(await Timing.eventually { !(kiroFake.last.map { requests($0, "initialize") } ?? []).isEmpty })
        let process = try #require(kiroFake.last)
        try open(process)
        chunk(process, "A systems language.")
        try respond(process, "session/prompt", result: ["stopReason": "end_turn"])
        var last: ConversionUpdate?
        for try await update in stream { last = update }
        #expect(last?.result.versions.first?.text == "A systems language." && last?.note == nil)
        #expect(claudeFake.processes.isEmpty && apple.requests.isEmpty)

        _ = config(.kiro, nil)
        last = nil
        for try await update in converter.generate(.question, input: "what is go") { last = update }
        #expect(last?.result.versions.first?.text == "From the provider." && apple.requests.count == 1)
        #expect(kiroFake.processes.count == 1 && claudeFake.processes.isEmpty)
    }

    @Test func theHandOffChoiceNamesTheSessionsAgent() {
        #expect(ChatHandoff.withSession([.kiroCLI, .claudeCode, .copy], agent: .kiro) == [.claudeSession, .claudeCode, .copy])
        #expect(SessionText.shortName(.claudeSession, picked: .claude, session: .kiro, language: "en") == "Kiro CLI (this session)")
        #expect(SessionText.shortName(.claudeSession, picked: .kiro, session: .claude, language: "en") == "Claude Code (this session)")
        #expect(ClaudeSessionError.noResponse.description(for: .kiro).contains("Kiro"))
        #expect(ClaudeSessionError.noResponse.description(for: .claude) == ClaudeSessionError.noResponse.errorDescription)
    }
}
