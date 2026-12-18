import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 5: the independent review of Core #15 at 34a83d8, findings 3 and 4. Written by
// the test author, an agent separate from the implementer, from the review's decision, which round 4 began: what is
// decided on an error inside the process is decided on the error as the server said it; only what is shown, logged or
// handed out is masked (`CredentialMask`), once, after the decision.
//
// - Finding 3: with `masking: false` the HTTP error path still writes "***" over the whole key in the RAW body before
//   it is read (`HTTPProviders.hiding(secret, in: body)`, `SSEStream.events`), and so do the stream's error event
//   (`HTTPProviders.events(fromData:provider:hiding:)`) and the request asked without streaming (`WholeAnswer.events`).
//   An OpenAI-compatible server (a local one takes any key) set up with the key `temperature` refuses the temperature:
//   "'temperature' is not supported" is read as "'***' is not supported", `TemperatureSupport.refuses` doesn't see the
//   word, and the request fails instead of going again without it. Round 4's test used a longer key that only holds
//   the word, which the raw body never has whole.
// - Finding 4: Bedrock's errors are masked with the request's credentials (`BedrockClient.converseStream`, with or
//   without a temperature) before `ChatClient.bedrockStream` reads them for a credential refresh
//   (`isExpiredCredentials`) and for a model the region doesn't serve (`isInvalidModel`). A session token that shares 8
//   characters in a row with `ExpiredTokenException` turns that type into "Expired***…", the exact match fails, and
//   an exception in the stream (no HTTP status for the 403 fallback) isn't refreshed; so is an
//   `UnrecognizedClientException` (its message doesn't say "expired"), and a `ValidationException` "The provided model
//   identifier is invalid." isn't named as the model the region doesn't serve. Decided: refresh and model-region errors
//   are classified before the mask of that attempt; what the user is finally shown is masked all the same.

// MARK: - Finding 3: a key that is the word "temperature"

@Suite struct DiagnosticsTemperatureKeyTests {
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    /// The key of a local OpenAI-compatible server (or a proxy in front of the Claude API): the word itself.
    static let key = "temperature"

    static let claudeRefusal = DiagnosticsTemperatureRetryUnmaskedTests.claudeRefusal
    static let openAIRefusal = DiagnosticsTemperatureRetryUnmaskedTests.openAIRefusal

    /// The review's case: HTTP 400, the temperature refused; asked again without it.
    @Test(arguments: [Provider.openai, .anthropic])
    func aRefusedTemperatureIsAskedAgainWhenTheKeyIsTheWord(_ provider: Provider) async {
        let rig = Rig(provider, replies: provider == .openai ? [Self.openAIRefusal, TemperatureRetryTests.openAIAnswer]
                                                             : [Self.claudeRefusal, TemperatureRetryTests.claudeAnswer])
        let (text, error) = await rig.ask(key: Self.key)
        #expect(error == nil && text == "OK", "\(provider): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"], "\(provider)")
    }

