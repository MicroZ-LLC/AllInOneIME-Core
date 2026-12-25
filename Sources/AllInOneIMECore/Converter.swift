import Foundation

public struct ConversionUpdate: Equatable, Sendable {
    public var result: ConversionResult
    public var rawText: String
    public var isFinal: Bool
    public var elapsed: TimeInterval
    public var firstTokenLatency: TimeInterval?
    public var fromCache: Bool
    public var hidden: Int = 0
    public var shortened = false
    public var note: String?
    public var answeredBy: QuestionBackend?
    public var newConversation = false
    public var tokens: Int?
}

public final class Converter: Sendable {
    public typealias ConfigLoader = @Sendable () throws -> Config
    public typealias CredentialLoader = ChatClient.CredentialLoader
    public typealias JargonLoader = @Sendable (_ config: Config) -> [JargonEntry]
    public typealias UserGuideLoader = @Sendable () -> String?

    let client: ChatClient
    let loadConfig: ConfigLoader
    let loadCredentials: CredentialLoader
    let loadKey: ChatClient.KeyLoader
    let loadJargon: JargonLoader
    private let loadUserGuide: UserGuideLoader
    public let userGuideFile: URL?
    let cache = Locked(initialState: LRUCache(capacity: 64))
    public let questionSessions: [SessionAgent: ClaudeSessionManager]
    public var claudeSession: ClaudeSessionManager? { questionSessions[.claude] }
    let hasAWSProfile: @Sendable (String) -> Bool

    public func questionSession(_ config: Config) -> ClaudeSessionManager? {
        config.questionSessionAgent.flatMap { questionSessions[$0] }
    }

    private let questionChoice = Locked<String?>(initialState: nil)

    private func note(_ config: Config) -> Bool {
        let choice = config.questionSessionAgent?.rawValue ?? "provider"
        return questionChoice.withLock { last -> Bool in
            defer { last = choice }
            return last != nil && last != choice
        }
    }

    public func questionSessionsFollow(_ config: Config) {
        guard note(config) else { return }
        let current = config.questionSessionAgent
        for (agent, session) in questionSessions where agent != current { session.stop() }
    }

    public func stopQuestionSessions(grace: TimeInterval = CommandRunner.stopGrace) {
        ClaudeSessionManager.stop(Array(questionSessions.values), grace: grace)
    }

    public init(
        client: BedrockClient = BedrockClient(),
        loadConfig: @escaping ConfigLoader = { try Config.load() },
        loadCredentials: @escaping CredentialLoader = { try await AWSCredentialResolver.shared.resolve(profile: $0) },
        loadKey: @escaping ChatClient.KeyLoader = { try APIKeys.load($0, for: $1) },
        loadJargon: @escaping JargonLoader = { JargonLibrary.load(from: $0.jargonURL) },
        loadUserGuide: @escaping UserGuideLoader = { nil },
        userGuideFile: URL? = nil,
        appleModel: any AppleModelBackend = AppleModel.system,
        appleClock: any Clock<Duration> = ContinuousClock(),
        claudeSession: ClaudeSessionManager? = nil,
        questionSessions: [SessionAgent: ClaudeSessionManager] = [:],
        hasAWSProfile: @escaping @Sendable (String) -> Bool = { AWSCredentialResolver.shared.canAuthenticate(profile: $0) }
    ) {
        self.client = ChatClient(bedrock: client, apple: appleModel, appleClock: appleClock)
        var sessions = questionSessions
        if let claudeSession { sessions[.claude] = claudeSession }
        self.questionSessions = sessions
        self.loadConfig = loadConfig
        self.loadCredentials = loadCredentials
        self.loadKey = loadKey
        self.loadJargon = loadJargon
        self.loadUserGuide = loadUserGuide
        self.userGuideFile = userGuideFile
        self.hasAWSProfile = hasAWSProfile
    }

    public func convert(_ input: String, mode: WritingMode = .both, app: String? = nil, turns: [Refinement.Turn] = [],
                        conversation: QuestionConversation? = nil) -> AsyncThrowingStream<ConversionUpdate, Error> {
        generate(mode == .translate ? .translate : .improve, input: input, app: app, turns: turns, conversation: conversation, mode: mode)
    }

