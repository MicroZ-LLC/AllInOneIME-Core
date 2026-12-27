import Foundation

public final class AIConfigService: Sendable {
    public struct Answer: Equatable, Sendable {
        public var text: String
        public var fromCache: Bool
        public var onDevice: Bool
        public var hidden: Int
        public var instead: Provider? = nil
        public var fromSentence = false
    }

    public struct TooLong: Error, Sendable {
        public var provider: Provider?
        public var providerError: (any Error)?

        public init(provider: Provider? = nil, providerError: (any Error)? = nil) {
            self.provider = provider
            self.providerError = providerError
        }

        public var providerNotSetUp: Bool {
            switch providerError {
            case nil: return true
            case let error as ProviderError:
                switch error {
                case .missingKey, .missingModel, .signedOut, .keyForAnotherHost, .shellKeyForAnotherHost, .invalidBaseURL,
                    .insecureBaseURL:
                    return true
                default: return false
                }
            case is AWSConfigError: return true
            case let error as AWSCredentialError:
                switch error {
                case .profileNotFound, .noCredentials: return true
                default: return false
                }
            default: return false
            }
        }

        public func line(language: String, describe: (any Error) -> String) -> String {
            let text = AIConfig.Text(language: language)
            guard let provider else { return text.tooLongNoProvider }
            guard let providerError, !providerNotSetUp else { return text.tooLong(notSetUp: provider) }
            return text.tooLong(provider: provider, failed: describe(providerError))
        }
    }

    public struct Tools: Sendable {
        public var findApps: @Sendable (String) -> String
        public var awsProfiles: @Sendable () -> String
        public var languagePacks: @Sendable () -> String

        public init(
            findApps: @escaping @Sendable (String) -> String, awsProfiles: @escaping @Sendable () -> String,
            languagePacks: @escaping @Sendable () -> String
        ) {
            self.findApps = findApps
            self.awsProfiles = awsProfiles
            self.languagePacks = languagePacks
        }

        var guided: [GuidedTool] {
            [
                GuidedTool(
                    name: "findApps", description: "Finds installed apps whose name contains the text; returns their names and bundle IDs.",
                    arguments: [("name", "the app's name, as the user wrote it")]
                ) { self.findApps($0["name"] ?? "") },
                GuidedTool(
                    name: "awsProfiles",
                    description: "Lists the AWS profiles on this \(Platform.current.terms.computer) and their regions (names only).",
                    arguments: []
                ) { _ in self.awsProfiles() },
                GuidedTool(
                    name: "languagePacks", description: "Lists the input languages and whether their language pack is installed.",
                    arguments: []
                ) { _ in self.languagePacks() },
            ]
        }
    }

    private let client: ChatClient
    private let loadCredentials: ChatClient.CredentialLoader
    private let loadKey: ChatClient.KeyLoader
    private let cache = Locked(initialState: LRUCache(capacity: 32))

    public init(
        client: ChatClient = ChatClient(),
        loadCredentials: @escaping ChatClient.CredentialLoader = { try await AWSCredentialResolver.shared.resolve(profile: $0) },
        loadKey: @escaping ChatClient.KeyLoader = { try APIKeys.load($0, for: $1) }
    ) {
        self.client = client
        self.loadCredentials = loadCredentials
        self.loadKey = loadKey
    }

    public var onDevice: Bool { client.apple.availability == .available }

    public func prewarm() {
        guard onDevice, let guided = client.apple as? any AppleGuidedBackend else { return }
        guided.prewarm()
    }

