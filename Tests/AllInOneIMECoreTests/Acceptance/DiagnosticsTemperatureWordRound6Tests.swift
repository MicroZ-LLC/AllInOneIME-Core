import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 6 (fix round): the independent review of Core #15 at 86a52e1, its second and
// third 🛑. Written by the test author, an agent separate from the implementer.
//
// - "A truncated key echo can disable temperature for a model" (`TemperatureSupport.swift:162`): `refuses` looks for the
//   request's key in the message as the parser left it, capped at 300 characters (`BedrockClient.capped`). An HTTP 400
//   (or an error event) that echoes "sk.local.temperature.proxy" where the cap cuts it after "temperature" holds no
//   whole echo, so the word "temperature" is read as a refusal: the request goes again without the temperature, and the
//   model is remembered (for the process and in the cache file) once that is answered.
// - "Hyphenated validation messages no longer trigger the temperature retry" (`TemperatureSupport.swift:167`): before
//   #15, `refuses` looked for the word anywhere in the message; now a word is a run of letters, digits, `_` AND `-`, so
//   "The model rejects temperature-related settings" (HTTP 400) has no word "temperature" and the request fails.
//
// Decided: a parameter's name inside an echo of the request's key, whole or cut by the cap, is not a refusal: one request,
// nothing remembered. A validation error that names the temperature or top_p in hyphenated prose is a refusal again:
// asked again without it, and remembered. The echoes round 4 and round 5 tested (`sk-local-temperature-proxy-0042`,
// `sk.local.temperature.proxy`) still are not refusals (`DiagnosticsEchoedKeyTemperatureRound5Tests` keeps running).
//
// Controls (pass today): the key cut before the word is whole, the whole key just before the cap, a real refusal before a
// cut echo, and hyphenated keys echoed whole or cut.

@Suite struct DiagnosticsTemperatureWordRound6Tests {
    typealias Rig = DiagnosticsEchoedKeyTemperatureRound5Tests.Rig

    /// A key holding a parameter's name between separators, and how many characters of it end that name.
    static let keys: [(key: String, wordEnd: Int)] = [
        ("sk.local.temperature.proxy", 20), ("sk/local/temperature/proxy", 20), ("sk.local.top_p.proxy", 14),
    ]

    /// `before`, filler, then "Invalid API key: " and `key` starting `left` characters before the 300-character cap.
    static func message(_ key: String, left: Int, before: String = "") -> String {
        let said = "Invalid API key: "
        let filler = String(repeating: "Please check the account settings and try again. ", count: 8)
        let lead = before + String(filler.prefix(300 - left - said.count - before.count)) + said
        return lead + key + ". Check the key in Settings."
    }

    /// HTTP 400 with `message`, in each provider's error object (OpenAI's with `code`).
    static func badRequest(_ provider: Provider, _ message: String, code: String = "invalid_api_key") -> DXStub.Reply {
        provider == .openai
            ? DXKeyPath.body(400, #"{"error":{"message":"\#(message)","type":"invalid_request_error","code":"\#(code)"}}"#)
            : DXKeyPath.body(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"\#(message)"}}"#)
    }

    static func answer(_ provider: Provider) -> DXStub.Reply {
        provider == .openai ? TemperatureRetryTests.openAIAnswer : TemperatureRetryTests.claudeAnswer
    }

    /// "key / left" for each key, `lefts` of it before the cap.
    static func cases(_ lefts: ((key: String, wordEnd: Int)) -> [Int]) -> [String] {
        keys.flatMap { item in lefts(item).map { "\(item.key) / \($0) left" } }
    }

    static func parse(_ name: String) throws -> (key: String, left: Int) {
        let parts = name.components(separatedBy: " / ")
        return (parts[0], try #require(Int(parts[1].prefix { $0.isNumber })))
    }

    /// Not a refusal: one request, the error ends it, nothing remembered.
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

    /// A refusal: asked again without the temperature, answered, remembered.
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

    // MARK: - Finding 2: an echo the cap cuts after the word (fail today)

    /// HTTP 400 echoing the key, cut by the cap after the parameter's name and before the key's end.
    @Test(arguments: [Provider.openai, .anthropic], cases { Array($0.wordEnd..<$0.key.count) })
    func anEchoTheCapCutsIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        await Self.expectNotARefusal(provider, Self.badRequest(provider, Self.message(key, left: left)), key: key, name)
    }

    /// The same as an error event in an OpenAI-compatible stream (HTTP 200): not asked again without the temperature (it
    /// may be asked without streaming, which keeps it), nothing remembered.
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

    // MARK: - Finding 3: hyphenated prose (fail today)

    static let hyphenated = [
        "The model rejects temperature-related settings",
        "This model does not support temperature-based sampling.",
        "Sampling settings are fixed for this model: top_p-style parameters are not accepted.",
    ]

    /// HTTP 400 naming the parameter in hyphenated prose: asked again without the temperature, and remembered.
    @Test(arguments: [Provider.openai, .anthropic], hyphenated)
    func hyphenatedProseIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await Self.expectARefusal(provider, Self.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    /// The same as an error event in an OpenAI-compatible stream: asked again without the temperature, streamed.
    @Test func hyphenatedProseInTheStreamIsATemperatureRefusal() async {
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(Self.hyphenated[0])"}}"#)
        let rig = Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: DXKey.long)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
        #expect(rig.remembered)
    }

    /// Bedrock's ValidationException in hyphenated prose: asked again without the temperature.
    @Test func bedrockHyphenatedProseIsATemperatureRefusal() async throws {
        let refusal = TemperatureRetryTests.bedrockRefusal("The model rejects temperature-related settings")
        let rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig(.bedrock, model: "us.deepseek.r1-v1:0",
                                                                replies: [refusal, try TemperatureRetryTests.bedrockAnswer()])
        let (text, error) = await rig.ask(key: "")
        #expect(error == nil && text.contains("under the weather"), "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    // MARK: - Controls (pass today)

    /// The key cut before the parameter's name is whole, and the whole key just before the cap: not refusals.
    @Test(arguments: [Provider.openai, .anthropic], cases { [$0.wordEnd - 1, $0.key.count] })
    func anEchoCutBeforeTheWordOrWholeIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        await Self.expectNotARefusal(provider, Self.badRequest(provider, Self.message(key, left: left)), key: key, name)
    }

    /// A real refusal before an echo the cap cuts after the word: still asked again, and remembered.
    @Test(arguments: [Provider.openai, .anthropic], cases { [$0.wordEnd] })
    func aRealRefusalBeforeACutEchoIsStillAskedAgain(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try Self.parse(name)
        let before = "Unsupported parameter: 'temperature' is not supported with this model. "
        await Self.expectARefusal(provider, Self.badRequest(provider, Self.message(key, left: left, before: before)), key: key, name)
    }

    /// Hyphenated keys holding the word, echoed whole or cut by the cap after it: not refusals (round 4's key among them).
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
