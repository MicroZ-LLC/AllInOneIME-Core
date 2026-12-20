import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct DiagnosticsTemperatureKeyTests {
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    static let key = "temperature"

    static let claudeRefusal = DiagnosticsTemperatureRetryUnmaskedTests.claudeRefusal
    static let openAIRefusal = DiagnosticsTemperatureRetryUnmaskedTests.openAIRefusal

    @Test(arguments: [Provider.openai, .anthropic])
    func aRefusedTemperatureIsAskedAgainWhenTheKeyIsTheWord(_ provider: Provider) async {
        let rig = Rig(provider, replies: provider == .openai ? [Self.openAIRefusal, TemperatureRetryTests.openAIAnswer]
                                                             : [Self.claudeRefusal, TemperatureRetryTests.claudeAnswer])
        let (text, error) = await rig.ask(key: Self.key)
        #expect(error == nil && text == "OK", "\(provider): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"], "\(provider)")
    }

    @Test func aRefusedTemperatureInTheStreamIsAskedAgainWhenTheKeyIsTheWord() async {
        let refusal = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"Unsupported value: 'temperature' does not support 0.7 with this model."}}"#)
        let rig = Rig(.openai, replies: [refusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: Self.key)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    @Test(arguments: [key, DXKey.long])
    func aRefusedTemperatureAskedWithoutStreamingIsAskedAgainWithoutIt(_ key: String) async {
        let unanswered = OpenAIStreamErrorsAcceptanceTests.sse(OpenAIStreamErrorsAcceptanceTests.issueStream)
        let rig = Rig(.openai, replies: [unanswered, Self.openAIRefusal, TemperatureRetryTests.openAIAnswer])
        let (text, error) = await rig.ask(key: key)
        #expect(error == nil && text == "OK", "\(key): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "0.7 unstreamed", "none"], "\(key)")
    }

    @Test func refusedAgainTheKeyIsMaskedInWhatIsShown() async {
        let second = DXKeyPath.body(401, #"{"error":{"message":"Incorrect API key provided: temperature","type":"invalid_request_error","code":"invalid_api_key"}}"#)
        let rig = Rig(.openai, replies: [Self.openAIRefusal, second])
        let (_, error) = await rig.ask(key: Self.key)
        #expect(rig.sent == ["0.7", "none"])
        R4Key.expectNotShown(error, key: Self.key, "refused again")
    }
}

@Suite struct DiagnosticsBedrockUnmaskedTests {
    static func token(holding word: String) -> String {
        "IQoJb3JpZ2luX2VjEDXKEY31" + word + "WEaCXVzLWVhc3QtMSJIMEYCIQCz8Hn4Pv2Ls6Qd1Rf7Tg3Yk9Uj5Wm0Xa+bNcE2iFgAiEAo4G"
            + "p7Kq1Ms8Nt3Ov6Pw9Qx2Ry5Sz0Ta4Ub7Vc1Wd8Xe/Yf3Zg6Ah9Bi2Cj5Dk8El1Fm4Gn7Ho0Ip3Jq6Kr9Ls2Mt5Nu8Ov=="
    }

    static func credentials(_ token: String) -> AWSCredentials {
        AWSCredentials(accessKeyId: DXKey.accessKeyID, secretAccessKey: DXCredential.secretAccessKey, sessionToken: token)
    }

    static let fresh = credentials(DXCredential.sessionToken)

    static let expired = "The security token included in the request is expired"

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

        var tokens: [String] { stub.requests(host).map { $0.value(forHTTPHeaderField: "X-Amz-Security-Token") ?? "none" } }
    }

    static func exception(_ type: String, _ message: String) -> DXStub.Reply {
        DXWire.bedrockFrame([(":message-type", "exception"), (":exception-type", type), (":content-type", "application/json")],
                            #"{"message":"\#(message)"}"#)
    }

    static func refused(_ status: Int, _ type: String, _ message: String) -> DXStub.Reply {
        DXStub.json(status, ["message": message], headers: ["x-amzn-ErrorType": type + ":http://internal.amazon.com/coral/com.amazon.coral.service/"])
    }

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

    @Test(arguments: [nil, 0.7] as [Double?])
    func refusedAgainAfterTheRefreshTheErrorShownIsMasked(_ temperature: Double?) async {
        let first = Self.token(holding: "TokenException")
        let again = Self.exception("ExpiredTokenException", "The security token \(DXCredential.sessionToken) is expired")
        let rig = Rig(temperature: temperature, replies: [Self.exception("ExpiredTokenException", Self.expired), again])
        let (_, error) = await rig.ask(first: Self.credentials(first))
        #expect(rig.tokens == [first, DXCredential.sessionToken])
        R4Key.expectNotShown(error, key: DXCredential.sessionToken, "refused again, temperature \(String(describing: temperature))")
    }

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