    /// The same refusal as an error event in the stream (HTTP 200): asked again without the temperature, streamed.
    @Test func aRefusedTemperatureInTheStreamIsAskedAgainWhenTheKeyIsTheWord() async {
        let refusal = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"Unsupported value: 'temperature' does not support 0.7 with this model."}}"#)
        let rig = Rig(.openai, replies: [refusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: Self.key)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    /// #248's backend: its stream has no answer, so it is asked without streaming (`WholeAnswer`), which refuses the
    /// temperature (HTTP 400); asked again without it. With an ordinary key (the control) this passes today.
    @Test(arguments: [key, DXKey.long])
    func aRefusedTemperatureAskedWithoutStreamingIsAskedAgainWithoutIt(_ key: String) async {
        let unanswered = OpenAIStreamErrorsAcceptanceTests.sse(OpenAIStreamErrorsAcceptanceTests.issueStream)
        let rig = Rig(.openai, replies: [unanswered, Self.openAIRefusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: key)
        #expect(error == nil && text == "OK", "\(key): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "0.7 unstreamed", "none"], "\(key)")
    }

    /// Asked again and refused again, the key echoed: decided on the words as they came, shown masked.
    @Test func refusedAgainTheKeyIsMaskedInWhatIsShown() async {
        let second = DXKeyPath.body(401, #"{"error":{"message":"Incorrect API key provided: temperature","type":"invalid_request_error","code":"invalid_api_key"}}"#)
        let rig = Rig(.openai, replies: [Self.openAIRefusal, second])
        let (_, error) = await rig.ask(key: Self.key)
        #expect(rig.sent == ["0.7", "none"])
        R4Key.expectNotShown(error, key: Self.key, "refused again")
    }
}

// MARK: - Finding 4: Bedrock's refresh and model-region errors, read before the mask

@Suite struct DiagnosticsBedrockUnmaskedTests {
    /// A temporary credential's session token (STS's shape) with `word` in it; else as `DXCredential.sessionToken`.
    static func token(holding word: String) -> String {
        "IQoJb3JpZ2luX2VjEDXKEY31" + word + "WEaCXVzLWVhc3QtMSJIMEYCIQCz8Hn4Pv2Ls6Qd1Rf7Tg3Yk9Uj5Wm0Xa+bNcE2iFgAiEAo4G"
            + "p7Kq1Ms8Nt3Ov6Pw9Qx2Ry5Sz0Ta4Ub7Vc1Wd8Xe/Yf3Zg6Ah9Bi2Cj5Dk8El1Fm4Gn7Ho0Ip3Jq6Kr9Ls2Mt5Nu8Ov=="
    }

    static func credentials(_ token: String) -> AWSCredentials {
        AWSCredentials(accessKeyId: DXKey.accessKeyID, secretAccessKey: DXCredential.secretAccessKey, sessionToken: token)
    }

    /// The credentials loaded again (no `refresh`: `ChatClient.bedrockStream` loads them again) are these.
    static let fresh = credentials(DXCredential.sessionToken)

    static let expired = "The security token included in the request is expired"

    /// One request through a `ChatClient` of the test's own, as every caller sends one, to a stub of its own; the
    /// profile's credentials `first`, then `fresh` each time they are loaded again.
    struct Rig {
        let stub = DXStub()
        let region: String
        let host: String
        let loads = Locked<Int>(initialState: 0)
        let config: Config

        init(temperature: Double?, replies: [DXStub.Reply]) {
            let region = "dxs-\(UUID().uuidString.prefix(8).lowercased())"
            self.region = region
            host = "bedrock-runtime.\(region).amazonaws.com"
            config = TemperatureRetryTests.bedrock(region: region, model: "dxs.model-v1", temperature: temperature)
            stub.serve(host, replies)
        }

        func ask(first: AWSCredentials) async -> (text: String, error: Error?) {
            let client = ChatClient(bedrock: BedrockClient(session: stub.session()))
            let body = TemperatureRetryTests.body(temperature: config.temperature)
            let loads = loads
            var text = ""
            do {
                for try await event in client.stream(body, config: config, loadCredentials: { _ in
                    let count = loads.withLock { count in
                        count += 1
                        return count
                    }
                    return AWSSharedConfig.Resolved(credentials: count == 1 ? first : DiagnosticsBedrockUnmaskedTests.fresh, region: nil)
                }, loadKey: { _, _ in nil }) {
                    if case let .textDelta(delta) = event { text += delta }
                }
            } catch {
                return (text, error)
            }
            return (text, nil)
        }

        /// The session token each request carried.
        var tokens: [String] { stub.requests(host).map { $0.value(forHTTPHeaderField: "X-Amz-Security-Token") ?? "none" } }
    }

    static func exception(_ type: String, _ message: String) -> DXStub.Reply {
        DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", type), (":content-type", "application/json")],
                            #"{"message":"\#(message)"}"#)
    }

    static func refused(_ status: Int, _ type: String, _ message: String) -> DXStub.Reply {
        DXStub.json(status, ["message": message], headers: ["x-amzn-ErrorType": type + ":http://internal.amazon.com/coral/com.amazon.coral.service/"])
    }

    /// Each refusal of expired or unknown credentials, before any text, and the word of its type the first session token
    /// holds; refreshed and sent again once. The controls pass today: the same refusal and an ordinary token, and a 403
    /// whose message says it expired (read without its type).
    static let refreshCases: [(name: String, token: String, refusal: DXStub.Reply)] = [
        ("stream ExpiredTokenException, the token holding TokenException", token(holding: "TokenException"),
         exception("ExpiredTokenException", expired)),
        ("stream ExpiredTokenException, the token holding ExpiredToken", token(holding: "ExpiredToken"),
         exception("ExpiredTokenException", expired)),
        ("http 403 UnrecognizedClientException, the token holding UnrecognizedClient", token(holding: "UnrecognizedClient"),
         refused(403, "UnrecognizedClientException", "The security token included in the request is invalid.")),
        ("stream ExpiredTokenException, an ordinary token (control)", DXCredential.sessionToken.replacingOccurrences(of: "DXKEY27", with: "DXKEY32"),
         exception("ExpiredTokenException", expired)),
        ("http 403 ExpiredTokenException saying it expired, the token holding TokenException (control)", token(holding: "TokenException"),
         refused(403, "ExpiredTokenException", expired)),
    ]

    @Test(arguments: refreshCases.map(\.name), [nil, 0.7] as [Double?])
    func expiredCredentialsAreRefreshedWhateverTheTokenHolds(_ name: String, _ temperature: Double?) async throws {
        let item = try #require(Self.refreshCases.first { $0.name == name })
        let rig = Rig(temperature: temperature, replies: [item.refusal, try TemperatureRetryTests.bedrockAnswer()])
        let (text, error) = await rig.ask(first: Self.credentials(item.token))
        #expect(error == nil && text.contains("under the weather"),
                "\(name), temperature \(String(describing: temperature)): not refreshed: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.tokens == [item.token, DXCredential.sessionToken], "\(name)")
        #expect(rig.loads.withLock { $0 } == 2, "\(name)")
    }

    /// Refreshed, refused again, the new token echoed: two requests, and what the user is shown holds none of it.
    @Test(arguments: [nil, 0.7] as [Double?])
    func refusedAgainAfterTheRefreshTheErrorShownIsMasked(_ temperature: Double?) async {
        let first = Self.token(holding: "TokenException")
        let again = Self.exception("ExpiredTokenException", "The security token \(DXCredential.sessionToken) is expired")
        let rig = Rig(temperature: temperature, replies: [Self.exception("ExpiredTokenException", Self.expired), again])
        let (_, error) = await rig.ask(first: Self.credentials(first))
        #expect(rig.tokens == [first, DXCredential.sessionToken])
        R4Key.expectNotShown(error, key: DXCredential.sessionToken, "refused again, temperature \(String(describing: temperature))")
    }

    /// "The provided model identifier is invalid." names the model and the region (`BedrockError.modelNotInRegion`),
    /// whatever the token holds. The control passes today: an ordinary token.
    @Test(arguments: [token(holding: "ValidationException"), DXCredential.sessionToken], [nil, 0.7] as [Double?])
    func aModelTheRegionDoesNotServeIsNamedWhateverTheTokenHolds(_ token: String, _ temperature: Double?) async {
        let invalid = Self.refused(400, "ValidationException", "The provided model identifier is invalid.")
        let rig = Rig(temperature: temperature, replies: [invalid])
        let (_, error) = await rig.ask(first: Self.credentials(token))
        let expected = BedrockError.modelNotInRegion(model: rig.config.bedrockModelId(in: rig.region), region: rig.region)
        #expect(error as? BedrockError == expected,
                "temperature \(String(describing: temperature)): \(error.map { DXShown.describe($0, in: "en") } ?? "no error")")
    }
}
