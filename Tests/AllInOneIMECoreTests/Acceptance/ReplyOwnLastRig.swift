import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum ReplyOwnLastRig {
    static let names = "Alex Example, alexe"
    static let asks = "who wrote the latest message"
    static let opening = "\n<page>\n"
    static let body = "Can we move the review to Friday?"

    static let mail = PageContext(
        url: "https://mail.example.com/mail/u/0/#sent/1", title: "Review - alex@example.com - Example Mail",
        field: "[field: Message Body]", thread: "Ann Lee\nto me\nShall we meet on Thursday?\nme\nto Ann\n" + body)

    static let marks = ["\"me\"", "\"You\"", "\"我\"", "one of the user's names", "the account the page is signed in to",
                        "it goes to somebody else and not \"to me\""]
    static let outcomes = ["If the user wrote it", "write 3 follow-ups", "If somebody else wrote it, or nothing tells", "reply to it"]

    static func times(_ part: String, in whole: String) -> Int { whole.components(separatedBy: part).count - 1 }

    static func message(_ context: ReplyContext = ReplyContext(intent: "say yes"), page: PageContext = mail) -> String {
        Prompt.replyMessage(Prompt.replyMessage(context), page: page)
    }

    static func halves(_ message: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> (before: String, page: String) {
        let start = try #require(message.range(of: opening), "no page: \(message)", sourceLocation: sourceLocation)
        return (String(message[..<start.lowerBound]), String(message[start.upperBound...]))
    }

    static func rule(sourceLocation: SourceLocation = #_sourceLocation) throws -> String {
        let before = try halves(message(), sourceLocation: sourceLocation).before
        let given = Prompt.replyMessage(ReplyContext(intent: "say yes"))
        try #require(before.hasPrefix(given), "\(before)", sourceLocation: sourceLocation)
        let rule = before.dropFirst(given.count).trimmingCharacters(in: .newlines)
        try #require(!rule.isEmpty, "nothing asks who wrote the latest message", sourceLocation: sourceLocation)
        return rule
    }

    static func request(_ input: String, _ appClass: AppClass = .other, setting: Int? = nil, turns: [Refinement.Turn] = []) -> ConverseRequest {
        var config = Config.default
        if let setting { config.maxTokens = setting }
        return Prompt.replyRequest(input: input, tone: .natural, appClass: appClass, config: config, turns: turns)
    }

    static func turns(_ instructions: [String]) -> [Refinement.Turn] {
        let answer = ConversionResult(versions: ["Yes.", "Sure.", "OK."].map { CandidateLine($0) })
        return instructions.map { Refinement.Turn(answer: answer, instruction: $0) }
    }

    static func texts(_ request: ConverseRequest) -> [String] {
        request.system.map(\.text) + request.messages.flatMap(\.content).map(\.text)
    }

    enum Service: String, CaseIterable, Sendable {
        case anthropic, gemini, openai, bedrock

        var provider: Provider {
            switch self {
            case .anthropic: .anthropic
            case .gemini: .gemini
            case .openai: .openai
            case .bedrock: .bedrock
            }
        }

        func limit(in body: String) -> Int? {
            let json = AutocompleteChatSend.json(body)
            switch self {
            case .anthropic, .openai: return json["max_tokens"] as? Int
            case .gemini: return (json["generationConfig"] as? [String: Any])?["maxOutputTokens"] as? Int
            case .bedrock: return (json["inferenceConfig"] as? [String: Any])?["maxTokens"] as? Int
            }
        }

        func bodies(_ prompt: PromptText, setting: Int? = nil, hiding: [String]? = nil, effort: String = "",
                    app: String = "com.google.Chrome", turns: [Refinement.Turn] = []) async -> [String] {
            let config = AutocompleteChatSend.config(words: hiding ?? [], hiding: hiding != nil) {
                $0.provider = provider
                ($0.anthropic.effort, $0.gemini.effort, $0.openai.effort) = (effort, effort, effort)
                if let setting { $0.maxTokens = setting }
            }
            let stub = StubHTTP()
            for host in ["chat-anthropic.example", "chat-gemini.example", "chat-openai.example", "bedrock-runtime.us-west-2.amazonaws.com"] {
                stub.register(host: host, StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: []))
            }
            let converter = Converter(
                client: BedrockClient(session: stub.session()), loadConfig: { config },
                loadCredentials: { _ in
                    AWSSharedConfig.Resolved(credentials: AWSCredentials(accessKeyId: "AKIDTEST", secretAccessKey: "secret"), region: "us-west-2")
                },
                loadKey: { _, _ in ESRig.providerKey }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
            _ = await AppleAcceptance.outcome(
                converter.generate(.reply, input: prompt.text, app: app, turns: turns, escapedLayers: prompt.escapedLayers), limit: .seconds(60))
            return stub.allRequests.map { RedactionTests.body($0) }
        }
    }
}
