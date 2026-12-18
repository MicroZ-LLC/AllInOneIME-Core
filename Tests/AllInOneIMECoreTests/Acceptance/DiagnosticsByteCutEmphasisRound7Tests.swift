import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 7 (fix round): the independent review of Core #15 at 4f7447f, two regressions of
// round 6's fix (7fc84cd, which masks after the parsers). Written by the test author, an agent separate from the
// implementer.
//
// - "The raw HTTP preview can expose the start of an API key" (`HTTPProviders.swift:213`, the same at
//   `BedrockClient.swift:358`): `ChatClient` reads an error unmasked (`masking: false`), and the raw-body fallback keeps
//   the first 500 BYTES of the body before `CredentialMask` sees it. Before an echoed key, multi-byte text (Chinese: 3
//   bytes a character) fills those bytes with fewer than 300 characters: the byte cut leaves 4 or more of the key's
//   characters, fewer than the mask needs (8, or a shorter key whole), and the 300-character cap that runs after the mask
//   doesn't reach them. The review's case: 165 copies of "界" (495 bytes), then an 8-character key: 5 of it shown.
// - "Markdown emphasis prevents temperature retries" (`TemperatureSupport.swift:169`): a word is a run of ASCII letters,
//   digits and `_`, so `Unsupported parameter: _temperature_` (HTTP 400) names "_temperature_", not the temperature: the
//   request fails instead of going again without it.
//
// Decided: what is shown or logged of an error whose body has no message the client reads (plain text, or JSON without
// one) never holds a prefix of 4 characters or more of the request's key (Bedrock: its access key ID), wherever the
// body's bytes put it; masked, not dropped ("***" where it was). A validation error that names the temperature or top_p
// in underscore emphasis (`_x_`, `__x__`, `**_x_**`) is a refusal: asked again without it, and remembered. A key that
// holds such a word, echoed, still is not (rounds 5 and 6 keep running for the keys they tested).
//
// Controls (pass today): the whole key inside the bytes read, the lower-level client that masks the whole body, the
// emphasis that splits as words today (`*x*`, `**x**`, backticks), and echoed keys holding `_temperature_`.

@Suite struct DiagnosticsByteCutKeyRound7Tests {
    typealias R5 = DiagnosticsCutKeyRound5Tests
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    /// The bytes of a body the raw fallback keeps (`String(decoding: body.prefix(500), …)`).
    static let bytesKept = 500

    static let keys: [(name: String, value: String)] = [
        ("7 characters", R5.seven), ("8 characters", R5.eight), ("57 characters", R5.long),
    ]

    /// A multi-byte character the text before the key is written in, by name.
    static let leads: [(name: String, character: Character)] = [("界 (3 bytes)", "界"), ("🔑 (4 bytes)", "🔑")]

    /// The body's shape: no message a client reads in either.
    enum Shape: String, CaseIterable, Sendable {
        case plain = "plain text"
        case detail = "JSON detail"
    }

