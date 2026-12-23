import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct AutocompleteChatSent {
    let answer: Autocomplete.Answer?
    let requests: [URLRequest]
    let onDevice: [AppleModelRequest]

    var body: String { RedactionTests.body(requests.last) }
    var path: String { requests.last?.url?.path ?? "" }
    var shown: String? { answer?.text }
    var user: String { AutocompleteChatSend.user(in: body) }
    var system: String { AutocompleteChatSend.system(in: body) }

    var conversation: [String] {
        guard let start = user.range(of: "<conversation>\n"), let end = user.range(of: "\n</conversation>\n") else { return [] }
        return user[start.upperBound..<end.lowerBound].components(separatedBy: "\n")
    }
}

enum AutocompleteChatSend {
    static func config(words: [String] = [], hiding: Bool = true, yourName: String = "",
                       _ change: (inout Config) -> Void = { _ in }) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, OutputLanguage("fr")])
        config.provider = .anthropic
        config.anthropic = ProviderSettings(model: "es-model", baseURL: "https://chat-anthropic.example")
        config.gemini = ProviderSettings(model: "es-model", baseURL: "https://chat-gemini.example")
        config.openai = ProviderSettings(model: "es-model", baseURL: "https://chat-openai.example/v1")
        config.redaction = RedactionSettings(enabled: hiding, customWords: words)
        config.agentPageContext = true
        config.autocomplete = true
        config.yourName = yourName
        change(&config)
        return config
    }

    static func send(_ context: Autocomplete.Context, config: Config = config(), app: String? = ESRig.chatApp,
                     answer: String = "") async -> AutocompleteChatSent {
        let stub = StubHTTP()
        stub.register(host: "chat-anthropic.example", StubURLProtocol.Response(
            status: 200, headers: ["Content-Type": "text/event-stream"], chunks: [RedactionTests.claudeAnswer(answer)]))
        let model = ContinuingModel { _ in answer }
        let converter = Converter(
            client: BedrockClient(session: stub.session()), loadConfig: { config },
            loadCredentials: { _ in
                AWSSharedConfig.Resolved(credentials: AWSCredentials(accessKeyId: "AKIDTEST", secretAccessKey: "secret"), region: nil)
            },
            loadKey: { _, _ in ESRig.providerKey }, loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in false })
        let result = try? await converter.autocomplete(context, app: app)
        return AutocompleteChatSent(answer: result, requests: stub.allRequests, onDevice: model.requests)
    }

    static func json(_ body: String) -> [String: Any] {
        ((try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]) ?? [:]
    }

    static func text(_ value: Any?) -> String {
        if let text = value as? String { return text }
        return (value as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n") ?? ""
    }

    static func user(in body: String) -> String { text((json(body)["messages"] as? [[String: Any]])?.last?["content"]) }
    static func system(in body: String) -> String { text(json(body)["system"]) }
}