    public func generate(_ command: Command, input: String, app: String? = nil, fresh: Bool = false,
                         turns: [Refinement.Turn] = [], conversation: QuestionConversation? = nil,
                         mode: WritingMode? = nil, escapedLayers: [NSRange] = [],
                         plugins: [String] = [], yourName: String = "") -> AsyncThrowingStream<ConversionUpdate, Error> {
        guard command != .reply else {
            return taskStream { continuation in
                try await self.runReply(input: input, escapedLayers: escapedLayers, app: app, fresh: fresh, turns: turns,
                                        continuation: continuation)
            }
        }
        return AnswerTags.askingAgainOnce(request: AnswerTags.request(command, input: input, turns: turns)) { again in
            self.attempt(command, input: input, app: app, fresh: fresh, again: again, turns: turns, conversation: conversation,
                         mode: mode, escapedLayers: escapedLayers, plugins: plugins, yourName: yourName)
        }
    }

    private func attempt(_ command: Command, input: String, app: String?, fresh: Bool, again: Bool, turns: [Refinement.Turn],
                         conversation: QuestionConversation?, mode: WritingMode?, escapedLayers: [NSRange],
                         plugins: [String], yourName: String) -> AsyncThrowingStream<ConversionUpdate, Error> {
        taskStream { continuation in
            let prepared = Self.withScreenshotsAndLayers(turns, conversation)
            try await self.runCommand(command, input: input, app: app, fresh: fresh || again, turns: prepared.turns,
                                      again: again,
                                      conversation: conversation, mode: mode, escapedLayers: escapedLayers,
                                      turnEscapedLayers: prepared.escapedLayers, plugins: plugins, yourName: yourName,
                                      continuation: continuation)
        }
    }

    private func runCommand(_ command: Command, input: String, app: String?, fresh: Bool = false, turns: [Refinement.Turn],
                            again: Bool = false,
                            conversation: QuestionConversation?, mode: WritingMode? = nil, escapedLayers: [NSRange] = [],
                            turnEscapedLayers: [[NSRange]] = [], plugins: [String] = [], yourName: String = "",
                            continuation: AsyncThrowingStream<ConversionUpdate, Error>.Continuation) async throws {
        let started = ContinuousClock.now
        func elapsed() -> TimeInterval { Self.seconds(since: started) }
        let route = try fastSettings(app: app)
        let config = route.config
        let (aiMode, rawInput) = (aiText(command, input, mode: mode, config: config, plugins: plugins), input)
        let (parsedMode, input) = aiMode
        let inputLayers = input == rawInput ? escapedLayers : []
        let ai = command.isAICommand, chat = (command == .question || ai) && !turns.isEmpty
        let session = command == .question || chat ? followedQuestionSession(config) : nil
        try Task.checkCancellation()
        let sessionRequest = session?.request(conversation)
        let earlier = Array(QuestionChat.rounds(first: input, turns: turns, latest: nil).dropLast())
        let missing = sessionRequest.flatMap { session?.missing(earlier, for: $0) } ?? []
        func hide(_ redaction: inout Redaction?) -> (sent: String, last: String, missing: [QuestionChat.Round]) {
            Self.hideCommandInputs(input, inputLayers: inputLayers, ownPrompts: Self.ownPrompts(command, mode: parsedMode, config: config) + [Prompt.yourName(yourName)].compactMap { $0 },
                                   turns: turns, turnEscapedLayers: turnEscapedLayers, missing: missing, chat: chat, redaction: &redaction)
        }
        var redaction: Redaction?
        let texts: (sent: String, last: String, missing: [QuestionChat.Round])
        if let session, let sessionRequest {
            (redaction, texts) = session.redacting(config.redaction, for: sessionRequest, hide)
        } else {
            (redaction, texts) = redacting(route, hide)
        }
        let (sent, lastMessage) = (texts.sent, texts.last)
        let (hidden, images) = Self.hiddenAndImages(redaction, command == .question || ai ? conversation : nil)
        let spec = ai ? aiSpec(command, input, mode: parsedMode, config: config, redaction: redaction, plugins: plugins) : nil
        let key = "@\(command.name)|\(spec?.key ?? command.custom?.prompt ?? "")|\(route.model)|\(Prompt.commandVersion).\(AICommand.version)|\(input)"
            + Self.turnsKey(turns, chat: chat) + Self.imagesKey(images) + Self.layersKey([inputLayers] + turnEscapedLayers) + (Prompt.yourName(yourName) ?? "")
        let questions = chat ? QuestionChat.rounds(first: input, turns: turns, latest: nil).map(\.question) : [input]
        let guide = command == .question ? guideExcerpts(questions) : nil
        var note: String?
        if let session, let sessionRequest {
            let typed = turns.last.map { redaction == nil ? $0.instruction : lastMessage } ?? sent
            let told = QuestionChat.fitting(texts.missing, question: typed, contextSize: QuestionChat.contextSize(session.backend.agent))
            let question = ClaudeSession.message(typed, after: told.rounds)
            let noted = hidden > 0 ? question + "\n\n(" + Redaction.note + ")" : question
            let message = AnswerTags.noted(Self.sessionMessage(spec, question: noted, redaction: redaction) ?? ClaudeSession.message(noted, guide: guide), again: again)
            do {
                try await runInSession(session, sessionRequest, message: message, images: images[turns.count].map { [$0] } ?? [],
                                       redaction: redaction, hidden: hidden, shortened: told.shortened, started: started, ai: ai,
                                       told: missing, question: turns.last?.instruction ?? input, tagsRequest: AnswerTags.request(command, input: rawInput, turns: turns), continuation: continuation)
                return
            } catch let error as ClaudeSessionError {
                note = try route.fallbackNote(after: error, agent: session.backend.agent)
            }
        }
        let request = Self.told(yourName, Self.commandRequest(command, spec: spec, input: input, turns: turns, chat: chat, guide: guide, config: config))
        var protected = Self.attaching(images, to: redaction?.protect(request, sent: lastMessage) ?? request, config: config)
        var shortened = false
        if chat { (protected, shortened) = fitted(protected, config) }
        let answeredBy: QuestionBackend? = command == .question ? .provider : nil
        if !fresh, let hit = cache.withLock({ $0.get(key) }) {
            continuation.yield(ConversionUpdate(
                result: hit, rawText: "", isFinal: true, elapsed: elapsed(), firstTokenLatency: nil, fromCache: true, hidden: hidden,
                shortened: shortened, note: note, answeredBy: answeredBy))
            return
        }
        let drafts = command == .question || ai
        let versions = turns.isEmpty && !again ? spec?.versionsAsked : nil
        let (text, firstToken, stopReason) = try await readVersions(versions, { self.stream(protected, route, drafts: ai) }, since: started) { text, firstToken in
            continuation.yield(ConversionUpdate(
                result: Self.commandResult(text, drafts: drafts, unfenced: ai, complete: false, redaction: redaction), rawText: text,
                isFinal: false, elapsed: elapsed(), firstTokenLatency: firstToken, fromCache: false, hidden: hidden,
                shortened: shortened, note: note, answeredBy: answeredBy))
        }
        try Task.checkCancellation()
        let final = Self.whole(text, ai: ai, stopReason: stopReason)
            .map { Self.commandResult($0, drafts: drafts, unfenced: ai, complete: true, redaction: redaction) } ?? .empty
        if !final.isEmpty, stopReason != "max_tokens", !AICommand.fallsShort(of: versions, in: text), !AnswerTags.isTagsOnly(text, request: AnswerTags.request(command, input: rawInput, turns: turns)) { cache.withLock { $0.set(key, final) } }
        continuation.yield(ConversionUpdate(
            result: final, rawText: text, isFinal: true, elapsed: elapsed(), firstTokenLatency: firstToken, fromCache: false,
            hidden: hidden, shortened: shortened, note: note, answeredBy: answeredBy))
    }

