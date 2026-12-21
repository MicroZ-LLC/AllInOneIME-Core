import Foundation

struct FastRoute {
    var config: Config
    var slow = false
    var session: ClaudeSessionManager?

    var model: String {
        guard slow else { return config.activeModel }
        return "session:" + (session?.backend.agent.rawValue ?? "none")
    }

    func fallbackNote(after error: ClaudeSessionError, agent: SessionAgent) throws -> String {
        if error == .settingsUnreadable { throw error }
        guard !slow else { throw ClaudeSessionError.failed(error.description(for: agent)) }
        return error.fallbackNote(for: agent)
    }
}

extension Converter {
    func fastSettings(app: String?) throws -> FastRoute {
        fast(try Self.settings(try loadConfig(), app: app))
    }

    func fast(_ config: Config) -> FastRoute {
        guard let fast = fastConfig(config) else { return FastRoute(config: config, slow: true, session: questionSession(config)) }
        return FastRoute(config: fast)
    }

    public func fastConfig(_ config: Config, readingKeys: Bool = true, asksOnDevice: Bool = true) -> Config? {
        guard case .cli = config.ai else { return config }
        return config.fastConfig(ready: { readingKeys ? isReady($0, config: config) : hasKey($0, config: config) },
                                 apple: asksOnDevice ? client.apple.availability : client.apple.presumedAvailability)
    }

    func hasKey(_ provider: Provider, config: Config) -> Bool {
        switch provider {
        case .apple, .bedrock:
            return isReady(provider, config: config)
        case .anthropic, .gemini, .openai, .hosted:
            guard HTTPProviders.host(of: config.settings(for: provider)) != nil else { return false }
            return APIKeys.source(provider).sent(by: provider, in: config) != .none
        }
    }

    func isReady(_ provider: Provider, config: Config) -> Bool {
        switch provider {
        case .apple:
            return client.apple.availability == .available
        case .bedrock:
            return hasAWSProfile(config.awsProfile)
        case .anthropic, .gemini, .openai, .hosted:
            guard let host = HTTPProviders.host(of: config.settings(for: provider)),
                  let key = (try? loadKey(provider, host)) ?? nil else { return false }
            return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func redacting<T>(_ route: FastRoute, _ body: (inout Redaction?) -> T) -> (redaction: Redaction?, result: T) {
        var redaction = Redaction(route.config.redaction)
        let result = body(&redaction)
        return (redaction, result)
    }

    func stream(_ request: ConverseRequest, _ route: FastRoute, drafts: Bool = false) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        guard route.slow else {
            return client.stream(request, config: route.config, loadCredentials: loadCredentials, loadKey: loadKey)
        }
        guard let session = route.session else {
            return AsyncThrowingStream { $0.finish(throwing: ClaudeSessionError.notInstalled) }
        }
        return Self.sessionStream(request, session: session, drafts: drafts)
    }

    static func sessionStream(_ request: ConverseRequest, session: ClaudeSessionManager,
                              drafts: Bool = false) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        taskStream { continuation in
            do {
                var text = "", sent = ""
                for try await more in session.ask(sessionMessage(request), in: .oneOff) {
                    text = more
                    guard let shown = drafts ? more : QuestionChat.Drafts.writing(cleanedText(more), complete: false) else { continue }
                    sent = shown
                    continuation.yield(.textReplaced(sent))
                }
                let all = drafts ? text : QuestionChat.Drafts.writing(cleanedText(text), complete: true) ?? ""
                if all != sent { continuation.yield(.textReplaced(all)) }
                continuation.yield(.messageStop(reason: "end_turn"))
            } catch let error as ClaudeSessionError {
                throw ClaudeSessionError.failed(error.description(for: session.backend.agent))
            }
        }
    }

    private static func cleanedText(_ text: String) -> String {
        cleaned(text).joined(separator: "\n")
    }

    static func sessionMessage(_ request: ConverseRequest) -> String {
        let instructions = request.system.map(\.text).joined(separator: "\n\n")
        let messages = request.messages.map { message in
            let text = message.content.map(\.text).joined(separator: "\n")
            return message.role == "assistant" ? "Your earlier answer:\n" + text : text
        }
        return "This is a writing task, not a question: follow these instructions exactly and write only what they ask for.\n\n"
            + "<instructions>\n" + instructions + "\n</instructions>\n\n" + messages.joined(separator: "\n\n")
    }
}
