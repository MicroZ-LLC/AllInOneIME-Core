import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 5 (fix round): the independent review of Core #15 at 0259fd7, its second 🛑
// ("An echoed API key can disable temperature for a model", `TemperatureSupport.swift:148`). Written by the test author,
// an agent separate from the implementer.
//
// `TemperatureSupport.refuses` now reads the error as the server said it (round 4: a key holding the word must not stop a
// real refusal from being asked again) and splits its message into words at any character but ASCII letters, digits,
// `_` and `-`. A proxy (or a local server) that answers HTTP 400 "Invalid API key: sk.local.temperature.proxy" echoes a
// key whose dots (or slashes) split out the word "temperature": the bad key is read as a temperature refusal, the request
// goes again without the temperature, and, if that one is answered, the model is remembered as one that refuses a
// temperature (for the process, and in the cache file), so the user's temperature is dropped for it from then on.
//
// Decided: a parameter's name inside the key the request carries, echoed by the server, is not a refusal of that
// parameter: one request, the error shown (masked), nothing remembered. A real refusal still is, with the same key, and
// with the key echoed in the same message. The controls pass today.

@Suite struct DiagnosticsEchoedKeyTemperatureRound5Tests {
    /// Custom keys whose separators split out a parameter's name.
    static let keys = ["sk.local.temperature.proxy", "sk/local/temperature/proxy", "sk.local.top_p.proxy"]

    static let model = "r5-model"

    /// One request through a `ChatClient` of the test's own with a `TemperatureSupport` of its own (a cache file in a
    /// folder of the test's own), the provider's temperature 0.7, to a stub of its own.
    struct Rig {
        let stub = DXStub()
        let host: String
        let provider: Provider
        let config: Config
        let file = TemperatureRetryTests.cacheFile()
        let support: TemperatureSupport

        init(_ provider: Provider, replies: [DXStub.Reply]) {
            self.provider = provider
            host = DXStub.host("r5-\(provider.rawValue)")
            var config = Config.default
            config.uiLanguage = "en"
            config.provider = provider
            let settings = ProviderSettings(model: DiagnosticsEchoedKeyTemperatureRound5Tests.model,
                                            baseURL: "https://\(host)" + (provider == .openai ? "/v1" : ""), temperature: 0.7)
            if provider == .anthropic { config.anthropic = settings } else { config.openai = settings }
            self.config = config
            support = TemperatureSupport(file: file)
            stub.serve(host, replies)
        }

        func ask(key: String) async -> (text: String, error: Error?) {
            let client = ChatClient(bedrock: BedrockClient(session: stub.session(), temperatureSupport: support))
            var text = ""
            do {
                for try await event in client.stream(TemperatureRetryTests.body(temperature: nil), config: config,
                                                     loadCredentials: { _ in AWSSharedConfig.Resolved(credentials: DXCredential.aws, region: nil) },
                                                     loadKey: { _, _ in key }) {
                    if case let .textDelta(delta) = event { text += delta }
                }
            } catch {
                return (text, error)
            }
            return (text, nil)
        }

        /// Each request's temperature ("none" without one), and "unstreamed" for one asked without streaming.
        var sent: [String] {
            stub.requests(host).map { request in
                let json = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any] ?? [:]
                let temperature = (json["temperature"] as? Double).map { "\($0)" } ?? "none"
                return temperature + (json["stream"] as? Bool == false ? " unstreamed" : "")
            }
        }

        /// Whether the model is remembered as one that refuses a temperature: in this process, or in the cache file.
        var remembered: Bool {
            support.omits(provider, model: DiagnosticsEchoedKeyTemperatureRound5Tests.model)
                || FileManager.default.fileExists(atPath: file.path)
        }

        func cleanUp() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    }

    /// The proxy's answer to a key it doesn't know: HTTP 400, the key echoed, in each provider's error object.
    static func badKey(_ provider: Provider, _ key: String) -> DXStub.Reply {
        provider == .openai
            ? DXKeyPath.body(400, #"{"error":{"message":"Invalid API key: \#(key)","type":"invalid_request_error","code":"invalid_api_key"}}"#)
            : DXKeyPath.body(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"Invalid API key: \#(key)"}}"#)
    }

    // MARK: - The echoed key is not a temperature refusal

    /// The review's case: HTTP 400 echoing the key, then (were it asked again) an answer. One request, the error shown,
    /// nothing remembered.
    @Test(arguments: [Provider.openai, .anthropic], keys)
    func anEchoedKeyIsNotATemperatureRefusal(_ provider: Provider, _ key: String) async {
        let answer = provider == .openai ? TemperatureRetryTests.openAIAnswer : TemperatureRetryTests.claudeAnswer
        let rig = Rig(provider, replies: [Self.badKey(provider, key), answer])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: key)
        #expect(rig.sent == ["0.7"], "\(provider), \(key): asked again without the temperature: \(rig.sent)")
        #expect(error != nil && text.isEmpty, "\(provider), \(key): answered \"\(text)\" after the bad key")
        #expect(!rig.remembered, "\(provider), \(key): the model is remembered as refusing the temperature")
        if let error { R4Key.expectNotShown(error, key: key, "\(provider), \(key)") }
    }

    /// The same as an error event in an OpenAI-compatible stream (HTTP 200): not asked again without the temperature (it
    /// may be asked without streaming, `StreamingSupport`, which keeps the temperature), nothing remembered.
    @Test(arguments: keys)
    func anEchoedKeyInTheStreamIsNotATemperatureRefusal(_ key: String) async {
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"Invalid API key: \#(key)"}}"#)
        let rig = Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        _ = await rig.ask(key: key)
        #expect(!rig.sent.contains { $0.hasPrefix("none") }, "\(key): asked again without the temperature: \(rig.sent)")
        #expect(!rig.remembered, "\(key): the model is remembered as refusing the temperature")
    }

    // MARK: - Controls (pass today): a real refusal, with the same keys

    static let refusals: [(name: String, reply: @Sendable (Provider, String) -> DXStub.Reply)] = [
        ("the refusal", { provider, _ in
            provider == .openai ? DiagnosticsTemperatureRetryUnmaskedTests.openAIRefusal : DiagnosticsTemperatureRetryUnmaskedTests.claudeRefusal
        }),
        ("the refusal, the key echoed in it", { provider, key in
            let message = "Unsupported parameter: 'temperature' is not supported with this model (key \(key))."
            return provider == .openai
                ? DXKeyPath.body(400, #"{"error":{"message":"\#(message)","type":"invalid_request_error","param":"temperature"}}"#)
                : DXKeyPath.body(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"\#(message)"}}"#)
        }),
    ]

    /// A model that refuses the temperature, asked with one of these keys: asked again without it, and remembered.
    @Test(arguments: [Provider.openai, .anthropic], refusals.map(\.name))
    func aRealRefusalIsStillAskedAgainWithTheseKeys(_ provider: Provider, _ refusal: String) async throws {
        let item = try #require(Self.refusals.first { $0.name == refusal })
        for key in Self.keys {
            let rig = Rig(provider, replies: [item.reply(provider, key), provider == .openai ? TemperatureRetryTests.openAIAnswer
                                                                                         : TemperatureRetryTests.claudeAnswer])
            defer { rig.cleanUp() }
            let (text, error) = await rig.ask(key: key)
            #expect(error == nil && text == "OK",
                    "\(provider), \(refusal), \(key): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
            #expect(rig.sent == ["0.7", "none"], "\(provider), \(refusal), \(key)")
            #expect(rig.remembered, "\(provider), \(refusal), \(key): not remembered")
        }
    }
}