    private func runInSession(_ session: ClaudeSessionManager, _ request: ClaudeSessionManager.Request, message: String,
                              images: [PromptImage], redaction: Redaction?, hidden: Int, shortened: Bool,
                              started: ContinuousClock.Instant, ai: Bool, told: [QuestionChat.Round], question: String,
                              tagsRequest: [String], continuation: AsyncThrowingStream<ConversionUpdate, Error>.Continuation) async throws {
        func elapsed() -> TimeInterval { Self.seconds(since: started) }
        var text = ""
        var firstToken: TimeInterval?
        var latest = SessionReply(text: ""), cut = false
        let answeredBy = QuestionBackend(session.backend.agent)
        try Task.checkCancellation()
        do {
            for try await reply in request.answer(message, images: images) {
                (text, latest) = (reply.text, reply)
                if firstToken == nil, !text.isEmpty { firstToken = elapsed() }
                if text.utf8.count > Self.maxOutputBytes { cut = true; break }
                continuation.yield(ConversionUpdate(
                    result: Self.commandResult(text, drafts: true, unfenced: ai, complete: false, redaction: redaction), rawText: text,
                    isFinal: false, elapsed: elapsed(), firstTokenLatency: firstToken, fromCache: false, hidden: hidden,
                    shortened: shortened, answeredBy: answeredBy,
                    newConversation: reply.newConversation, tokens: reply.tokens))
            }
        } catch let error as ClaudeSessionError where !text.isEmpty {
            throw DescribedError(message: error.description(for: session.backend.agent))
        }
        try Task.checkCancellation()
        let final = Self.whole(text, ai: ai, stopReason: cut ? "max_tokens" : nil)
            .map { Self.commandResult($0, drafts: true, unfenced: ai, complete: true, redaction: redaction) } ?? .empty
        let current = QuestionChat.Round(question: question, answer: final.versions.first?.text ?? "")
        session.remember(rounds: told + (AnswerTags.isTagsOnly(text, request: tagsRequest) ? [] : [current]), for: request)
        continuation.yield(ConversionUpdate(
            result: final, rawText: text, isFinal: true, elapsed: elapsed(), firstTokenLatency: firstToken, fromCache: false,
            hidden: hidden, shortened: shortened, answeredBy: answeredBy, newConversation: latest.newConversation, tokens: latest.tokens))
    }