    /// A body in `shape`: `character` repeated, then "Incorrect API key provided: " and `key` starting `left` bytes before
    /// the bytes kept (ASCII dots make the bytes come out even), then the rest of the sentence.
    static func body(_ key: String, left: Int, character: Character, shape: Shape) -> (text: String, beforeKey: Int) {
        let (opening, closing) = shape == .detail ? (#"{"detail":""#, #""}"#) : ("", "")
        let (start, said) = ("Error: ", " Incorrect API key provided: ")
        let width = String(character).utf8.count
        let room = bytesKept - left - opening.utf8.count - start.utf8.count - said.utf8.count
        let before = opening + start + String(repeating: ".", count: room % width)
            + String(repeating: character, count: room / width) + said
        return (before + key + ". Check the key in Settings." + closing, before.utf8.count)
    }

    static func reply(_ status: Int, _ text: String, shape: Shape) -> DXStub.Reply {
        DXStub.Reply(status: status, headers: ["Content-Type": shape == .detail ? "application/json" : "text/plain; charset=utf-8"],
                     chunks: [Data(text.utf8)])
    }

    /// "lead / shape / provider / key / left" for every lead, shape and provider, `lefts` of each key's characters before
    /// the bytes kept.
    static func cases(_ lefts: (String) -> [Int]) -> [String] {
        leads.flatMap { lead in
            Shape.allCases.flatMap { shape in
                [Provider.anthropic, .openai].flatMap { provider in
                    keys.flatMap { key in
                        lefts(key.value).map { "\(lead.name) / \(shape.rawValue) / \(provider.rawValue) / \(key.name) / \($0) left" }
                    }
                }
            }
        }
    }

    struct Case {
        let character: Character
        let shape: Shape
        let provider: Provider
        let key: String
        let left: Int

        init(_ name: String) throws {
            let parts = name.components(separatedBy: " / ")
            character = try #require(DiagnosticsByteCutKeyRound7Tests.leads.first { $0.name == parts[0] }).character
            shape = try #require(Shape(rawValue: parts[1]))
            provider = try #require(Provider(rawValue: parts[2]))
            key = try #require(DiagnosticsByteCutKeyRound7Tests.keys.first { $0.name == parts[3] }).value
            left = try #require(Int(parts[4].prefix { $0.isNumber }))
        }
    }

    /// One request through `ChatClient` (temperature 0.7; a 401 is no temperature refusal): no prefix of 4 or more of the
    /// key shown or logged, "***" where it was.
    static func expectNoStart(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let item = try Case(name)
        let (text, beforeKey) = body(item.key, left: item.left, character: item.character, shape: item.shape)
        #expect(beforeKey == bytesKept - item.left, "\(name): the key starts at byte \(beforeKey)", sourceLocation: sourceLocation)
        let rig = Rig(item.provider, replies: [reply(401, text, shape: item.shape)])
        let (answer, error) = await rig.ask(key: item.key)
        #expect(answer.isEmpty, "\(name): answered \(answer)", sourceLocation: sourceLocation)
        R5.expectCut(error, key: item.key, name, sourceLocation: sourceLocation)
    }

    // MARK: - The byte cut leaves the start of the key (fail today)

    /// The review's case exactly: 165 × "界" (495 bytes), then the 8-character key; the byte cut leaves 5 of it.
    @Test(arguments: [Provider.anthropic, .openai])
    func theReviewsCaseShowsNoStartOfTheKey(_ provider: Provider) async throws {
        let text = String(repeating: "界", count: 165) + R5.eight + " is not a valid key."
        let rig = Rig(provider, replies: [Self.reply(401, text, shape: .plain)])
        let (answer, error) = await rig.ask(key: R5.eight)
        #expect(answer.isEmpty)
        R5.expectCut(error, key: R5.eight, "\(provider), 165 × 界 then the 8-character key")
    }

    /// The characters of a key the byte cut leaves that no mask finds: 4 up to 7 (fewer than `CredentialMask.least`), short
    /// of the whole key.
    static func unmaskable(_ key: String) -> [Int] { Array(4...min(7, key.count - 1)) }

    /// Multi-byte text before the key, the byte cut leaving 4 to 7 of its characters, every key length.
    @Test(arguments: cases(unmaskable))
    func aKeyTheByteCutSplitsIsNotShown(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    /// Bedrock's raw fallback (`BedrockClient.httpError`) the same way, its access key ID (20 characters) echoed.
    @Test(arguments: leads.map(\.name), Shape.allCases)
    func bedrocksAccessKeyIDTheByteCutSplitsIsNotShown(_ lead: String, _ shape: Shape) async throws {
        try await Self.expectBedrockNoStart(lead, shape, lefts: Self.unmaskable(DXCredential.aws.accessKeyId))
    }

    static func expectBedrockNoStart(_ lead: String, _ shape: Shape, lefts: [Int],
                                     sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let character = try #require(Self.leads.first { $0.name == lead }).character
        let accessKeyID = DXCredential.aws.accessKeyId
        for left in lefts {
            let (text, _) = Self.body(accessKeyID, left: left, character: character, shape: shape)
            let rig = Rig(.bedrock, model: "us.anthropic.claude-dxs-v1:0", replies: [Self.reply(403, text, shape: shape),
                                                                                    Self.reply(403, text, shape: shape)])
            let (answer, error) = await rig.ask(key: "")
            #expect(answer.isEmpty, sourceLocation: sourceLocation)
            R5.expectCut(error, key: accessKeyID, "bedrock / \(lead) / \(shape.rawValue) / \(left) left",
                         sourceLocation: sourceLocation)
        }
    }

    // MARK: - Controls (pass today)

    /// The whole key inside the bytes kept: masked, every lead, shape, provider and key.
    @Test(arguments: cases { [$0.count + 2] })
    func aWholeKeyInsideTheBytesKeptIsMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    /// 8 or more of a longer key left by the byte cut: its runs of 8 are masked (57 characters; Bedrock's 20).
    @Test(arguments: cases { $0.count > 8 ? Array(8..<$0.count) : [] })
    func eightOrMoreLeftByTheByteCutAreMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    @Test(arguments: leads.map(\.name), Shape.allCases)
    func eightOrMoreOfBedrocksAccessKeyIDLeftAreMasked(_ lead: String, _ shape: Shape) async throws {
        try await Self.expectBedrockNoStart(lead, shape, lefts: Array(8..<DXCredential.aws.accessKeyId.count))
    }

    /// The lower-level client (`SSEStream.events`, `masking: true`) masks the whole body before the fallback cuts it.
    @Test(arguments: Shape.allCases, [R5.eight, R5.long])
    func theLowerLevelClientMasksTheWholeBody(_ shape: Shape, _ key: String) async throws {
        let (text, _) = Self.body(key, left: 5, character: "界", shape: shape)
        let error = try await DXWire.error(.anthropic, Self.reply(401, text, shape: shape), key: key)
        R5.expectCut(error, key: key, "\(shape.rawValue), \(key.count) characters, SSEStream.events masking")
    }
}

@Suite struct DiagnosticsEmphasisTemperatureRound7Tests {
    typealias R6 = DiagnosticsTemperatureWordRound6Tests

    /// HTTP 400 naming the parameter in underscore emphasis: no word "temperature" or "top_p" today.
    static let underscored = [
        "Unsupported parameter: _temperature_ is not supported with this model.",
        "Unsupported parameter: __temperature__ is not supported with this model.",
        "Unsupported parameter: **_temperature_** is not supported with this model.",
        "Unsupported parameter: _top_p_ cannot be set for this model.",
        "Unsupported parameter: __top_p__ cannot be set for this model.",
        "Unsupported parameter: _top-p_ cannot be set for this model.",
    ]

    /// The emphasis that splits into words today.
    static let starred = [
        "Unsupported parameter: *temperature* is not supported with this model.",
        "Unsupported parameter: **temperature** is not supported with this model.",
        "Unsupported parameter: `temperature` is not supported with this model.",
        "Unsupported parameter: *top_p* cannot be set for this model.",
    ]

    // MARK: - Underscore emphasis (fail today)

    /// HTTP 400 naming the parameter in underscore emphasis: asked again without the temperature, and remembered.
    @Test(arguments: [Provider.openai, .anthropic], underscored)
    func underscoreEmphasisIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await R6.expectARefusal(provider, R6.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    /// The same as an error event in an OpenAI-compatible stream: asked again without the temperature, streamed.
    @Test func underscoreEmphasisInTheStreamIsATemperatureRefusal() async {
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(Self.underscored[0])"}}"#)
        let rig = R6.Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: DXKey.long)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
        #expect(rig.remembered)
    }

    /// Bedrock's ValidationException in underscore emphasis: asked again without the temperature.
    @Test func bedrockUnderscoreEmphasisIsATemperatureRefusal() async throws {
        let refusal = TemperatureRetryTests.bedrockRefusal("The model does not support _temperature_ with this request.")
        let rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig(.bedrock, model: "us.deepseek.r1-v1:0",
                                                                replies: [refusal, try TemperatureRetryTests.bedrockAnswer()])
        let (text, error) = await rig.ask(key: "")
        #expect(error == nil && text.contains("under the weather"), "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    // MARK: - Controls (pass today)

    /// Star and backtick emphasis: asked again without the temperature, and remembered.
    @Test(arguments: [Provider.openai, .anthropic], starred)
    func starAndBacktickEmphasisIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await R6.expectARefusal(provider, R6.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    /// Keys holding the word between underscores, and how many characters of each end that underscored word.
    static let keys: [(key: String, wordEnd: Int)] = [
        ("sk._temperature_.proxy", 16), ("sk-_temperature_-0042", 16), ("sk/__top_p__/proxy", 12),
    ]

    /// An HTTP 400 echoing such a key, whole, or cut by the 300-character cap inside or just after the underscored word:
    /// not a refusal (one request, nothing remembered).
    @Test(arguments: [Provider.openai, .anthropic], keys.flatMap { item in
        [item.key.count, item.wordEnd, item.wordEnd - 1].map { "\(item.key) / \($0) left" }
    })
    func anEchoedKeyHoldingAnUnderscoredWordIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try R6.parse(name)
        await R6.expectNotARefusal(provider, R6.badRequest(provider, R6.message(key, left: left)), key: key, name)
    }

    /// The same echo as an error event in an OpenAI-compatible stream: not asked again without the temperature.
    @Test(arguments: keys.map(\.key))
    func anEchoedKeyHoldingAnUnderscoredWordInTheStreamIsNotATemperatureRefusal(_ key: String) async {
        let message = R6.message(key, left: key.count)
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(message)"}}"#)
        let rig = R6.Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        _ = await rig.ask(key: key)
        #expect(!rig.sent.contains { $0.hasPrefix("none") }, "\(key): asked again without the temperature: \(rig.sent)")
        #expect(!rig.remembered, "\(key): the model is remembered as refusing the temperature")
    }
}
