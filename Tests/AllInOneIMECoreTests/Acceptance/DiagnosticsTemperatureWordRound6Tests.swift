import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct DiagnosticsTemperatureWordRound6Tests {
    typealias Rig = DiagnosticsEchoedKeyTemperatureRound5Tests.Rig

    static let keys: [(key: String, wordEnd: Int)] = [
        ("sk.local.temperature.proxy", 20), ("sk/local/temperature/proxy", 20), ("sk.local.top_p.proxy", 14),
    ]

    static func message(_ key: String, left: Int, before: String = "") -> String {
        let said = "Invalid API key: "
        let filler = String(repeating: "Please check the account settings and try again. ", count: 8)
        let lead = before + String(filler.prefix(300 - left - said.count - before.count)) + said
        return lead + key + ". Check the key in Settings."
    }

    static func badRequest(_ provider: Provider, _ message: String, code: String = "invalid_api_key") -> DXStub.Reply {
        provider == .openai
            ? DXKeyPath.body(400, #"{"error":{"message":"\#(message)","type":"invalid_request_error","code":"\#(code)"}}"#)
            : DXKeyPath.body(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"\#(message)"}}"#)
    }

    static func answer(_ provider: Provider) -> DXStub.Reply {
        provider == .openai ? TemperatureRetryTests.openAIAnswer : TemperatureRetryTests.claudeAnswer
    }

    static func cases(_ lefts: ((key: String, wordEnd: Int)) -> [Int]) -> [String] {
        keys.flatMap { item in lefts(item).map { "\(item.key) / \($0) left" } }
    }

    static func parse(_ name: String) throws -> (key: String, left: Int) {
        let parts = name.components(separatedBy: " / ")
        return (parts[0], try #require(Int(parts[1].prefix { $0.isNumber })))
    }

    static func expectNotARefusal(_ provider: Provider, _ reply: DXStub.Reply, key: String, _ name: String,
                                  sourceLocation: SourceLocation = #_sourceLocation) async {
        let rig = Rig(provider, replies: [reply, answer(provider)])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: key)
        #expect(rig.sent == ["0.7"], "\(provider), \(name): asked again without the temperature: \(rig.sent)",
                sourceLocation: sourceLocation)
        #expect(error != nil && text.isEmpty, "\(provider), \(name): answered \"\(text)\" after the bad key",
                sourceLocation: sourceLocation)
        #expect(!rig.remembered, "\(provider), \(name): the model is remembered as refusing the temperature",
                sourceLocation: sourceLocation)
    }

    static func expectARefusal(_ provider: Provider, _ reply: DXStub.Reply, key: String, _ name: String,
                               sourceLocation: SourceLocation = #_sourceLocation) async {
        let rig = Rig(provider, replies: [reply, answer(provider)])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: key)
        #expect(error == nil && text == "OK",
                "\(provider), \(name): not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)",
                sourceLocation: sourceLocation)
        #expect(rig.sent == ["0.7", "none"], "\(provider), \(name)", sourceLocation: sourceLocation)
        #expect(rig.remembered, "\(provider), \(name): not remembered", sourceLocation: sourceLocation)
    }

    @Test(arguments: [Provider.openai, .anthropic], cases { Array($0.wordEnd..<$0.key.count) })
    func anEchoTheCapCutsIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        await Self.expectNotARefusal(provider, Self.badRequest(provider, Self.message(key, left: left)), key: key, name)
    }

    @Test(arguments: cases { Array($0.wordEnd..<$0.key.count) })
    func anEchoTheCapCutsInTheStreamIsNotATemperatureRefusal(_ name: String) async throws {
        let (key, left) = try Self.parse(name)
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(Self.message(key, left: left))"}}"#)
        let rig = Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        _ = await rig.ask(key: key)
        #expect(!rig.sent.contains { $0.hasPrefix("none") }, "\(name): asked again without the temperature: \(rig.sent)")
        #expect(!rig.remembered, "\(name): the model is remembered as refusing the temperature")
    }

    static let hyphenated = [
        "The model rejects temperature-related settings",
        "This model does not support temperature-based sampling.",
        "Sampling settings are fixed for this model: top_p-style parameters are not accepted.",
    ]

    @Test(arguments: [Provider.openai, .anthropic], hyphenated)
    func hyphenatedProseIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await Self.expectARefusal(provider, Self.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    @Test func hyphenatedProseInTheStreamIsATemperatureRefusal() async {
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(Self.hyphenated[0])"}}"#)
        let rig = Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: DXKey.long)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
        #expect(rig.remembered)
    }

    @Test func bedrockHyphenatedProseIsATemperatureRefusal() async throws {
        let refusal = TemperatureRetryTests.bedrockRefusal("The model rejects temperature-related settings")
        let rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig(.bedrock, model: "us.deepseek.r1-v1:0",
                                                                replies: [refusal, try TemperatureRetryTests.bedrockAnswer()])
        let (text, error) = await rig.ask(key: "")
        #expect(error == nil && text.contains("under the weather"), "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    @Test(arguments: [Provider.openai, .anthropic], cases { [$0.wordEnd - 1, $0.key.count] })
    func anEchoCutBeforeTheWordOrWholeIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        await Self.expectNotARefusal(provider, Self.badRequest(provider, Self.message(key, left: left)), key: key, name)
    }

    @Test(arguments: [Provider.openai, .anthropic], cases { [$0.wordEnd] })
    func aRealRefusalBeforeACutEchoIsStillAskedAgain(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        let before = "Unsupported parameter: 'temperature' is not supported with this model. "
        await Self.expectARefusal(provider, Self.badRequest(provider, Self.message(key, left: left, before: before)), key: key, name)
    }

    static let hyphenatedKeys: [(key: String, left: Int)] = [
        (R4Key.withTemperature, R4Key.withTemperature.count), ("sk-proxy-temperature", 20), ("temperature-proxy-0042", 16),
        (R4Key.withTemperature, 20), (R4Key.withTemperature, 23),
    ]

    @Test(arguments: [Provider.openai, .anthropic], hyphenatedKeys.map { "\($0.key) / \($0.left) left" })
    func aHyphenatedKeyEchoedIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        await Self.expectNotARefusal(provider, Self.badRequest(provider, Self.message(key, left: left)), key: key, name)
    }
}