    private func fitted(_ request: ConverseRequest, _ config: Config) -> (request: ConverseRequest, shortened: Bool) {
        let model = config.settings(for: config.provider)
        return QuestionChat.fit(request, provider: config.provider, model: model.model ?? config.modelId, baseURL: model.baseURL,
                                appleContextSize: client.apple.contextSize, maxTokens: request.inferenceConfig.maxTokens ?? config.maxTokens)
    }

    private func guideExcerpts(_ questions: [String]) -> String? {
        let asked = questions.map(UserGuide.question(in:)).joined(separator: "\n")
        guard UserGuide.isAbout(asked), let text = loadUserGuide() else { return nil }
        return UserGuide(text: text).excerpts(for: asked)
    }

    static func hideTurns(_ turns: [Refinement.Turn], turnEscapedLayers: [[NSRange]] = [], with redaction: inout Redaction?,
                          wrap: (String) -> String = Prompt.refineMessage) -> String? {
        guard !turns.isEmpty, var active = redaction else { return nil }
        let texts: [PromptText] = turns.enumerated().flatMap { index, turn in
            let layers = index < turnEscapedLayers.count ? turnEscapedLayers[index] : []
            return Prompt.answerLines(turn.answer).map { PromptText($0) } + [PromptText(turn.instruction, escapedLayers: layers)]
        }
        let sent = active.hide(texts)
        redaction = active
        return sent.last.map(wrap)
    }

    static func turnsKey(_ turns: [Refinement.Turn], chat: Bool) -> String {
        turns.isEmpty ? "" : "|" + (chat ? QuestionChat.turnsKey(turns) : Prompt.turnsKey(turns))
    }

    static func seconds(since start: ContinuousClock.Instant) -> TimeInterval {
        let d = ContinuousClock.now - start
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    static func readStream(_ stream: AsyncThrowingStream<BedrockStreamEvent, Error>, since started: ContinuousClock.Instant,
                           _ progress: (_ text: String, _ firstToken: TimeInterval?) -> Void = { _, _ in }) async throws
        -> (text: String, firstToken: TimeInterval?, stopReason: String?) {
        var text = ""
        var firstToken: TimeInterval?
        var stopReason: String?
        for try await event in stream {
            if case let .messageStop(reason) = event { stopReason = reason }
            guard event.apply(to: &text) else { continue }
            if firstToken == nil { firstToken = seconds(since: started) }
            if text.utf8.count > maxOutputBytes { stopReason = "max_tokens"; break }
            progress(text, firstToken)
        }
        return (text, firstToken, stopReason)
    }

    static func commandResult(_ text: String, drafts: Bool, unfenced: Bool, complete: Bool, redaction: Redaction?) -> ConversionResult {
        let lines = Self.lines(text, drafts: drafts, unfenced: unfenced, complete: complete)
        return ConversionResult(versions: [CandidateLine(redaction?.restore(lines, complete: complete) ?? lines, isComplete: complete)])
    }

    static func settings(_ config: Config, app: String?) throws -> Config {
        guard config.allowsAI(in: app) else { throw AppProfile.Refusal.noAI }
        return config.applying(app: app)
    }

    static func oneLine(_ text: String) -> String {
        CandidateParser.stripControls(text).split(whereSeparator: { $0 == " " }).joined(separator: " ")
    }
}

func taskStream<Element: Sendable>(
    hiding credentials: CredentialMask? = nil, cappingLater: Bool = false,
    _ produce: @escaping @Sendable (AsyncThrowingStream<Element, Error>.Continuation) async throws -> Void
) -> AsyncThrowingStream<Element, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                try await CredentialMask.$capsLater.withValue(cappingLater) { try await produce(continuation) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: credentials?.hiding(error) ?? error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}
