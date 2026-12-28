import Foundation
import os
import Testing
@testable import AllInOneIMECore

final class QCStubProtocol: URLProtocol, @unchecked Sendable {
    enum Reply: Sendable {
        case answer(String)
        case status(Int)
    }

    private struct State {
        var replies: [String: [Reply]] = [:]
        var bodies: [String: [Data]] = [:]
    }

    private static let state = OSAllocatedUnfairLock(initialState: State())

    static func enqueue(_ host: String, _ replies: Reply...) {
        state.withLock { $0.replies[host, default: []] += replies }
    }

    static func bodies(_ host: String) -> [Data] { state.withLock { $0.bodies[host] ?? [] } }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [QCStubProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }

    static func sse(_ text: String) -> Data {
        let delta = try! JSONSerialization.data(withJSONObject: [
            "type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": text],
        ] as [String: Any])
        return Data([
            "event: message_start", #"data: {"type":"message_start","message":{"id":"msg_1"}}"#, "",
            "event: content_block_delta", "data: " + String(decoding: delta, as: UTF8.self), "",
            #"data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#, "",
            #"data: {"type":"message_stop"}"#, "", "",
        ].joined(separator: "\n").utf8)
    }

    override func startLoading() {
        let request = self.request
        let host = request.url?.host ?? ""
        let body = Self.body(of: request)
        let anthropic = request.url?.path.hasSuffix("/v1/messages") == true
        let reply = Self.state.withLock { state -> Reply in
            state.bodies[host, default: []].append(body)
            guard anthropic else { return .status(599) }
            guard var queue = state.replies[host], !queue.isEmpty else {
                return .answer("Answer: " + ((try? QCSent(body))?.lastUser ?? "?"))
            }
            let next = queue.removeFirst()
            state.replies[host] = queue
            return next
        }
        guard let url = request.url else { return }
        switch reply {
        case let .answer(text):
            let http = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "text/event-stream"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Self.sse(text))
        case let .status(code):
            let http = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(#"{"type":"error","error":{"type":"api_error","message":"boom"}}"#.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

struct QCSent {
    var raw: Data
    var system: String
    var messages: [(role: String, text: String)]

    init(_ data: Data) throws {
        raw = data
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["messages"] as? [[String: Any]] else { throw CocoaError(.coderReadCorrupt) }
        system = json["system"] as? String ?? ""
        messages = list.map { message in
            let text: String
            if let s = message["content"] as? String { text = s }
            else if let parts = message["content"] as? [[String: Any]] { text = parts.compactMap { $0["text"] as? String }.joined() }
            else { text = "" }
            return (message["role"] as? String ?? "", text)
        }
    }

    var lastUser: String { messages.last { $0.role == "user" }?.text ?? "" }
    var body: String { String(decoding: raw, as: UTF8.self) }
}

private let qcAt = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
private let qcTab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
private let qcShiftReturn = acceptanceShiftReturn
private let qcCommandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
private let qcCommandC = KeyEvent(keyCode: 0x08, characters: "c", charactersIgnoringModifiers: "c", modifiers: .command)
private let qcOptionSpace = KeyEvent(keyCode: VirtualKey.space, characters: "\u{A0}", charactersIgnoringModifiers: " ", modifiers: .option)
private func qcOptionDigit(_ n: Int) -> KeyEvent {
    let codes: [UInt16] = [0x1D, 0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19]
    let characters = ["º", "¡", "™", "£", "¢", "∞", "§", "¶", "•", "ª"]
    return KeyEvent(keyCode: codes[n], characters: characters[n],
                    charactersIgnoringModifiers: String(n), modifiers: .option)
}

final class QCRig {
    let host: String
    let converter: Converter
    let config: Config
    let directory: URL
    let historyURL: URL
    private(set) var engine = FakeEngine()
    private(set) var composer: Composer
    private let actionKey: ActionKey
    private let commands: [Command]
    private let selection: Composer.Selection?
    private let english: Bool
    let programs: Set<String>

    var secure = false { didSet { let on = secure; composer.secureInputActive = { on } } }
    var noAI: String? { didSet { let refusal = noAI; composer.aiRefusal = { refusal } } }
    var rememberQuestions = true

    private(set) var log: [Composer.Effect] = []
    private(set) var committed: [String] = []
    private(set) var replaced: [String] = []
    private(set) var copied: [String] = []
    private(set) var opened: [URL] = []
    private(set) var launched: [(agent: AgentKind, prompt: String)] = []
    var claudeCode: [String] { launched.filter { $0.agent == .claude }.map(\.prompt) }
    private(set) var notices: [String] = []
    private(set) var updates: [ConversionUpdate] = []

    static let secureMessage = "Secure input is on: nothing was sent"

    init(actionKey: ActionKey = .enter, english: Bool = true, selection: Composer.Selection? = nil,
         commands: [Command] = Command.builtins, programs: Set<String> = ["claude"], history: QuestionHistory? = nil,
         historyJSON: String? = nil, configured: Config? = nil, jargon: [JargonEntry] = [],
         configure: (inout Config) -> Void = { _ in }) {
        host = "qchat-\(UUID().uuidString.lowercased()).test"
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("qchat-acceptance-\(UUID().uuidString)")
        historyURL = directory.appendingPathComponent("recent-questions.json")
        precondition(historyURL.path != QuestionHistory.defaultURL.path)
        var config = configured ?? Config.default
        config.provider = .anthropic
        config.anthropic = ProviderSettings(baseURL: "https://\(host)")
        config.openai = ProviderSettings(model: "test-model", baseURL: "https://\(host)/v1")
        configure(&config)
        self.config = config
        let fixed = config
        converter = Converter(client: BedrockClient(session: QCStubProtocol.session()), loadConfig: { fixed },
                              loadCredentials: { _ in throw CocoaError(.userCancelled) },
                              loadKey: { _, _ in "sk-test" }, loadJargon: { _ in jargon })
        self.actionKey = actionKey
        self.commands = commands
        self.selection = selection
        self.english = english
        self.programs = programs
        composer = Composer(engine: engine, actionKey: actionKey)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let history { try? history.write(to: historyURL) }
        if let historyJSON { try? Data(historyJSON.utf8).write(to: historyURL) }
        setUp()
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func setUp() {
        composer.commands = commands
        if let selection { composer.readSelection = { selection } }
        if english { composer.setInputMode(.english) }
        let config = self.config, programs = self.programs
        composer.handoffChoices = ChatHandoff.choices(config.questionContinueIn, picked: config.agent, installed: {
            ChatHandoff.installed($0, in: config, program: programs.contains)
        })
        composer.chatMessages = .english
        composer.messages.agentNames = AgentKind.custom.program(custom: config.agentCommand) == nil
            ? [:] : [.custom: AgentKind.custom.displayName(custom: config.agentCommand)]
        let on = secure
        composer.secureInputActive = { on }
        let refusal = noAI
        composer.aiRefusal = { refusal }
    }

    func newField() {
        engine = FakeEngine()
        composer = Composer(engine: engine, actionKey: actionKey)
        setUp()
    }

    var c: Composer { composer }

    private func reload() {
        guard !composer.isComposing else { return }
        composer.remembersQuestions = rememberQuestions
        composer.questionHistory = QuestionHistory.load(from: historyURL)
    }

    @discardableResult
    func key(_ event: KeyEvent) async -> [Composer.Effect] {
        reload()
        let out = composer.handleKeyDown(event).effects
        await perform(out)
        return out
    }

    func type(_ text: String) async {
        for ch in text {
            if ch == " " { await key(spaceKey); continue }
            await key(KeyEvent(keyCode: 0, characters: String(ch), modifiers: ch.isUppercase ? .shift : []))
        }
    }

    @discardableResult
    func click(_ index: Int) async -> [Composer.Effect] {
        reload()
        let out = composer.choose(index: index)
        await perform(out)
        return out
    }

    func shiftTap(at t: Double) {
        _ = composer.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: t)
        _ = composer.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: t + 0.1)
    }

    func pick(_ letters: String) async {
        await key(qcAt)
        await type(letters)
        await key(qcTab)
    }

    func ask(_ question: String) async {
        await pick("q")
        #expect(composer.draft == "@question ")
        await type(question)
        await key(enterKey)
    }

    @discardableResult
    func followUp(_ question: String) async -> [Composer.Effect] {
        await type(question)
        return await key(enterKey)
    }

    func converse(_ rounds: Int) async {
        await ask("q1")
        for n in stride(from: 2, through: rounds, by: 1) { await followUp("q\(n)") }
    }

    var requests: [QCSent] { QCStubProtocol.bodies(host).compactMap { try? QCSent($0) } }
    var requestCount: Int { QCStubProtocol.bodies(host).count }
    var rawBodies: [Data] { QCStubProtocol.bodies(host) }
    var saved: QuestionHistory { QuestionHistory.load(from: historyURL) }
    var rows: [String] { composer.choices.filter { $0.kind != .original }.map(\.text) }
    var selected: String? { composer.choices.indices.contains(composer.highlighted) ? composer.choices[composer.highlighted].text : nil }
    var panel: PanelModel { PanelPresenter(config: config, language: "en").model(for: composer) }
    var highlightedAnswer: String? { panel.highlighted == nil ? nil : selected }

    @discardableResult
    func highlight(_ answer: String, with arrow: KeyEvent = upKey, limit: Int = 12) async -> Bool {
        for _ in 0..<limit where highlightedAnswer != answer { await key(arrow) }
        return highlightedAnswer == answer
    }

    func perform(_ effects: [Composer.Effect]) async {
        for effect in effects {
            log.append(effect)
            switch effect {
            case let .startCommand(command, input, id):
                if secure { await perform(composer.fail(Self.secureMessage, id: id)); continue }
                await run(converter.generate(command, input: input), id: id)
            case let .reask(command, input, id):
                if secure { await perform(composer.fail(Self.secureMessage, id: id)); continue }
                await run(converter.generate(command, input: input, fresh: true), id: id)
            case let .startConversion(input, id):
                if secure { await perform(composer.fail(Self.secureMessage, id: id)); continue }
                let command = composer.activeCommand?.kind == .convert ? composer.activeCommand : nil
                let (mode, text) = WritingMode.parse(command, input)
                await run(converter.convert(text, mode: mode), id: id)
            case let .startRefine(refinement, id):
                if secure { await perform(composer.fail(Self.secureMessage, id: id)); continue }
                switch refinement.request {
                case let .writing(command, input):
                    let (mode, text) = WritingMode.parse(command?.kind == .convert ? command : nil, input)
                    await run(converter.convert(text, mode: mode, turns: refinement.turns), id: id)
                case let .command(command, input):
                    await run(converter.generate(command, input: input, fresh: refinement.fresh, turns: refinement.turns), id: id)
                }
            case let .rememberQuestion(entry):
                guard rememberQuestions, !secure else { continue }
                var history = QuestionHistory.load(from: historyURL)
                history.record(entry)
                try? history.write(to: historyURL)
            case let .commit(text): committed.append(text)
            case let .typeOut(text): committed.append(text)
            case let .replaceSelection(text, _): replaced.append(text)
            case let .copy(text): copied.append(text)
            case let .openLink(url): opened.append(url)
            case let .continueInClaudeCode(prompt): launched.append((.claude, prompt))
            case let .continueInAgent(agent, prompt): launched.append((agent, prompt))
            case let .notice(text): notices.append(text)
            default: break
            }
        }
    }

    private func run(_ stream: AsyncThrowingStream<ConversionUpdate, Error>, id: Int) async {
        do {
            for try await update in stream {
                updates.append(update)
                await perform(composer.receive(update.result, isFinal: update.isFinal, id: id))
            }
        } catch {
            await perform(composer.fail("failed: \(error)", id: id))
        }
    }

    static func asks(_ effects: [Composer.Effect]) -> Bool {
        effects.contains {
            switch $0 {
            case .startRefine, .startCommand, .startConversion, .reask: return true
            default: return false
            }
        }
    }
}

func qcLeavesThePanel(_ effects: [Composer.Effect]) -> [Composer.Effect] {
    effects.filter {
        switch $0 {
        case .commit, .replaceSelection, .typeOut, .copy, .openLink, .cancelConversion: return true
        case .continueInClaudeCode, .continueInAgent, .runInTerminal, .launchInTerminal, .startBackgroundAgent: return true
        default: return false
        }
    }
}

func qcOptionKey(for destination: ChatHandoff.Destination, in rig: QCRig) throws -> KeyEvent {
    let index = try #require(rig.c.handoffChoices.firstIndex(of: destination), "\(destination) not in \(rig.c.handoffChoices)")
    return qcOptionDigit(index + 1)
}

func qcAnswer(_ question: String) -> String { "Answer: " + question }

let qcSystem063 = "The user is typing in a text field on a Mac, and your reply is inserted at their cursor as is. Reply in the "
    + "language of their message unless they ask for another. Write plain text: line breaks only where they help (code, "
    + "steps, a short list), and code as plain lines with its indentation, exactly as it would be pasted into a file. No "
    + "Markdown (no headings, bold, tables or code fences), no preamble such as \"Sure\" or \"Here is\", and no closing "
    + "remarks. Answer the user's question accurately and concisely: two or three sentences, unless the question asks for "
    + "more. If you are not sure, say so briefly."

let qcGolden063Anthropic = #"{"max_tokens":6096,"messages":[{"content":"What is Rust?","role":"user"}],"model":"claude-haiku-5-5","output_config":{"effort":"low"},"stream":true,"system":"The user is typing in a text field on a Mac, and your reply is inserted at their cursor as is. Reply in the language of their message unless they ask for another. Write plain text: line breaks only where they help (code, steps, a short list), and code as plain lines with its indentation, exactly as it would be pasted into a file. No Markdown (no headings, bold, tables or code fences), no preamble such as \"Sure\" or \"Here is\", and no closing remarks. Answer the user's question accurately and concisely: two or three sentences, unless the question asks for more. If you are not sure, say so briefly."}"#
let qcGolden063OpenAI = #"{"max_tokens":2000,"messages":[{"content":"The user is typing in a text field on a Mac, and your reply is inserted at their cursor as is. Reply in the language of their message unless they ask for another. Write plain text: line breaks only where they help (code, steps, a short list), and code as plain lines with its indentation, exactly as it would be pasted into a file. No Markdown (no headings, bold, tables or code fences), no preamble such as \"Sure\" or \"Here is\", and no closing remarks. Answer the user's question accurately and concisely: two or three sentences, unless the question asks for more. If you are not sure, say so briefly.","role":"system"},{"content":"What is Rust?","role":"user"}],"model":"test-model","stream":true}"#

func qcLiveRule(in system: String) -> String? {
    guard system.hasPrefix(qcSystem063 + " "), system.count > qcSystem063.count + 1 else { return nil }
    return String(system.dropFirst(qcSystem063.count + 1))
}

func qcLooksLikeTheLiveRule(_ rule: String) -> Bool {
    let lower = rule.lowercased()
    return ["weather", "news", "price", "score"].allSatisfy(lower.contains) && lower.contains("live information")
}

@Suite("QuestionChatAcceptance")
struct QuestionChatAcceptanceTests {

    @Test func conv_typingAfterAnAnswerIsAFollowUpThatReturnAsksAndTheTranscriptGrows() async throws {
        let rig = QCRig()
        await rig.ask("what is rust")
        #expect(rig.requestCount == 1 && rig.c.isQuestionChat && rig.c.chatRound == 1)
        #expect(rig.c.chatRounds == [QuestionChat.Round(question: "what is rust", answer: qcAnswer("what is rust"))])
        await rig.type("who made it")
        #expect(rig.c.refineLine == "who made it" && rig.requestCount == 1 && rig.c.isLevelTwo)
        let ask = await rig.key(enterKey)
        #expect(QCRig.asks(ask) && rig.requestCount == 2)
        #expect(rig.c.chatRound == 2 && rig.c.chatRounds.map(\.question) == ["what is rust", "who made it"])
        #expect(rig.c.chatRounds.map(\.answer) == [qcAnswer("what is rust"), qcAnswer("who made it")])
        #expect(rig.c.refineLine == nil || rig.c.refineLine == "")
        await rig.followUp("when")
        #expect(rig.requestCount == 3 && rig.c.chatRound == 3)
        #expect(rig.c.chatRounds.map(\.question) == ["what is rust", "who made it", "when"])
        #expect(rig.c.choices.map(\.text) == [qcAnswer("what is rust"), qcAnswer("who made it"), qcAnswer("when")])
        #expect(rig.c.choices.map(\.label) == ["1", "2", "3"])
        #expect(rig.selected == qcAnswer("when"))
        #expect(rig.committed.isEmpty)
    }

    @Test func conv_aFollowUpCanBeTypedInPinyin() async throws {
        let rig = QCRig()
        await rig.ask("greet me")
        rig.shiftTap(at: 10)
        await rig.type("nihao")
        await rig.key(spaceKey)
        #expect(rig.requestCount == 1)
        await rig.key(enterKey)
        #expect(rig.requestCount == 2)
        #expect(rig.requests.last?.lastUser == "你好", "sent \(rig.requests.last?.lastUser.debugDescription ?? "nil")")
        #expect(rig.c.chatRounds.last?.question == "你好")
    }

    @Test func keys_spaceIsASpaceWhileTypingAndDoesNothingWithNothingTyped() async throws {
        let rig = QCRig()
        await rig.ask("what is rust")
        await rig.type("who made")
        await rig.key(spaceKey)
        await rig.type("it")
        #expect(rig.c.refineLine == "who made it" && rig.committed.isEmpty)
        for _ in "who made it" { await rig.key(backspaceKey) }
        #expect(rig.c.isLevelTwo && rig.c.refineText.isEmpty && rig.c.chatRound == 1 && rig.committed.isEmpty)
        let space = await rig.key(spaceKey)
        #expect(!QCRig.asks(space) && qcLeavesThePanel(space).isEmpty, "Space with nothing typed did: \(space)")
        #expect(rig.committed.isEmpty && rig.requestCount == 1)
        #expect(rig.c.isQuestionChat && rig.c.isLevelTwo && rig.c.chatRound == 1 && rig.c.refineText.isEmpty)
        await rig.key(qcShiftReturn)
        #expect(rig.committed == [qcAnswer("what is rust")] && !rig.c.isComposing)
    }

    @Test func keys_shiftReturnInsertsTheSelectedAnswerAndDropsAHalfTypedFollowUp() async throws {
        let rig = QCRig()
        await rig.converse(2)
        await rig.type("and th")
        let insert = await rig.key(qcShiftReturn)
        #expect(!QCRig.asks(insert) && rig.requestCount == 2)
        #expect(rig.committed == [qcAnswer("q2")], "inserted \(rig.committed)")
        #expect(!rig.committed.joined().contains("and th") && !rig.c.isComposing)
    }

    @Test func keys_aDigitInsertsThatRoundsAnswer() async throws {
        for n in 1...3 {
            let rig = QCRig()
            await rig.converse(3)
            let pick = await rig.key(k(String(n)))
            #expect(!QCRig.asks(pick) && rig.committed == [qcAnswer("q\(n)")], "digit \(n): \(rig.committed)")
            #expect(!rig.c.isComposing)
        }
    }

    @Test func keys_upAndDownMoveBetweenAnswersAndShiftReturnInsertsIt() async throws {
        let rig = QCRig()
        await rig.converse(3)
        #expect(rig.highlightedAnswer == nil && rig.panel.highlighted == nil)
        await rig.key(upKey)
        let answers = ["q1", "q2", "q3"].map(qcAnswer)
        let entered = try #require(rig.highlightedAnswer.flatMap(answers.firstIndex(of:)), "↑ highlighted no answer")
        let (there, back) = entered > 0 ? (upKey, downKey) : (downKey, upKey)
        let other = entered > 0 ? entered - 1 : entered + 1
        await rig.key(there)
        #expect(rig.highlightedAnswer == answers[other])
        await rig.key(back)
        #expect(rig.highlightedAnswer == answers[entered])
        #expect(await rig.highlight(answers[0]) && rig.highlightedAnswer == qcAnswer("q1"))
        await rig.key(downKey)
        #expect(rig.highlightedAnswer == qcAnswer("q2"))
        await rig.key(qcShiftReturn)
        #expect(rig.committed == [qcAnswer("q2")] && rig.requestCount == 3)
    }

    @Test func keys_clickingAnAnswerInsertsIt() async throws {
        let rig = QCRig()
        await rig.converse(3)
        await rig.click(0)
        #expect(rig.committed == [qcAnswer("q1")])
        let other = QCRig()
        await other.converse(3)
        await other.click(1)
        #expect(other.committed == [qcAnswer("q2")])
    }

    @Test func keys_commandCCopiesTheSelectedAnswer() async throws {
        let rig = QCRig()
        await rig.converse(2)
        #expect(rig.highlightedAnswer == nil)
        await rig.key(qcCommandC)
        #expect(rig.copied == [qcAnswer("q2")] && rig.c.isQuestionChat && rig.committed.isEmpty)
        #expect(await rig.highlight(qcAnswer("q1")))
        await rig.key(qcCommandC)
        #expect(rig.copied == [qcAnswer("q2"), qcAnswer("q1")])
        #expect(rig.c.chatRound == 2 && rig.committed.isEmpty && rig.c.isQuestionChat)
    }

    @Test func keys_aLongAnswerIsOneItem() async throws {
        let rig = QCRig()
        let long = "Line one of the answer.\nLine two of the answer.\nLine three of the answer."
        QCStubProtocol.enqueue(rig.host, .answer(long))
        await rig.ask("explain")
        #expect(rig.c.choices.count == 1)
        await rig.key(qcShiftReturn)
        #expect(rig.committed.count == 1)
        #expect(rig.committed.first?.contains("Line one") == true && rig.committed.first?.contains("Line three") == true)
    }

    @Test func keys_returnWithNothingTypedKeepsTheConversation() async throws {
        let rig = QCRig()
        await rig.ask("what is rust")
        let out = await rig.key(enterKey)
        #expect(!QCRig.asks(out) && rig.requestCount == 1)
        #expect(rig.committed.isEmpty && rig.c.isQuestionChat && rig.c.isComposing)
        let later = QCRig()
        await later.converse(2)
        await later.key(enterKey)
        #expect(later.requestCount == 2 && later.committed.isEmpty && later.c.isQuestionChat)
    }

    @Test func keys_theActionKeySendsATypedFollowUp() async throws {
        let rig = QCRig(actionKey: .optionSpace)
        await rig.pick("q")
        await rig.type("what is rust")
        await rig.key(qcOptionSpace)
        #expect(rig.requestCount == 1 && rig.c.isQuestionChat)
        await rig.type("who made it")
        await rig.key(qcOptionSpace)
        #expect(rig.requestCount == 2 && rig.c.chatRounds.last?.question == "who made it")
        await rig.type("and")
        await rig.key(enterKey)
        #expect(rig.requestCount == 3 && rig.committed.isEmpty && rig.c.chatRounds.last?.question == "and")
    }

    @Test func back_backspaceDeletesTheTextThenHidesTheChoicesThenGoesBackARoundThenLeaves() async throws {
        let rig = QCRig()
        await rig.converse(3)
        await rig.key(qcCommandReturn)
        #expect(rig.c.showsHandoff)
        await rig.type("more")
        #expect(rig.c.refineLine == "more")
        for _ in "more" { await rig.key(backspaceKey) }
        #expect(rig.c.refineText.isEmpty && rig.c.chatRound == 3)
        #expect(rig.c.showsHandoff, "⌫ with text typed only deletes it")
        await rig.key(backspaceKey)
        #expect(!rig.c.showsHandoff && rig.c.chatRound == 3 && rig.c.isQuestionChat)
        await rig.key(backspaceKey)
        #expect(rig.c.chatRound == 2 && rig.c.chatRounds.map(\.question) == ["q1", "q2"])
        #expect(rig.c.choices.map(\.text) == [qcAnswer("q1"), qcAnswer("q2")] && rig.selected == qcAnswer("q2"))
        await rig.key(backspaceKey)
        #expect(rig.c.chatRound == 1 && rig.c.chatRounds.map(\.question) == ["q1"] && rig.c.isLevelTwo)
        await rig.followUp("q2b")
        let last = try #require(rig.requests.last)
        #expect(last.messages.map(\.text) == ["q1", qcAnswer("q1"), "q2b"])
        #expect(rig.saved.entries.map { $0.thread.map(\.question) } == [["q1", "q2b"]])
        await rig.key(backspaceKey)
        await rig.key(backspaceKey)
        #expect(!rig.c.isLevelTwo && rig.c.draft == "@question q1")
        #expect(rig.committed.isEmpty && rig.requestCount == 4)
    }

    @Test(arguments: [1, 3])
    func esc_closesThePanelAtOnceAtAnyRoundLeavingNothing(round: Int) async throws {
        for line in ["", "more"] {
            for handoff in [false, true] {
                let rig = QCRig()
                await rig.converse(round)
                if handoff {
                    await rig.key(qcCommandReturn)
                    #expect(rig.c.showsHandoff)
                }
                await rig.type(line)
                if !line.isEmpty { await rig.key(escKey) }
                let out = await rig.key(escKey)
                let label = "round \(round), line \"\(line)\", choices \(handoff)"
                #expect(!QCRig.asks(out) && rig.requestCount == round, "\(label): asked")
                #expect(!rig.c.isComposing && !rig.c.isQuestionChat && !rig.c.isLevelTwo, "\(label): \(rig.c.phase)")
                #expect(rig.c.draft.isEmpty && rig.c.chatRounds.isEmpty, "\(label): draft \(rig.c.draft)")
                #expect(rig.committed.isEmpty && rig.replaced.isEmpty, "\(label): inserted \(rig.committed)")
                #expect(rig.copied.isEmpty && rig.opened.isEmpty && rig.launched.isEmpty, "\(label): handed over")
                #expect(rig.saved.entries.first?.thread.map(\.question) == (1...round).map { "q\($0)" }, "\(label)")
            }
        }
    }

    @Test func req_followUpsAreMultiTurnWithPlainUserMessages() async throws {
        let rig = QCRig()
        await rig.converse(3)
        let sent = rig.requests
        try #require(sent.count == 3)
        #expect(sent[0].messages.map(\.role) == ["user"] && sent[0].messages.map(\.text) == ["q1"])
        #expect(sent[1].messages.map(\.role) == ["user", "assistant", "user"])
        #expect(sent[1].messages.map(\.text) == ["q1", qcAnswer("q1"), "q2"])
        #expect(sent[2].messages.map(\.role) == ["user", "assistant", "user", "assistant", "user"])
        #expect(sent[2].messages.map(\.text) == ["q1", qcAnswer("q1"), "q2", qcAnswer("q2"), "q3"])
        #expect(sent[1].system == sent[0].system && sent[2].system == sent[0].system)
        for request in sent {
            #expect(!request.body.contains("<refine>") && !request.body.contains("refine"), "\(request.body)")
        }
        func others(_ s: QCSent) throws -> NSDictionary {
            var json = try #require(try JSONSerialization.jsonObject(with: s.raw) as? [String: Any])
            json["messages"] = nil
            return json as NSDictionary
        }
        #expect(try others(sent[2]) == others(sent[0]))
    }

    @Test func req_roundOneIsByteIdenticalTo063ApartFromTheLiveDataAndDraftsRules() async throws {
        let rig = QCRig()
        await rig.ask("What is Rust?")
        let first = try #require(rig.requests.first)
        let rule = try #require(qcLiveRule(in: first.system), "system: \(first.system)")
        #expect(qcLooksLikeTheLiveRule(rule), "rule: \(rule)")
        #expect(" " + rule == AcceptanceLiveRule.added, "added: \(rule)")
        #expect(AcceptanceLiveRule.strip(first.body, question: true) == qcGolden063Anthropic, "sent \(first.body)")

        let openai = QCRig { $0.provider = .openai }
        do { for try await _ in openai.converter.generate(.question, input: "What is Rust?") {} } catch {}
        let body = String(decoding: try #require(openai.rawBodies.first), as: UTF8.self)
        #expect(AcceptanceLiveRule.strip(body, question: true) == qcGolden063OpenAI, "sent \(body)")
    }

    @Test func req_redactionAppliesToEveryRound() async throws {
        let rig = QCRig { $0.redaction = RedactionSettings(enabled: true, customWords: ["Phoenix"]) }
        let phone = "+86 138 0013 8000"
        await rig.ask("is Phoenix on track")
        await rig.followUp("call \(phone) about Phoenix")
        await rig.followUp("and Phoenix again")
        let sent = rig.requests
        try #require(sent.count == 3)
        let secrets = ["Phoenix", "phoenix", "138 0013 8000", "13800138000"]
        for (n, data) in rig.rawBodies.enumerated() {
            let body = String(decoding: data, as: UTF8.self)
            for secret in secrets { #expect(!body.contains(secret), "request \(n + 1) has \(secret): \(body)") }
        }
        for (n, request) in sent.enumerated() {
            for message in request.messages {
                for secret in secrets { #expect(!message.text.contains(secret), "request \(n + 1) \(message.role): \(message.text)") }
            }
        }
        let third = sent[2].messages.map(\.text)
        let placeholder = try #require(third[0].components(separatedBy: " ").first { $0.hasPrefix("[") && $0.contains("_") })
        #expect(third[0] == "is \(placeholder) on track")
        #expect(third[2].hasSuffix("about \(placeholder)") && third[4] == "and \(placeholder) again")
        #expect(third[1].contains(placeholder) && third[3].contains(placeholder))
        #expect(rig.c.chatRounds.map(\.answer) == [qcAnswer("is Phoenix on track"), qcAnswer("call \(phone) about Phoenix"),
                                                   qcAnswer("and Phoenix again")])
    }

    @Test func req_followUpsAreCached() async throws {
        let rig = QCRig()
        await rig.converse(2)
        #expect(rig.requestCount == 2)
        rig.newField()
        await rig.converse(2)
        #expect(rig.requestCount == 2, "the same conversation was sent again")
        #expect(rig.c.chatRounds.map(\.answer) == [qcAnswer("q1"), qcAnswer("q2")])
        await rig.followUp("q3")
        #expect(rig.requestCount == 3)
    }

    func appleModelSize(_ request: AppleModelRequest) -> Int {
        AppleModel.estimatedTokens(request.instructions) + AppleModel.estimatedTokens(request.prompt)
            + request.examples.reduce(0) { $0 + AppleModel.estimatedTokens($1.prompt) + AppleModel.estimatedTokens($1.response) }
    }

    func longConversation() -> (first: String, turns: [Refinement.Turn], questions: [String], answers: [String]) {
        let questions = (1...5).map { "question number \($0)?" }
        let answers = (1...4).map { "Start of answer \($0). " + String(repeating: "Some words of the answer. ", count: 160) + "End of answer \($0)." }
        let turns = (0..<4).map {
            Refinement.Turn(answer: ConversionResult(versions: [CandidateLine(answers[$0])]), instruction: questions[$0 + 1])
        }
        return (questions[0], turns, questions, answers)
    }

    @Test func ctx_theOnDeviceModelGetsAShortenedConversationAndSaysSo() async throws {
        let (first, turns, questions, answers) = longConversation()
        var wholeAnswers: [Int: Int] = [:]
        for contextSize in [4096, 8192] {
            let model = ScriptedAppleModel(.frameworkLike("Fine."), contextSize: contextSize)
            let converter = AppleAcceptance.converter(AppleAcceptance.apple(), model)
            var updates: [ConversionUpdate] = []
            for try await update in converter.generate(.question, input: first, turns: turns) { updates.append(update) }
            let final = try #require(updates.last)
            #expect(final.isFinal && final.result.versions.first?.text == "Fine.", "\(contextSize)")
            let request = try #require(model.log.requests.last)
            let room = min(Config.default.maxTokens, AppleModel.answerRoom, contextSize / 3)
            let wholeSize = AppleModel.estimatedTokens(request.instructions)
                + questions.reduce(0) { $0 + AppleModel.estimatedTokens($1) } + answers.reduce(0) { $0 + AppleModel.estimatedTokens($1) }
            let fitsWhole = wholeSize + room <= contextSize
            #expect(final.shortened == !fitsWhole, "\(contextSize): shortened \(final.shortened), fits whole \(fitsWhole)")
            #expect(contextSize != 4096 || final.shortened, "4K: this conversation can't fit whole")
            #expect(request.prompt == questions[4], "\(contextSize): the last question whole")
            #expect(appleModelSize(request) + room <= contextSize)
            let kept = request.examples
            #expect(!kept.isEmpty && kept.count <= 4)
            let offset = 4 - kept.count
            for (i, example) in kept.enumerated() { #expect(example.prompt == questions[offset + i], "\(contextSize)") }
            let whole = kept.enumerated().map { $0.element.response == answers[offset + $0.offset] }
            if let firstWhole = whole.firstIndex(of: true) { #expect(whole[firstWhole...].allSatisfy { $0 }, "\(contextSize): \(whole)") }
            #expect(whole.last == true, "\(contextSize): the newest answer should be kept whole here")
            for (i, example) in kept.enumerated() where !whole[i] {
                let answer = answers[offset + i]
                #expect(example.response.count < answer.count)
                #expect(example.response.hasPrefix("Start of answer \(offset + i + 1)") || example.response.hasSuffix("End of answer \(offset + i + 1)."))
            }
            if fitsWhole { #expect(kept.count == 4 && whole.allSatisfy { $0 }, "\(contextSize)") }
            wholeAnswers[contextSize] = whole.filter { $0 }.count
        }
        #expect((wholeAnswers[8192] ?? 0) >= (wholeAnswers[4096] ?? 0))
    }

    @Test func ctx_aShortConversationIsSentWholeOnDevice() async throws {
        let model = ScriptedAppleModel(.frameworkLike("Fine."), contextSize: 4096)
        let converter = AppleAcceptance.converter(AppleAcceptance.apple(), model)
        let turns = [Refinement.Turn(answer: ConversionResult(versions: [CandidateLine("A language.")]), instruction: "who made it?")]
        var updates: [ConversionUpdate] = []
        for try await update in converter.generate(.question, input: "what is rust?", turns: turns) { updates.append(update) }
        #expect(!updates.isEmpty && updates.allSatisfy { !$0.shortened })
        let request = try #require(model.log.requests.last)
        #expect(request.examples.map(\.prompt) == ["what is rust?"] && request.examples.map(\.response) == ["A language."])
        #expect(request.prompt == "who made it?")
    }

    @Test func ctx_otherProvidersGetTheWholeConversation() async throws {
        let rig = QCRig()
        let (first, turns, questions, answers) = longConversation()
        var updates: [ConversionUpdate] = []
        for try await update in rig.converter.generate(.question, input: first, turns: turns) { updates.append(update) }
        #expect(!updates.isEmpty && updates.allSatisfy { !$0.shortened })
        let sent = try #require(rig.requests.last)
        var want: [String] = []
        for i in 0..<4 { want += [questions[i], answers[i]] }
        #expect(sent.messages.map(\.text) == want + [questions[4]])
    }

    @Test func ctx_shortenedIsOffByDefault() {
        let update = ConversionUpdate(result: .empty, rawText: "", isFinal: true, elapsed: 0, firstTokenLatency: nil, fromCache: false)
        #expect(!update.shortened)
    }

    @Test func limit_afterTheFifthAnswerNoHandoffRowAndASixthQuestionIsAsked() async throws {
        let rig = QCRig()
        await rig.converse(4)
        #expect(rig.c.chatRound == 4 && !rig.c.showsHandoff)
        await rig.followUp("q5")
        #expect(rig.requestCount == 5 && rig.c.chatRound == 5)
        #expect(!rig.c.showsHandoff && rig.panel.handoff == nil && rig.panel.input != nil)
        await rig.type("tell me more")
        let out = await rig.key(enterKey)
        #expect(rig.requestCount == 6 && QCRig.asks(out) && rig.c.chatRound == 6 && !rig.c.showsHandoff)
        #expect(rig.c.chatRounds.last == QuestionChat.Round(question: "tell me more", answer: qcAnswer("tell me more")))
        #expect(!rig.committed.contains { $0.contains("tell me more") } && rig.launched.isEmpty)
    }

    @Test func limit_typingThenCommandReturnIsTheHandoffsFirstMessage() async throws {
        let rig = QCRig { $0.questionContinueIn = [.claudeCode, .copy] }
        await rig.converse(5)
        await rig.type("tell me more")
        #expect(!rig.c.showsHandoff)
        await rig.key(qcCommandReturn)
        #expect(rig.c.showsHandoff && rig.c.refineText == "tell me more")
        await rig.key(qcOptionDigit(1))
        let prompt = try #require(rig.claudeCode.first)
        #expect(prompt.hasSuffix("tell me more"), "\(prompt)")
        #expect(prompt.contains("q5") && prompt.contains(qcAnswer("q5")))
        #expect(rig.requestCount == 5)
    }

    @Test func limit_returnWithTextWhileTheChoicesAreShownOnlyShowsThem() async throws {
        let rig = QCRig(programs: ["claude", "gemini"])
        await rig.converse(5)
        await rig.key(qcCommandReturn)
        await rig.type("tell me more")
        let out = await rig.key(enterKey)
        #expect(qcLeavesThePanel(out).isEmpty, "⏎ with the choices shown did: \(qcLeavesThePanel(out))")
        #expect(rig.launched.isEmpty && rig.opened.isEmpty && rig.copied.isEmpty, "⏎ with the choices shown launched a hand-off")
        #expect(rig.requestCount == 5 && rig.committed.isEmpty)
        #expect(rig.c.isQuestionChat && rig.c.showsHandoff, "the choices should be shown")
        #expect(rig.c.refineText == "tell me more", "the text typed should stay, for the hand-off")
        await rig.key(qcOptionDigit(1))
        #expect(rig.claudeCode.count == 1 && rig.claudeCode.first?.hasSuffix("tell me more") == true)
    }

    @Test func limit_shiftReturnAndDigitsInsertAnswersAfterManyRounds() async throws {
        let rig = QCRig()
        await rig.converse(12)
        #expect(rig.requestCount == 12 && rig.c.chatRound == 12 && !rig.c.showsHandoff)
        await rig.key(qcShiftReturn)
        #expect(rig.committed == [qcAnswer("q12")])
        let digits = QCRig()
        await digits.converse(5)
        await digits.key(k("2"))
        #expect(digits.committed == [qcAnswer("q2")] && digits.opened.isEmpty && digits.copied.isEmpty)
    }

    @Test func limit_backspaceGoesBackARoundAndEscCloses() async throws {
        let rig = QCRig()
        await rig.converse(5)
        await rig.key(backspaceKey)
        #expect(rig.c.chatRound == 4 && !rig.c.showsHandoff)
        await rig.followUp("q5b")
        #expect(rig.requestCount == 6 && rig.c.chatRound == 5 && !rig.c.showsHandoff)
        #expect(rig.c.chatRounds.map(\.question) == ["q1", "q2", "q3", "q4", "q5b"])
        await rig.key(escKey)
        #expect(!rig.c.isComposing && !rig.c.isQuestionChat && rig.c.draft.isEmpty, "\(rig.c.phase)")
        #expect(rig.committed.isEmpty && rig.requestCount == 6)
        #expect(rig.copied.isEmpty && rig.opened.isEmpty && rig.launched.isEmpty)
    }

    @Test func limit_anOldRoundsSettingLimitsNothing() async throws {
        let old = try JSONDecoder().decode(Config.self, from: Data(#"{"questionRounds": 2, "questionContinueIn": ["chatgpt", "copy"]}"#.utf8))
        let two = QCRig { config in
            var file = old
            (file.provider, file.anthropic, file.openai) = (config.provider, config.anthropic, config.openai)
            config = file
        }
        #expect(two.config.questionContinueIn == [.chatgpt, .copy])
        await two.converse(3)
        #expect(two.c.chatRound == 3 && two.requestCount == 3 && !two.c.showsHandoff)
        let eleven = QCRig()
        await eleven.converse(11)
        #expect(eleven.c.chatRound == 11 && eleven.requestCount == 11 && !eleven.c.showsHandoff)
        await eleven.key(qcCommandReturn)
        #expect(eleven.c.showsHandoff && eleven.requestCount == 11)
    }

    @Test func limit_anOldConfigWithTheRoundsStillLoads() throws {
        func decoded(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }
        for rounds in ["1", "2", "7", "10", "50"] {
            let config = try decoded(#"{"questionRounds": "# + rounds + #", "maxTokens": 1234, "questionContinueIn": ["gemini", "copy"]}"#)
            #expect(config.maxTokens == 1234 && config.questionContinueIn == [.gemini, .copy], "questionRounds \(rounds)")
        }
        var config = Config.default
        config.questionContinueIn = [.gemini, .copy]
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(back.questionContinueIn == [.gemini, .copy])
        let names = try decoded(#"{"questionContinueIn": ["kiroCLI","claudeCode","geminiCLI","customAgent","claudeWeb","chatgpt","gemini","copy"]}"#)
        #expect(names.questionContinueIn == [.kiroCLI, .claudeCode, .geminiCLI, .customAgent, .claudeWeb, .chatgpt, .gemini, .copy])
        #expect(try decoded(#"{"questionContinueIn": ["geminiCLI","someFutureAgent","copy"]}"#).questionContinueIn == [.geminiCLI, .copy])
        config.questionContinueIn = [.customAgent, .kiroCLI, .geminiCLI, .claudeCode]
        let agents = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(agents.questionContinueIn == [.customAgent, .kiroCLI, .geminiCLI, .claudeCode])
        var gemini = try decoded(#"{"agent": "gemini", "questionContinueIn": ["claudeCode"]}"#)
        #expect(gemini.agent == .gemini && gemini.questionContinueIn == [.claudeCode])
        gemini = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(gemini))
        #expect(gemini.agent == .gemini && gemini.questionContinueIn == [.claudeCode])
    }

    @Test func handoff_commandReturnOpensTheChoicesAtAnyRound() async throws {
        let beforeChoices = QCRig()
        await beforeChoices.ask("what is rust")
        #expect(!beforeChoices.c.showsHandoff)
        await beforeChoices.key(qcOptionDigit(1))
        #expect(beforeChoices.copied.isEmpty && beforeChoices.opened.isEmpty && beforeChoices.launched.isEmpty)

        let rig = QCRig()
        await rig.ask("what is rust")
        #expect(!rig.c.showsHandoff)
        await rig.key(qcCommandReturn)
        #expect(rig.c.showsHandoff && rig.requestCount == 1 && rig.committed.isEmpty)
        #expect(rig.c.handoffChoices.contains(.copy))
        let numbers = rig.c.handoffChoices.indices.map { String($0 + 1) }
        var noHints = rig.config
        noHints.keyHints = false
        for (terms, key, chineseKey) in [(PlatformTerms.mac, "⌥+number", "⌥+数字"), (.windows, "Alt+number", "Alt+数字")] {
            let panel = PanelPresenter(config: rig.config, language: "en", terms: terms).model(for: rig.c)
            let shortcuts = try #require(panel.handoff?.choices.map(\.shortcut))
            #expect(shortcuts == numbers)
            #expect(panel.footer.hasPrefix(key + " continue"))
            let chinese = PanelPresenter(config: rig.config, language: "zh-Hans", terms: terms).model(for: rig.c)
            #expect(chinese.handoff?.choices.map(\.shortcut) == numbers)
            #expect(chinese.footer.hasPrefix(chineseKey + " 接着聊"))
            let quiet = PanelPresenter(config: noHints, language: "en", terms: terms).model(for: rig.c)
            #expect(quiet.handoff?.choices.map(\.shortcut) == Array(repeating: "", count: numbers.count))
            #expect(!quiet.footer.contains(key))
        }
        let commandOne = KeyEvent(keyCode: 0x12, characters: "1", modifiers: .command)
        let commandResponse = await rig.key(commandOne)
        #expect(qcLeavesThePanel(commandResponse).isEmpty && rig.c.showsHandoff)
        await rig.key(backspaceKey)
        #expect(!rig.c.showsHandoff && rig.c.isQuestionChat)
        await rig.key(qcCommandReturn)
        await rig.key(try qcOptionKey(for: .copy, in: rig))
        #expect(rig.copied.count == 1 && rig.committed.isEmpty && !rig.c.isComposing)

        let digits = QCRig()
        await digits.converse(2)
        await digits.key(qcCommandReturn)
        await digits.key(k("1"))
        #expect(digits.committed == [qcAnswer("q1")] && digits.copied.isEmpty && digits.opened.isEmpty)

        let esc = QCRig()
        await esc.ask("what is rust")
        await esc.key(qcCommandReturn)
        #expect(esc.c.showsHandoff)
        await esc.key(escKey)
        #expect(!esc.c.isComposing && !esc.c.isQuestionChat && !esc.c.showsHandoff)
        #expect(esc.copied.isEmpty && esc.opened.isEmpty && esc.launched.isEmpty && esc.committed.isEmpty)
        #expect(esc.requestCount == 1)
    }

    @Test func handoff_commandReturnWhileAnswerStreamsIsConsumed() async throws {
        let first = QCRig()
        await first.pick("q")
        await first.type("q1")
        let start = first.c.handleKeyDown(enterKey).effects
        #expect(QCRig.asks(start))
        let during = first.c.handleKeyDown(qcCommandReturn)
        #expect(during.handled, "⌘⏎ during round 1's answer went to the app")
        #expect(qcLeavesThePanel(during.effects).isEmpty, "\(during.effects)")
        if case .translating = first.c.phase {} else { Issue.record("round 1: \(first.c.phase)") }
        _ = first.c.receive(ConversionResult(versions: [CandidateLine("A1", isComplete: true)]), isFinal: true, id: 1)
        #expect(first.c.isQuestionChat && first.c.chatRounds.map(\.answer) == ["A1"])

        let later = QCRig()
        await later.ask("q1")
        await later.type("q2")
        let asked = later.c.handleKeyDown(enterKey).effects
        let id = try #require(asked.lazy.compactMap { if case let .startRefine(_, id) = $0 { return id } else { return nil } }.first)
        let duringFollowUp = later.c.handleKeyDown(qcCommandReturn)
        #expect(duringFollowUp.handled, "⌘⏎ during a follow-up's answer went to the app")
        #expect(qcLeavesThePanel(duringFollowUp.effects).isEmpty, "\(duringFollowUp.effects)")
        #expect(later.c.isQuestionChat)
        _ = later.c.receive(ConversionResult(versions: [CandidateLine("A2", isComplete: true)]), isFinal: true, id: id)
        #expect(later.c.chatRound == 2 && later.c.chatRounds.map(\.answer) == [qcAnswer("q1"), "A2"])
        #expect(later.committed.isEmpty && later.launched.isEmpty && later.opened.isEmpty)
    }

    @Test func handoff_aSelectionIsItsOwnBlockWithoutTags() async throws {
        let selected = "Error 404 at the users page"
        for destination in [ChatHandoff.Destination.copy, .claudeCode, .geminiCLI, .kiroCLI, .customAgent, .claudeWeb] {
            let rig = QCRig(selection: Composer.Selection(text: selected, range: 0..<27),
                            programs: ["claude", "gemini", "kiro-cli", "muse"]) {
                $0.questionContinueIn = [destination]
                $0.agentCommand = ["muse", "--"]
            }
            QCStubProtocol.enqueue(rig.host, .answer("The page wasn't found."))
            await rig.pick("q")
            await rig.type("what does this mean")
            await rig.key(enterKey)
            #expect(rig.c.isQuestionChat, "\(destination)")
            await rig.key(qcCommandReturn)
            await rig.key(qcOptionDigit(1))
            let text: String
            switch destination {
            case .copy: text = try #require(rig.copied.first, "\(destination)")
            case .claudeCode, .geminiCLI, .kiroCLI, .customAgent:
                let launch = try #require(rig.launched.first, "\(destination)")
                #expect(rig.launched.count == 1 && launch.agent == destination.agent, "\(destination): started \(launch.agent)")
                text = launch.prompt
            default:
                let url = try #require(rig.opened.first, "\(destination)")
                text = try #require(url.absoluteString.components(separatedBy: "?q=").last?.removingPercentEncoding)
            }
            #expect(!text.contains("<selected_text>") && !text.contains("</selected_text>"), "\(destination): \(text)")
            let blocks = text.components(separatedBy: "\n\n")
            #expect(blocks.contains("**Q:** what does this mean"), "\(destination): \(text)")
            #expect(blocks.contains("**A:** The page wasn't found."), "\(destination): \(text)")
            let selection = blocks.firstIndex { $0.contains(selected) && !$0.hasPrefix("**Q:**") && !$0.hasPrefix("**A:**") }
            let answer = blocks.firstIndex { $0.hasPrefix("**A:**") }
            #expect(selection != nil, "\(destination): the selection isn't a block of its own: \(text)")
            if let selection, let answer { #expect(selection < answer, "\(destination): \(text)") }
            #expect(text.components(separatedBy: selected).count == 2, "\(destination): the selection once")
            #expect(rig.replaced.isEmpty && rig.committed.isEmpty, "\(destination)")
        }
    }

    @Test func handoff_claudeCodeGetsTheTranscriptAndTheContinuation() async throws {
        let rig = QCRig()
        rig.c.chatMessages = .chinese
        await rig.converse(2)
        await rig.key(qcCommandReturn)
        await rig.type("and in 2020")
        await rig.key(qcOptionDigit(1))
        let prompt = try #require(rig.claudeCode.first)
        #expect(rig.claudeCode.count == 1 && rig.committed.isEmpty && rig.replaced.isEmpty && !rig.c.isComposing)
        let q1 = try #require(prompt.range(of: "q1")), a1 = try #require(prompt.range(of: qcAnswer("q1")))
        let q2 = try #require(prompt.range(of: "q2")), a2 = try #require(prompt.range(of: qcAnswer("q2")))
        let more = try #require(prompt.range(of: "Let's continue this discussion"))
        let typed = try #require(prompt.range(of: "and in 2020"))
        #expect(q1.lowerBound < a1.lowerBound && a1.lowerBound < q2.lowerBound && q2.lowerBound < a2.lowerBound)
        #expect(a2.upperBound <= more.lowerBound && more.upperBound <= typed.lowerBound)
        #expect(rig.requestCount == 2)
    }

    @Test func handoff_copyIsMarkdownWithQAndALines() async throws {
        let rig = QCRig { $0.questionContinueIn = [.copy] }
        await rig.converse(2)
        await rig.key(qcCommandReturn)
        await rig.key(qcOptionDigit(1))
        let text = try #require(rig.copied.first)
        let lines = text.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        #expect(lines == ["**Q:** q1", "**A:** " + qcAnswer("q1"), "**Q:** q2", "**A:** " + qcAnswer("q2")], "\(text)")
        #expect(rig.committed.isEmpty && !rig.c.isComposing)
    }

    @Test func handoff_theWebGetsTheTextInTheAddressWhenItFits() async throws {
        let rig = QCRig { $0.questionContinueIn = [.claudeWeb, .chatgpt] }
        await rig.ask("what is a & b + c # d = e?")
        await rig.key(qcCommandReturn)
        await rig.key(qcOptionDigit(1))
        let url = try #require(rig.opened.first)
        #expect(url.absoluteString.hasPrefix("https://claude.ai/new?q="), "\(url)")
        let q = try #require(url.absoluteString.components(separatedBy: "?q=").last?.removingPercentEncoding)
        #expect(q.contains("what is a & b + c # d = e?") && q.contains("Let's continue this discussion"), "\(q)")
        #expect(rig.copied.isEmpty, "nothing need go on the clipboard")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.count == 1)

        let gpt = QCRig { $0.questionContinueIn = [.claudeWeb, .chatgpt] }
        await gpt.ask("what is rust")
        await gpt.key(qcCommandReturn)
        await gpt.key(qcOptionDigit(2))
        let chat = try #require(gpt.opened.first)
        #expect(chat.host == "chatgpt.com" && chat.absoluteString.contains("?q="), "\(chat)")
        #expect(chat.absoluteString.components(separatedBy: "?q=").last?.removingPercentEncoding?.contains("what is rust") == true)
    }

    @Test func handoff_aLongConversationGoesOnTheClipboard() async throws {
        let rig = QCRig { $0.questionContinueIn = [.claudeWeb, .chatgpt] }
        QCStubProtocol.enqueue(rig.host, .answer(String(repeating: "长回答。", count: 1500)))
        await rig.ask("tell me everything")
        await rig.key(qcCommandReturn)
        await rig.key(qcOptionDigit(1))
        let url = try #require(rig.opened.first)
        #expect(url.absoluteString == "https://claude.ai/new" || url.absoluteString == "https://claude.ai/new/", "\(url)")
        let clip = try #require(rig.copied.first)
        #expect(clip.contains("tell me everything") && clip.contains("长回答。") && clip.contains("Let's continue this discussion"))
        #expect(rig.notices.contains { $0.lowercased().contains("clipboard") && $0.lowercased().contains("paste") }, "\(rig.notices)")
    }

    @Test func handoff_theLengthRule() throws {
        #expect((5000...7000).contains(ChatHandoff.maxURLLength))
        for destination in [ChatHandoff.Destination.claudeWeb, .chatgpt] {
            let short = String(repeating: "a", count: 4000)
            switch ChatHandoff.action(destination, prompt: short, copied: "copied") {
            case let .open(url, clipboard):
                #expect(clipboard == nil && url.absoluteString.contains("?q=") && url.absoluteString.count <= ChatHandoff.maxURLLength)
            default: Issue.record("\(destination): not opened")
            }
            for long in [String(repeating: "a", count: 7000), String(repeating: "中", count: 1000)] {
                switch ChatHandoff.action(destination, prompt: long, copied: "copied") {
                case let .open(url, clipboard):
                    #expect(clipboard == long && !url.absoluteString.contains("?q="), "\(destination)")
                default: Issue.record("\(destination): not opened")
                }
            }
        }
        switch ChatHandoff.action(.gemini, prompt: "hi", copied: "copied") {
        case let .open(url, clipboard): #expect(url.absoluteString == "https://gemini.google.com/app" && clipboard == "hi")
        default: Issue.record("gemini: not opened")
        }
    }

    static let allPrograms: Set<String> = ["claude", "gemini", "kiro-cli", "muse"]
    static let agentNames = ["Claude Code", "Gemini CLI", "Kiro CLI", "muse"]
    static let web: [ChatHandoff.Destination] = [.claudeWeb, .chatgpt, .copy]

    func choices(_ configured: [ChatHandoff.Destination]? = nil, picked: AgentKind, programs: Set<String>,
                 agentCommand: [String] = ["muse", "--"]) -> [ChatHandoff.Destination] {
        var config = Config.default
        config.agent = picked
        config.agentCommand = agentCommand
        let fixed = config
        return ChatHandoff.choices(configured, picked: picked, installed: { ChatHandoff.installed($0, in: fixed, program: programs.contains) })
    }

    @Test func handoff_theDefaultChoicesPickedAgentFirstThenTheOtherInstalledAgentsThenTheWeb() async throws {
        #expect(Config.default.questionContinueIn == nil && Config.default.agent == .claude)
        let all = Self.allPrograms
        #expect(choices(picked: .claude, programs: all) == [.claudeCode, .geminiCLI, .kiroCLI, .customAgent] + Self.web)
        #expect(choices(picked: .gemini, programs: all) == [.geminiCLI, .claudeCode, .kiroCLI, .customAgent] + Self.web)
        #expect(choices(picked: .kiro, programs: all) == [.kiroCLI, .claudeCode, .geminiCLI, .customAgent] + Self.web)
        #expect(choices(picked: .custom, programs: all) == [.customAgent, .claudeCode, .geminiCLI, .kiroCLI] + Self.web)
        #expect(choices(picked: .claude, programs: ["claude"]) == [.claudeCode] + Self.web)
        #expect(choices(picked: .claude, programs: []) == Self.web)
        #expect(!choices(picked: .gemini, programs: all).contains(.gemini), "Gemini on the web is opt-in")
        #expect(ChatHandoff.defaultChoices(picked: .kiro, installed: { $0 == .kiro || $0 == .claude }) == [.kiroCLI, .claudeCode] + Self.web)
        #expect(ChatHandoff.defaultChoices(picked: .claude, installed: { _ in false }) == Self.web)

        let rig = QCRig(programs: ["claude", "gemini"]) { $0.agent = .gemini }
        await rig.ask("what is rust")
        await rig.key(qcCommandReturn)
        #expect(rig.c.handoffChoices == [.geminiCLI, .claudeCode] + Self.web)
        await rig.key(qcOptionDigit(1))
        #expect(rig.launched.map(\.agent) == [.gemini], "⌥1 started \(rig.launched.map(\.agent))")
    }

    @Test func handoff_anotherAgentGetsTheConversationAndTheNoteNamesIt() async throws {
        for (agent, name) in [(AgentKind.gemini, "Gemini CLI"), (.kiro, "Kiro CLI"), (.custom, "muse")] {
            let rig = QCRig(programs: Self.allPrograms) {
                $0.agent = agent
                $0.agentCommand = ["muse", "--"]
            }
            await rig.converse(2)
            await rig.key(qcCommandReturn)
            await rig.type("and then")
            #expect(rig.c.handoffChoices.first == ChatHandoff.Destination(agent: agent))
            await rig.key(qcOptionDigit(1))
            let launch = try #require(rig.launched.first, "\(agent): nothing started")
            #expect(rig.launched.count == 1 && launch.agent == agent, "\(agent): started \(rig.launched.map(\.agent))")
            #expect(rig.claudeCode.isEmpty, "\(agent): Claude Code was started instead")
            let prompt = launch.prompt
            #expect(prompt.contains("**Q:** q1") && prompt.contains("**A:** " + qcAnswer("q2")), "\(agent): \(prompt)")
            #expect(prompt.contains("Let's continue this discussion") && prompt.hasSuffix("and then"), "\(agent): \(prompt)")
            #expect(rig.committed.isEmpty && rig.opened.isEmpty && rig.copied.isEmpty && !rig.c.isComposing)
            let note = try #require(rig.notices.last, "\(agent): no note")
            #expect(note.contains(name), "\(agent): the note is \(note)")
            for other in Self.agentNames where other != name { #expect(!note.contains(other), "\(agent): the note is \(note)") }
        }
    }

    @Test func handoff_claudeCodeMeansClaudeCodeWhileAnotherAgentIsPicked() async throws {
        let rig = QCRig(programs: ["claude", "gemini"]) { $0.agent = .gemini }
        await rig.ask("what is rust")
        await rig.key(qcCommandReturn)
        await rig.key(try qcOptionKey(for: .claudeCode, in: rig))
        #expect(rig.launched.map(\.agent) == [.claude], "started \(rig.launched.map(\.agent))")
        let note = try #require(rig.notices.last)
        #expect(note.contains("Claude Code") && !note.contains("Gemini"), "the note is \(note)")

        let configured = QCRig(programs: ["claude", "kiro-cli"]) {
            $0.agent = .kiro
            $0.questionContinueIn = [.claudeCode, .copy]
        }
        await configured.ask("what is rust")
        await configured.key(qcCommandReturn)
        #expect(configured.c.handoffChoices == [.claudeCode, .copy])
        await configured.key(qcOptionDigit(1))
        #expect(configured.launched.map(\.agent) == [.claude], "started \(configured.launched.map(\.agent))")
    }

    @Test func handoff_aConfiguredListKeepsItsOrder() async throws {
        let all = Self.allPrograms
        #expect(choices([.copy, .chatgpt, .kiroCLI, .claudeCode], picked: .gemini, programs: all) == [.copy, .chatgpt, .kiroCLI, .claudeCode])
        #expect(choices([.customAgent, .gemini, .geminiCLI, .claudeWeb], picked: .claude, programs: all)
                == [.customAgent, .gemini, .geminiCLI, .claudeWeb])
        #expect(choices([.chatgpt, .kiroCLI, .chatgpt, .kiroCLI], picked: .kiro, programs: all) == [.chatgpt, .kiroCLI])

        let rig = QCRig(programs: all) {
            $0.agent = .gemini
            $0.questionContinueIn = [.copy, .chatgpt, .kiroCLI, .claudeCode]
        }
        await rig.ask("what is rust")
        await rig.key(qcCommandReturn)
        #expect(rig.c.handoffChoices == [.copy, .chatgpt, .kiroCLI, .claudeCode])
        await rig.key(qcOptionDigit(3))
        #expect(rig.launched.map(\.agent) == [.kiro], "⌥3 started \(rig.launched.map(\.agent))")
    }

    @Test func handoff_agentsThatArentInstalledStayHidden() async throws {
        #expect(choices([.geminiCLI, .kiroCLI, .customAgent, .claudeCode, .copy], picked: .claude, programs: ["kiro-cli"]) == [.kiroCLI, .copy])
        #expect(choices([.geminiCLI, .copy], picked: .gemini, programs: ["claude"]) == [.copy])
        #expect(choices([.geminiCLI], picked: .gemini, programs: ["claude"]) == [.copy], "never no choice at all")
        #expect(choices(picked: .gemini, programs: ["claude", "kiro-cli"]) == [.claudeCode, .kiroCLI] + Self.web)
        #expect(choices(picked: .gemini, programs: []) == Self.web)
        #expect(choices(picked: .custom, programs: Self.allPrograms, agentCommand: []) == [.claudeCode, .geminiCLI, .kiroCLI] + Self.web)
        #expect(choices([.customAgent, .copy], picked: .claude, programs: Self.allPrograms, agentCommand: []) == [.copy])
        #expect(choices(picked: .custom, programs: ["claude"]) == [.claudeCode] + Self.web)

        let rig = QCRig(programs: ["claude"]) { $0.agent = .gemini }
        await rig.ask("what is rust")
        await rig.key(qcCommandReturn)
        #expect(rig.c.handoffChoices == [.claudeCode] + Self.web)
        for agent in [ChatHandoff.Destination.geminiCLI, .kiroCLI, .customAgent] { #expect(!rig.c.handoffChoices.contains(agent)) }
        await rig.key(qcOptionDigit(1))
        #expect(rig.launched.map(\.agent) == [.claude])
        let none = QCRig(programs: [])
        await none.ask("what is rust")
        await none.key(qcCommandReturn)
        #expect(none.c.handoffChoices == Self.web)
        await none.key(qcOptionDigit(1))
        #expect(none.launched.isEmpty && none.opened.first?.host == "claude.ai")
    }

    @Test func handoff_optionSixToNinePickTheLaterChoices() async throws {
        let eight: [ChatHandoff.Destination] = [.claudeCode, .geminiCLI, .kiroCLI, .customAgent, .claudeWeb, .chatgpt, .gemini, .copy]
        func shown(_ list: [ChatHandoff.Destination]? = nil) async -> QCRig {
            let rig = QCRig(programs: Self.allPrograms) {
                $0.questionContinueIn = list
                $0.agentCommand = ["muse", "--"]
            }
            await rig.ask("what is rust")
            await rig.key(qcCommandReturn)
            return rig
        }
        let six = await shown()
        #expect(six.c.handoffChoices.count == 7)
        await six.key(qcOptionDigit(6))
        #expect(six.opened.first?.host == "chatgpt.com", "⌥6: \(six.opened)")
        let seven = await shown()
        await seven.key(qcOptionDigit(7))
        #expect(seven.copied.count == 1 && seven.opened.isEmpty, "⌥7: \(seven.copied)")
        let gemini = await shown(eight)
        #expect(gemini.c.handoffChoices == eight)
        await gemini.key(qcOptionDigit(7))
        #expect(gemini.opened.first?.absoluteString == "https://gemini.google.com/app", "⌥7: \(gemini.opened)")
        let copy = await shown(eight)
        await copy.key(qcOptionDigit(8))
        #expect(copy.copied.count == 1 && copy.opened.isEmpty && copy.launched.isEmpty, "⌥8")
        let nine = await shown(eight)
        let out = await nine.key(qcOptionDigit(9))
        #expect(qcLeavesThePanel(out).isEmpty && nine.c.isQuestionChat && nine.c.showsHandoff, "⌥9 with 8 choices: \(out)")
    }

    func installed(_ programs: Set<String>, agentCommand: [String] = ["muse", "--"]) -> (AgentKind) -> Bool {
        var config = Config.default
        config.agentCommand = agentCommand
        let fixed = config
        return { ChatHandoff.installed($0, in: fixed, program: programs.contains) }
    }

    func edit(_ list: [ChatHandoff.Destination], picked: AgentKind, programs: Set<String>,
              _ change: ([ChatHandoff.Destination]) -> [ChatHandoff.Destination]) -> [ChatHandoff.Destination] {
        let shown = ChatHandoff.shownIndices(list, picked: picked, installed: installed(programs))
        return ChatHandoff.edited(list, shown: shown, to: change(shown.map { list[$0] }))
    }

    @Test func handoff_aListWithAtAgentFollowsTheAgentPicked() async throws {
        #expect(ChatHandoff.defaultList == [.atAgent, .claudeCode, .geminiCLI, .kiroCLI, .customAgent, .claudeWeb, .chatgpt, .copy])
        let all = Self.allPrograms
        for agent in AgentKind.allCases {
            let own = ChatHandoff.Destination(agent: agent)
            #expect(choices([.copy, .atAgent, .chatgpt], picked: agent, programs: all) == [.copy, own, .chatgpt], "\(agent)")
            #expect(choices(nil, picked: agent, programs: all) == choices(ChatHandoff.defaultList, picked: agent, programs: all))
            #expect(choices(nil, picked: agent, programs: all).first == own, "\(agent): ⌥1")
        }
        #expect(choices([.claudeCode, .geminiCLI, .copy], picked: .gemini, programs: all) == [.claudeCode, .geminiCLI, .copy])
        #expect(choices([.chatgpt, .kiroCLI], picked: .kiro, programs: all) == [.chatgpt, .kiroCLI])
        let decoded = try JSONDecoder().decode(Config.self, from: Data(#"{"questionContinueIn": ["copy", "agent", "chatgpt"]}"#.utf8))
        #expect(decoded.questionContinueIn == [.copy, .atAgent, .chatgpt])
        let written = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        #expect(written.contains(#""questionContinueIn":["copy","agent","chatgpt"]"#), "\(written)")

        for (agent, name) in [(AgentKind.kiro, "Kiro CLI"), (.gemini, "Gemini CLI")] {
            let rig = QCRig(programs: all) {
                $0.agent = agent
                $0.questionContinueIn = [.copy, .atAgent, .chatgpt]
            }
            await rig.ask("what is rust")
            await rig.key(qcCommandReturn)
            #expect(rig.c.handoffChoices == [.copy, ChatHandoff.Destination(agent: agent), .chatgpt], "\(agent)")
            await rig.key(qcOptionDigit(2))
            #expect(rig.launched.map(\.agent) == [agent], "\(agent): started \(rig.launched.map(\.agent))")
            #expect(rig.notices.last?.contains(name) == true, "\(agent): \(rig.notices)")
        }
    }

    @Test func handoff_atAgentNeverMakesDuplicates() {
        #expect(choices([.atAgent, .geminiCLI, .claudeCode, .atAgent], picked: .gemini, programs: Self.allPrograms) == [.geminiCLI, .claudeCode])
        #expect(choices([.geminiCLI, .chatgpt, .atAgent], picked: .gemini, programs: Self.allPrograms) == [.chatgpt, .geminiCLI])
        let lists: [[ChatHandoff.Destination]] = [
            ChatHandoff.defaultList, [.atAgent, .claudeCode, .atAgent, .claudeCode, .copy], [.kiroCLI, .atAgent, .geminiCLI],
            [.customAgent, .claudeWeb, .atAgent, .customAgent, .gemini, .copy], [.copy, .chatgpt],
        ]
        let programs = ["claude", "gemini", "kiro-cli", "muse"]
        for mask in 0..<16 {
            let here = Set(programs.indices.filter { mask & (1 << $0) != 0 }.map { programs[$0] })
            for agent in AgentKind.allCases {
                for list in lists {
                    let offered = choices(list, picked: agent, programs: here)
                    let label = "\(agent), \(here.sorted()), \(list.map(\.rawValue))"
                    #expect(Set(offered).count == offered.count, "duplicates: \(offered) for \(label)")
                    #expect(!offered.contains(.atAgent), "\(label)")
                    #expect(!offered.isEmpty, "\(label)")
                    for destination in offered { if let kind = destination.agent { #expect(installed(here)(kind), "\(destination) for \(label)") } }
                    if list.contains(.atAgent), installed(here)(agent) {
                        #expect(offered.contains(ChatHandoff.Destination(agent: agent)), "the agent picked missing for \(label)")
                    }
                }
            }
        }
    }

    @Test func handoff_atAgentForAMissingAgentIsHidden() async throws {
        #expect(choices([.atAgent, .geminiCLI, .claudeCode, .copy], picked: .gemini, programs: ["claude"]) == [.claudeCode, .copy])
        #expect(choices([.atAgent, .copy], picked: .kiro, programs: ["claude", "gemini"]) == [.copy])
        #expect(choices(nil, picked: .kiro, programs: ["claude"]) == [.claudeCode] + Self.web)
        #expect(choices([.atAgent, .customAgent, .copy], picked: .custom, programs: Self.allPrograms, agentCommand: []) == [.copy])

        let rig = QCRig(programs: ["claude"]) {
            $0.agent = .gemini
            $0.questionContinueIn = [.atAgent, .geminiCLI, .copy]
        }
        await rig.ask("what is rust")
        await rig.key(qcCommandReturn)
        #expect(rig.c.handoffChoices == [.copy])
        await rig.key(qcOptionDigit(1))
        #expect(rig.copied.count == 1 && rig.launched.isEmpty)
    }

    @Test func handoff_editsKeepTheAgentsNotShown() throws {
        let list = ChatHandoff.defaultList
        let shown = ChatHandoff.shownIndices(list, picked: .claude, installed: installed(["claude"]))
        #expect(shown.map { list[$0] } == [.atAgent, .claudeWeb, .chatgpt, .copy])
        #expect(ChatHandoff.edited(list, shown: shown, to: shown.map { list[$0] }) == list)

        let reordered = edit(list, picked: .claude, programs: ["claude"]) { _ in [.copy, .chatgpt, .atAgent, .claudeWeb] }
        #expect(reordered == [.copy, .claudeCode, .geminiCLI, .kiroCLI, .customAgent, .chatgpt, .atAgent, .claudeWeb], "\(reordered)")
        #expect(choices(reordered, picked: .claude, programs: ["claude"]) == [.copy, .chatgpt, .claudeCode, .claudeWeb])
        #expect(choices(reordered, picked: .claude, programs: ["claude", "gemini", "kiro-cli"])
                == [.copy, .geminiCLI, .kiroCLI, .chatgpt, .claudeCode, .claudeWeb])
        #expect(choices(reordered, picked: .gemini, programs: ["claude", "gemini"]) == [.copy, .claudeCode, .chatgpt, .geminiCLI, .claudeWeb])

        let twice: [ChatHandoff.Destination] = [.kiroCLI, .chatgpt, .geminiCLI, .copy, .chatgpt]
        let removed = edit(twice, picked: .claude, programs: []) { $0.filter { $0 != .chatgpt } }
        #expect(removed == [.kiroCLI, .geminiCLI, .copy], "\(removed)")
        let added = edit([.kiroCLI, .copy, .geminiCLI], picked: .claude, programs: []) { $0 + [.gemini] }
        #expect(added == [.kiroCLI, .copy, .geminiCLI, .gemini], "\(added)")
        let swapped = edit([.kiroCLI, .claudeWeb, .geminiCLI, .copy], picked: .claude, programs: []) { _ in [.copy, .claudeWeb] }
        #expect(swapped == [.kiroCLI, .copy, .geminiCLI, .claudeWeb], "\(swapped)")
        #expect(choices(swapped, picked: .claude, programs: ["kiro-cli", "gemini"]) == [.kiroCLI, .copy, .geminiCLI, .claudeWeb])

        var config = Config.default
        config.questionContinueIn = reordered
        let back = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(back.questionContinueIn == reordered)
    }

    @Test func handoff_refusedInSecureInputAndNoAIAppsExceptCopy() async throws {
        for refusal in ["secure", "noAI"] {
            let rig = QCRig(programs: Self.allPrograms) { $0.agentCommand = ["muse", "--"] }
            await rig.converse(2)
            if refusal == "secure" { rig.secure = true } else { rig.noAI = "No AI in this app" }
            await rig.key(qcCommandReturn)
            #expect(rig.c.handoffChoices.count == 7, "\(refusal): \(rig.c.handoffChoices)")
            for destination in rig.c.handoffChoices where destination != .copy {
                await rig.key(try qcOptionKey(for: destination, in: rig))
                #expect(rig.opened.isEmpty && rig.launched.isEmpty && rig.copied.isEmpty, "\(refusal) \(destination)")
                #expect(rig.c.isQuestionChat && rig.committed.isEmpty, "\(refusal) \(destination): the conversation should stay up")
                if !rig.c.showsHandoff { await rig.key(qcCommandReturn) }
            }
            #expect(!rig.notices.isEmpty, "\(refusal): nothing said")
            await rig.key(try qcOptionKey(for: .copy, in: rig))
            #expect(rig.copied.count == 1 && rig.copied.first?.contains(qcAnswer("q2")) == true, "\(refusal): copy")
            #expect(rig.requestCount == 2)
        }
    }

    @Test func handoff_carriesTheRealValuesNotPlaceholders() async throws {
        let rig = QCRig {
            $0.redaction = RedactionSettings(enabled: true, customWords: ["Phoenix"])
            $0.questionContinueIn = [.copy, .claudeCode]
        }
        await rig.ask("is Phoenix on track")
        await rig.followUp("call +86 138 0013 8000 about Phoenix")
        await rig.key(qcCommandReturn)
        await rig.key(qcOptionDigit(1))
        let text = try #require(rig.copied.first)
        #expect(text.contains("is Phoenix on track") && text.contains("+86 138 0013 8000") && text.contains(qcAnswer("is Phoenix on track")))
        #expect(!text.contains("[ITEM_") && !text.contains("[PHONE_") && !text.contains("_1]"), "\(text)")
    }

    @Test func hist_theWholeThreadIsSavedByItsFirstQuestion() async throws {
        let rig = QCRig()
        await rig.ask("what is rust")
        #expect(rig.saved.entries.map(\.question) == ["what is rust"])
        await rig.followUp("who made it")
        await rig.followUp("when")
        let entries = rig.saved.entries
        try #require(entries.count == 1)
        #expect(entries[0].question == "what is rust" && entries[0].answer == qcAnswer("when"))
        #expect(entries[0].thread == [
            QuestionChat.Round(question: "what is rust", answer: qcAnswer("what is rust")),
            QuestionChat.Round(question: "who made it", answer: qcAnswer("who made it")),
            QuestionChat.Round(question: "when", answer: qcAnswer("when")),
        ])
    }

    @Test func hist_oldSingleAnswerFilesLoadAsOneRoundAndCanBeContinued() async throws {
        let json = """
            {
              "entries" : [
                {
                  "answer" : "A systems language.",
                  "date" : "2026-10-10T08:00:00Z",
                  "question" : "what is rust"
                },
                {
                  "answer" : "量子比特。",
                  "date" : "2026-10-09T08:00:00Z",
                  "question" : "量子计算是什么"
                }
              ]
            }
            """
        let rig = QCRig(historyJSON: json)
        let loaded = rig.saved.entries
        try #require(loaded.count == 2)
        #expect(loaded[0].thread == [QuestionChat.Round(question: "what is rust", answer: "A systems language.")])
        #expect(loaded[1].thread == [QuestionChat.Round(question: "量子计算是什么", answer: "量子比特。")])
        #expect(loaded[0].rounds == nil || loaded[0].rounds?.count == 1)
        await rig.pick("q")
        await rig.key(k("1"))
        #expect(rig.c.showsSavedAnswer && rig.c.chatRounds == loaded[0].thread && rig.requestCount == 0)
        await rig.followUp("who made it")
        let sent = try #require(rig.requests.last)
        #expect(sent.messages.map(\.text) == ["what is rust", "A systems language.", "who made it"])
        let entries = rig.saved.entries
        #expect(entries.count == 2 && entries[0].question == "what is rust" && entries[0].thread.count == 2)
    }

    @Test func hist_aSavedThreadShowsItsTranscriptAndGoesOn() async throws {
        let rounds = [QuestionChat.Round(question: "what is rust", answer: "A language."),
                      QuestionChat.Round(question: "who made it", answer: "Graydon Hoare.")]
        let history = QuestionHistory(entries: [QuestionHistory.Entry(rounds: rounds, date: Date(timeIntervalSince1970: 1_790_000_000))])
        let rig = QCRig(history: history)
        await rig.pick("q")
        await rig.key(k("1"))
        #expect(rig.c.showsSavedAnswer && rig.requestCount == 0)
        #expect(rig.c.chatRounds == rounds && rig.c.chatRound == 2 && !rig.c.showsHandoff)
        #expect(rig.c.choices.map(\.text) == ["A language.", "Graydon Hoare."])
        await rig.followUp("when")
        let sent = try #require(rig.requests.last)
        #expect(sent.messages.map(\.text) == ["what is rust", "A language.", "who made it", "Graydon Hoare.", "when"])
        #expect(rig.c.chatRound == 3)
        let entries = rig.saved.entries
        try #require(entries.count == 1)
        #expect(entries[0].thread == rounds + [QuestionChat.Round(question: "when", answer: qcAnswer("when"))])
    }

    @Test func hist_aSavedLongThreadShowsNoHandoffRowAndGoesOn() async throws {
        for count in [5, 12] {
            let rounds = (1...count).map { QuestionChat.Round(question: "q\($0)", answer: "a\($0)") }
            let rig = QCRig(history: QuestionHistory(entries: [QuestionHistory.Entry(rounds: rounds, date: Date(timeIntervalSince1970: 1_790_000_000))]))
            await rig.pick("q")
            await rig.key(k("1"))
            #expect(rig.c.chatRounds == rounds && !rig.c.showsHandoff && rig.panel.handoff == nil, "\(count)")
            await rig.type("more")
            await rig.key(enterKey)
            #expect(rig.requestCount == 1 && rig.c.chatRound == count + 1, "\(count)")
            let sent = try #require(rig.requests.last)
            #expect(sent.messages.map(\.text) == rounds.flatMap { [$0.question, $0.answer] } + ["more"], "\(count)")
        }
    }

    @Test func hist_commandRReasksASavedAnswer() async throws {
        let rig = QCRig()
        await rig.ask("what is rust")
        await rig.key(qcShiftReturn)
        #expect(rig.requestCount == 1)
        for key in [k("r", mods: .command), k("R", mods: [.command, .shift])] {
            rig.newField()
            await rig.pick("q")
            await rig.key(k("1"))
            #expect(rig.c.showsSavedAnswer)
            let before = rig.requestCount
            QCStubProtocol.enqueue(rig.host, .answer("A fresh answer \(before)."))
            await rig.key(key)
            #expect(rig.requestCount == before + 1, "\(key): not asked again past the cache")
            #expect(rig.requests.last?.messages.map(\.text) == ["what is rust"])
            #expect(rig.c.chatRounds.last?.answer == "A fresh answer \(before).")
            #expect(rig.saved.entries.first?.answer == "A fresh answer \(before).")
            await rig.key(escKey)
            await rig.key(escKey)
            await rig.key(escKey)
        }
    }

    @Test func hist_commandRReasksASavedThreadsLatestQuestion() async throws {
        let rounds = [QuestionChat.Round(question: "what is rust", answer: "A language."),
                      QuestionChat.Round(question: "who made it", answer: "Graydon Hoare.")]
        let rig = QCRig(history: QuestionHistory(entries: [QuestionHistory.Entry(rounds: rounds, date: Date(timeIntervalSince1970: 1_790_000_000))]))
        await rig.pick("q")
        await rig.key(k("1"))
        QCStubProtocol.enqueue(rig.host, .answer("Graydon Hoare, at Mozilla."))
        await rig.key(k("r", mods: .command))
        let sent = try #require(rig.requests.last)
        #expect(rig.requestCount == 1)
        #expect(sent.messages.map(\.text) == ["what is rust", "A language.", "who made it"])
        #expect(rig.c.chatRounds.map(\.answer) == ["A language.", "Graydon Hoare, at Mozilla."])
        let entries = rig.saved.entries
        #expect(entries.count == 1 && entries.first?.thread.map(\.answer) == ["A language.", "Graydon Hoare, at Mozilla."])
    }

    @Test func hist_commandRReasksASavedThreadPastTheCache() async throws {
        let rig = QCRig()
        await rig.converse(2)
        await rig.key(qcShiftReturn)
        #expect(rig.requestCount == 2)
        rig.newField()
        await rig.pick("q")
        await rig.key(k("1"))
        #expect(rig.c.showsSavedAnswer && rig.c.chatRound == 2)
        await rig.key(k("r", mods: .command))
        #expect(rig.requestCount == 3, "the cached answer was used")
        #expect(rig.requests.last?.messages.map(\.text) == ["q1", qcAnswer("q1"), "q2"])
    }

    @Test func hist_plainRStartsAFollowUp() async throws {
        let rig = QCRig(history: QuestionHistory(entries: [QuestionHistory.Entry(question: "what is rust", answer: "A language.",
                                                                                  date: Date(timeIntervalSince1970: 1_790_000_000))]))
        await rig.pick("q")
        await rig.key(k("1"))
        await rig.key(k("r"))
        #expect(rig.requestCount == 0 && rig.c.refineLine == "r")
        await rig.type("ust history")
        await rig.key(enterKey)
        #expect(rig.requests.last?.messages.map(\.text) == ["what is rust", "A language.", "rust history"])
    }

    @Test func live_questionStillCarriesItsLiveDataRule() async throws {
        let question = QCRig()
        await question.converse(2)
        let rule = try #require(qcLiveRule(in: question.requests[0].system))
        #expect(qcLooksLikeTheLiveRule(rule))
        #expect(question.requests.allSatisfy { $0.system.contains(rule) })
    }
}