    public func ask(
        _ sentence: String, turns: [Refinement.Turn] = [], context: AIConfigPrompt.Context, tools: Tools? = nil,
        sendingInstead: (@Sendable (Provider) async -> Void)? = nil
    ) async throws -> Answer {
        let onDevice = self.onDevice
        let config = context.config
        let sentence = AIConfig.droppingKeys(sentence).text
        if turns.isEmpty, let on = AIConfig.onlyAutocomplete(sentence, context: context) {
            return Answer(text: AIConfig.autocompleteAnswer(on), fromCache: false, onDevice: false, hidden: 0, fromSentence: true)
        }
        if !onDevice, config.provider == .apple { throw AppleModelError.unavailable(client.apple.availability) }
        var turns = turns
        for index in turns.indices { turns[index].instruction = AIConfig.droppingKeys(turns[index].instruction).text }
        var redaction = Redaction(config.redaction)
        let sent = redaction?.hide(sentence) ?? sentence
        let lastMessage = Converter.hideTurns(turns, with: &redaction) ?? sent
        let hiding = Hiding(redaction: redaction, lastMessage: lastMessage)
        guard onDevice else { return try await askProvider(sentence, turns: turns, context: context, hiding: hiding, instead: false) }
        do {
            return try await askOnDevice(sentence, turns: turns, context: context, tools: tools?.guided ?? [], hiding: hiding)
        } catch AppleModelError.contextExceeded {
            guard config.provider != .apple else { throw TooLong() }
            var context = context
            context.showsAWSProfile = AIConfig.mentionsAWS(([sentence] + turns.map(\.instruction)).joined(separator: "\n"))
            if !context.showsAWSProfile { context.awsProfiles = [] }
            await sendingInstead?(config.provider)
            try Task.checkCancellation()
            do {
                return try await askProvider(sentence, turns: turns, context: context, hiding: hiding, instead: true)
            } catch let error where !(error is CancellationError) {
                throw TooLong(provider: config.provider, providerError: error)
            }
        }
    }

    private struct Hiding {
        var redaction: Redaction?
        var lastMessage: String

        var count: Int { redaction?.count ?? 0 }
        func protect(_ request: ConverseRequest) -> ConverseRequest { redaction?.protect(request, sent: lastMessage) ?? request }
        func restore(_ text: String) -> String { redaction?.restore(text) ?? text }
    }

    private func askProvider(
        _ sentence: String, turns: [Refinement.Turn], context: AIConfigPrompt.Context, hiding: Hiding,
        instead: Bool
    ) async throws -> Answer {
        var context = context
        if context.config.provider != .bedrock { context.showsAWSAccount = false }
        let accounts = context.hiddenAWSAccounts
        let config = context.config
        let request = AIConfigPrompt.request(sentence, context: context, turns: turns)
        let key =
            "@config|\(AIConfigPrompt.version)|\(config.activeModel)|\(request.system.map(\.text).joined())|\(sentence)"
            + (turns.isEmpty ? "" : "|" + Prompt.turnsKey(turns))
        let provider = instead ? config.provider : nil
        if let hit = cache.withLock({ $0.get(key) }), let text = hit.versions.first?.text {
            return Answer(text: text, fromCache: true, onDevice: false, hidden: hiding.count, instead: provider)
        }
        try Task.checkCancellation()
        let text = try await collect(
            client.stream(hiding.protect(request), config: config, loadCredentials: loadCredentials, loadKey: loadKey))
        return keep(
            accounts.restoring(hiding.restore(text)), key: key,
            Answer(text: "", fromCache: false, onDevice: false, hidden: hiding.count, instead: provider))
    }

