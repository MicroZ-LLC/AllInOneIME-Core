import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct DiagnosticsByteCutKeyRound7Tests {
    typealias R5 = DiagnosticsCutKeyRound5Tests
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    static let bytesKept = 500

    static let keys: [(name: String, value: String)] = [
        ("7 characters", R5.seven), ("8 characters", R5.eight), ("57 characters", R5.long),
    ]

    static let leads: [(name: String, character: Character)] = [("界 (3 bytes)", "界"), ("🔑 (4 bytes)", "🔑")]

    enum Shape: String, CaseIterable, Sendable {
        case plain = "plain text"
        case detail = "JSON detail"
    }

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

    static func expectNoStart(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let item = try Case(name)
        let (text, beforeKey) = body(item.key, left: item.left, character: item.character, shape: item.shape)
        #expect(beforeKey == bytesKept - item.left, "\(name): the key starts at byte \(beforeKey)", sourceLocation: sourceLocation)
        let rig = Rig(item.provider, replies: [reply(401, text, shape: item.shape)])
        let (answer, error) = await rig.ask(key: item.key)
        #expect(answer.isEmpty, "\(name): answered \(answer)", sourceLocation: sourceLocation)
        R5.expectCut(error, key: item.key, name, sourceLocation: sourceLocation)
    }

    @Test(arguments: [Provider.anthropic, .openai])
    func theReviewsCaseShowsNoStartOfTheKey(_ provider: Provider) async throws {
        let text = String(repeating: "界", count: 165) + R5.eight + " is not a valid key."
        let rig = Rig(provider, replies: [Self.reply(401, text, shape: .plain)])
        let (answer, error) = await rig.ask(key: R5.eight)
        #expect(answer.isEmpty)
        R5.expectCut(error, key: R5.eight, "\(provider), 165 × 界 then the 8-character key")
    }

    static func unmaskable(_ key: String) -> [Int] { Array(4...min(7, key.count - 1)) }

    @Test(arguments: cases(unmaskable))
    func aKeyTheByteCutSplitsIsNotShown(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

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

    @Test(arguments: cases { [$0.count + 2] })
    func aWholeKeyInsideTheBytesKeptIsMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    @Test(arguments: cases { $0.count > 8 ? Array(8..<$0.count) : [] })
    func eightOrMoreLeftByTheByteCutAreMasked(_ name: String) async throws {
        try await Self.expectNoStart(name)
    }

    @Test(arguments: leads.map(\.name), Shape.allCases)
    func eightOrMoreOfBedrocksAccessKeyIDLeftAreMasked(_ lead: String, _ shape: Shape) async throws {
        try await Self.expectBedrockNoStart(lead, shape, lefts: Array(8..<DXCredential.aws.accessKeyId.count))
    }

    @Test(arguments: Shape.allCases, [R5.eight, R5.long])
    func theLowerLevelClientMasksTheWholeBody(_ shape: Shape, _ key: String) async throws {
        let (text, _) = Self.body(key, left: 5, character: "界", shape: shape)
        let error = try await DXWire.error(.anthropic, Self.reply(401, text, shape: shape), key: key)
        R5.expectCut(error, key: key, "\(shape.rawValue), \(key.count) characters, SSEStream.events masking")
    }
}

@Suite struct DiagnosticsEmphasisTemperatureRound7Tests {
    typealias R6 = DiagnosticsTemperatureWordRound6Tests

    static let underscored = [
        "Unsupported parameter: _temperature_ is not supported with this model.",
        "Unsupported parameter: __temperature__ is not supported with this model.",
        "Unsupported parameter: **_temperature_** is not supported with this model.",
        "Unsupported parameter: _top_p_ cannot be set for this model.",
        "Unsupported parameter: __top_p__ cannot be set for this model.",
        "Unsupported parameter: _top-p_ cannot be set for this model.",
    ]

    static let starred = [
        "Unsupported parameter: *temperature* is not supported with this model.",
        "Unsupported parameter: **temperature** is not supported with this model.",
        "Unsupported parameter: `temperature` is not supported with this model.",
        "Unsupported parameter: *top_p* cannot be set for this model.",
    ]

    @Test(arguments: [Provider.openai, .anthropic], underscored)
    func underscoreEmphasisIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await R6.expectARefusal(provider, R6.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    @Test func underscoreEmphasisInTheStreamIsATemperatureRefusal() async {
        let event = DXKeyPath.line(#"data: {"error":{"type":"invalid_request_error","message":"\#(Self.underscored[0])"}}"#)
        let rig = R6.Rig(.openai, replies: [event, TemperatureRetryTests.openAIAnswer])
        defer { rig.cleanUp() }
        let (text, error) = await rig.ask(key: DXKey.long)
        #expect(error == nil && text == "OK", "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
        #expect(rig.remembered)
    }

    @Test func bedrockUnderscoreEmphasisIsATemperatureRefusal() async throws {
        let refusal = TemperatureRetryTests.bedrockRefusal("The model does not support _temperature_ with this request.")
        let rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig(.bedrock, model: "us.deepseek.r1-v1:0",
                                                                replies: [refusal, try TemperatureRetryTests.bedrockAnswer()])
        let (text, error) = await rig.ask(key: "")
        #expect(error == nil && text.contains("under the weather"), "not asked again: \(error.map { DXShown.describe($0, in: "en") } ?? text)")
        #expect(rig.sent == ["0.7", "none"])
    }

    @Test(arguments: [Provider.openai, .anthropic], starred)
    func starAndBacktickEmphasisIsATemperatureRefusal(_ provider: Provider, _ message: String) async {
        await R6.expectARefusal(provider, R6.badRequest(provider, message, code: "unsupported_parameter"), key: DXKey.long, message)
    }

    static let keys: [(key: String, wordEnd: Int)] = [
        ("sk._temperature_.proxy", 16), ("sk-_temperature_-0042", 16), ("sk/__top_p__/proxy", 12),
    ]

    @Test(arguments: [Provider.openai, .anthropic], keys.flatMap { item in
        [item.key.count, item.wordEnd, item.wordEnd - 1].map { "\(item.key) / \($0) left" }
    })
    func anEchoedKeyHoldingAnUnderscoredWordIsNotATemperatureRefusal(_ provider: Provider, _ name: String) async throws {
        let (key, left) = try R6.parse(name)
        await R6.expectNotARefusal(provider, R6.badRequest(provider, R6.message(key, left: left)), key: key, name)
    }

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