    private func keep(_ text: String, key: String, _ answer: Answer) -> Answer {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            cache.withLock { $0.set(key, ConversionResult(versions: [CandidateLine(text)])) }
        }
        var answer = answer
        answer.text = text
        return answer
    }

    private func askOnDevice(
        _ sentence: String, turns: [Refinement.Turn], context: AIConfigPrompt.Context, tools: [GuidedTool],
        hiding: Hiding
    ) async throws -> Answer {
        var config = context.config
        config.provider = .apple
        let timeout = max(config.timeoutSeconds, 30)
        let answer = Answer(text: "", fromCache: false, onDevice: true, hidden: hiding.count)
        guard let guided = client.apple as? any AppleGuidedBackend else {
            let request = AIConfigPrompt.request(sentence, context: context, turns: turns, compact: true)
            let key = Self.onDeviceKey(request, sentence: sentence, turns: turns)
            if let hit = cache.withLock({ $0.get(key) }), let text = hit.versions.first?.text {
                return Answer(text: text, fromCache: true, onDevice: true, hidden: hiding.count)
            }
            let body = hiding.protect(request)
            let text = try await collect(
                AppleModel.stream(
                    body, backend: client.apple, maxTokens: body.inferenceConfig.maxTokens ?? config.maxTokens,
                    timeout: timeout))
            return keep(hiding.restore(text), key: key, answer)
        }
        var tried: AIConfigFit?
        for scale in [1, AIConfigFit.retryScale] {
            guard
                let fit = await Self.fitted(
                    sentence, turns: turns, context: context, tools: tools, protect: hiding.protect, scale: scale,
                    backend: guided),
                fit.scope != tried?.scope || fit.turns.count != tried?.turns.count
            else { throw AppleModelError.contextExceeded }
            let key = Self.onDeviceKey(
                AIConfigPrompt.request(sentence, context: context, turns: fit.turns, compact: true, scope: fit.scope),
                sentence: sentence, turns: turns)
            if let hit = cache.withLock({ $0.get(key) }), let text = hit.versions.first?.text {
                return Answer(text: text, fromCache: true, onDevice: true, hidden: hiding.count)
            }
            let contextSize = guided.contextSize
            var request = AppleModel.request(
                from: fit.body, maxTokens: fit.body.inferenceConfig.maxTokens ?? config.maxTokens, contextSize: contextSize)
            let left = contextSize - fit.tokens - (fit.tools.isEmpty ? 0 : AIConfigFit.toolRoom)
            request.maximumResponseTokens = min(fit.body.inferenceConfig.maxTokens ?? config.maxTokens, max(left, AIConfigFit.answerRoom))
            let (sent, schema, tools) = (request, fit.schema, GuidedTool.limited(fit.tools))
            do {
                let json = try await Self.withTimeout(timeout) { try await guided.respond(to: sent, schema: schema, tools: tools) }
                return keep(hiding.restore(AIConfigPrompt.canonical(json)), key: key, answer)
            } catch AppleModelError.contextExceeded where !fit.counted && tried == nil {
                tried = fit
            }
        }
        throw AppleModelError.contextExceeded
    }

    private static func onDeviceKey(_ request: ConverseRequest, sentence: String, turns: [Refinement.Turn]) -> String {
        "@config|\(AIConfigPrompt.version)|apple-guided|\(request.system.map(\.text).joined())|\(sentence)"
            + (turns.isEmpty ? "" : "|" + Prompt.turnsKey(turns))
    }

    static func fitted(
        _ sentence: String, turns: [Refinement.Turn], context: AIConfigPrompt.Context, tools: [GuidedTool],
        protect: (ConverseRequest) -> ConverseRequest, scale initial: Double = 1,
        backend: any AppleGuidedBackend
    ) async -> AIConfigFit? {
        let contextSize = backend.contextSize
        func estimate(_ scale: Double) -> (AppleModelRequest, GuidedSchema, [GuidedTool]) -> Int {
            { request, schema, tools in
                Int((Double(AIConfigFit.estimatedTokens(request, schema: schema, tools: tools)) * scale).rounded(.up))
            }
        }
        func plan(_ scale: Double) -> AIConfigFit? {
            AIConfigFit.plan(
                sentence, turns: turns, context: context, tools: tools, protect: protect, budget: contextSize,
                contextSize: contextSize, measure: estimate(scale))
        }
        func count(_ fit: AIConfigFit) async -> Int? {
            let request = AppleModel.request(
                from: fit.body, maxTokens: fit.body.inferenceConfig.maxTokens ?? context.config.maxTokens,
                contextSize: contextSize)
            return await backend.tokenCount(of: request, schema: fit.schema, tools: fit.tools)
        }
        func fits(_ fit: AIConfigFit, _ tokens: Int) -> Bool { tokens <= contextSize - AIConfigFit.reserve(tools: !fit.tools.isEmpty) }
        var scale = initial
        var whole = AIConfigFit.build(
            sentence, turns: turns, context: context, scope: .everything, tools: tools, protect: protect,
            contextSize: contextSize, measure: estimate(1))
        if let counted = await count(whole) {
            guard !fits(whole, counted) else {
                whole.tokens = counted
                whole.counted = true
                return whole
            }
            scale = Double(counted) / Double(max(whole.tokens, 1))
        }
        var fitted: AIConfigFit?
        for _ in 0..<3 {
            guard var fit = plan(scale) else { break }
            guard let counted = await count(fit) else { return fitted ?? fit }
            let ratio = Double(counted) / Double(max(fit.tokens, 1))
            guard fits(fit, counted) else {
                scale *= ratio * 1.05
                continue
            }
            fit.tokens = counted
            fit.counted = true
            guard fitted == nil, ratio < 0.95 else { return fit }
            fitted = fit
            scale *= ratio
        }
        return fitted
    }

    private func collect(_ stream: AsyncThrowingStream<BedrockStreamEvent, Error>) async throws -> String {
        var text = ""
        for try await event in stream {
            switch event {
            case let .textDelta(delta): text += delta
            case let .textReplaced(whole): text = whole
            default: break
            }
            if text.utf8.count > 64 * 1024 { break }
        }
        try Task.checkCancellation()
        return text
    }

    public static func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ work: @escaping @Sendable () async throws -> T) async throws -> T
    {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(for: .heldSeconds(seconds))
                throw AppleModelError.timedOut(seconds)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
    }
}

public struct GuidedTool: Sendable {
    public var name: String
    public var description: String
    public var arguments: [(name: String, description: String)]
    public var call: @Sendable ([String: String]) async -> String

    public init(
        name: String, description: String, arguments: [(name: String, description: String)],
        call: @escaping @Sendable ([String: String]) async -> String
    ) {
        self.name = name
        self.description = description
        self.arguments = arguments
        self.call = call
    }

    static let maxCallsEach = 3
    static let maxCalls = 6
    static let enough = "No more lookups: answer now with what you have, without calling a tool."

    static func limited(_ tools: [GuidedTool]) -> [GuidedTool] {
        let calls = Locked(initialState: [String: Int]())
        return tools.map { tool in
            var limited = tool
            limited.call = { arguments in
                let allowed = calls.withLock { calls in
                    guard calls[tool.name, default: 0] < maxCallsEach, calls.values.reduce(0, +) < maxCalls else { return false }
                    calls[tool.name, default: 0] += 1
                    return true
                }
                return allowed ? await tool.call(arguments) : enough
            }
            return limited
        }
    }
}

public protocol AppleGuidedBackend: AppleModelBackend {
    func respond(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws -> String
    func prewarm()
    func tokenCount(of request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async -> Int?
    func respondWithUsage(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws
        -> (json: String, usage: GuidedUsage?)
}

extension AppleGuidedBackend {
    public func prewarm() {}
    public func tokenCount(of request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async -> Int? { nil }
    public func respondWithUsage(to request: AppleModelRequest, schema: GuidedSchema, tools: [GuidedTool]) async throws
        -> (json: String, usage: GuidedUsage?)
    {
        (try await respond(to: request, schema: schema, tools: tools), nil)
    }
}

public struct GuidedUsage: Equatable, Sendable {
    public var input: Int
    public var output: Int
    public var transcript: Int?

    public init(input: Int, output: Int, transcript: Int?) {
        self.input = input
        self.output = output
        self.transcript = transcript
    }
}
