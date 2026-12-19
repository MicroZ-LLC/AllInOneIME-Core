import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 6 of the 0.7.9 quality plan, round 5 (fix round): the independent review of Core #15 at 0259fd7, its first 🛑
// ("Truncating before masking can expose most of a short API key", `Provider.swift:238`). Written by the test author, an
// agent separate from the implementer.
//
// `ChatClient.stream` sends the Claude API's and OpenAI-compatible requests with `masking: false` (the error as the server
// said it, for `TemperatureSupport` and `StreamingSupport` to decide on) and masks only the error it hands out
// (`CredentialMask.hiding(_:)` a stream). By then the parser has already capped the text (`BedrockClient.capped`: a
// message or a raw body at 300 characters, a type at 100). A key the server echoes so that it starts 4 to 7 characters
// before the cap is cut: what is left of it is shorter than `CredentialMask.least` (8) and is not the whole key, so
// nothing masks it, and the notice (and anything that logs its description) shows the first 4 to 7 characters of the key.
//
// Decided: what is shown or logged of the error never holds a prefix of 4 characters or more of the configured key, on any
// path a cap cuts (an error's message, its type, a raw body shown as it came, an error event in the stream), for a key of
// any length; masked, not dropped ("***" where it was). The retry decisions still read the error as the server said it
// (DiagnosticsDecidedUnmaskedTests, DiagnosticsTemperatureRetryUnmaskedTests keep passing).
//
// The controls pass today: the same answer with the whole key before the cap (masked), and the lower-level client
// (`SSEStream.events` with `masking: true`, which masks the raw body before the cap) at the same boundary.

@Suite struct DiagnosticsCutKeyRound5Tests {
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    /// The review's key: exactly `CredentialMask.least` characters.
    static let eight = "DXK5q7Wm"
    /// Shorter than `least` (a local server's or a proxy's key): masked only where it is whole.
    static let seven = R4Key.seven
    /// A long key: masked by its runs of 8, of which a cut leaves none.
    static let long = DXKey.long

    static let keys: [(name: String, value: String)] = [("8 characters", eight), ("7 characters", seven), ("57 characters", long)]

    /// Where the parser caps the text the key is echoed in, and the answer that echoes it there.
    struct Path: Sendable {
        let name: String
        /// The cap (`BedrockClient.capped`): 300 for a message or a raw body, 100 for a type.
        let cap: Int
        /// The answer with `key` starting at character `offset` of the capped text.
        let reply: @Sendable (_ key: String, _ offset: Int) -> DXStub.Reply
    }

    /// Text of `length` characters that holds no prefix of any key here, then "Incorrect API key provided: " where it ends.
    static func lead(_ length: Int) -> String {
        let said = "Incorrect API key provided: "
        let filler = String(repeating: "Please check the account settings and try again. ", count: 8)
        return String(filler.prefix(length - said.count)) + said
    }

    static func message(_ key: String, at offset: Int) -> String { lead(offset) + key + ". Check the key in Settings." }

    static let paths: [Path] = [
        Path(name: "http message", cap: 300) { key, offset in
            DXKeyPath.body(401, #"{"type":"error","error":{"type":"authentication_error","message":"\#(message(key, at: offset))"}}"#)
        },
        Path(name: "http type", cap: 100) { key, offset in
            let type = String(String(repeating: "authentication_error_", count: 6).prefix(offset)) + key + "_refused"
            return DXKeyPath.body(401, #"{"error":{"type":"\#(type)","message":"Invalid API key."}}"#)
        },
        // No message where the client reads one: the raw body, capped, shown as it came (`{"detail":"` is 11 characters).
        Path(name: "raw body", cap: 300) { key, offset in
            DXKeyPath.body(401, #"{"detail":"\#(lead(offset - 11) + key). Check the key in Settings."}"#)
        },
        Path(name: "stream error event", cap: 300) { key, offset in
            DXKeyPath.line(#"data: {"type":"error","error":{"type":"authentication_error","message":"\#(message(key, at: offset))"}}"#)
        },
    ]

    /// Every path, provider and key, the key starting so that 4 to 7 of its characters (fewer than its length) are left
    /// before the cap.
    static var cases: [String] {
        paths.flatMap { path in
            [Provider.anthropic, .openai].flatMap { provider in
                keys.flatMap { key in
                    (4...min(7, key.value.count - 1)).map { "\(path.name) / \(provider.rawValue) / \(key.name) / \($0) left" }
                }
            }
        }
    }

    struct Case {
        let path: Path
        let provider: Provider
        let key: String
        let left: Int

        init(_ name: String) throws {
            let parts = name.components(separatedBy: " / ")
            path = try #require(DiagnosticsCutKeyRound5Tests.paths.first { $0.name == parts[0] })
            provider = try #require(Provider(rawValue: parts[1]))
            key = try #require(DiagnosticsCutKeyRound5Tests.keys.first { $0.name == parts[2] }).value
            left = try #require(Int(parts[3].prefix { $0.isNumber }))
        }

        var reply: DXStub.Reply { path.reply(key, path.cap - left) }
    }

    /// Each text where the error is shown (`DXShown.texts`) or logged (its kind on every diagnostics surface, `DXSurfaces`,
    /// and its description, which the session logs as private), by where.
    static func surfaces(_ error: Error) -> [String: [String]] {
        var texts = DXShown.texts(error).mapValues { [$0] }
        for (surface, lines) in DXSurfaces.of(error).surfaces.all { texts[surface] = lines }
        texts["String(describing:)"] = [String(describing: error)]
        return texts
    }

    /// The longest prefix of `key` (4 characters or more) in any reading of `texts` (`R4Key.readings`), with where.
    static func prefixes(of key: String, in texts: [String: [String]]) -> [String] {
        var hits: [String] = []
        for (surface, lines) in texts.sorted(by: { $0.key < $1.key }) {
            for line in lines {
                let readings = R4Key.readings(line)
                let found = stride(from: key.count, through: 4, by: -1).map { String(key.prefix($0)) }
                    .first { prefix in readings.contains { $0.contains(prefix) } }
                if let found { hits.append("\"\(found)\" (\(found.count) of \(key.count)) in \(surface): …\(line.suffix(60))") }
            }
        }
        return hits
    }

    /// No prefix of `key` of 4 characters or more where `error` is shown or logged; "***" where it was in what is shown.
    static func expectCut(_ error: Error?, key: String, _ name: String, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let error else {
            Issue.record("\(name): no error", sourceLocation: sourceLocation)
            return
        }
        let hits = prefixes(of: key, in: surfaces(error))
        #expect(hits.isEmpty, "\(name): a prefix of the key is left after the cap: \(hits)", sourceLocation: sourceLocation)
        for (surface, text) in DXShown.texts(error).sorted(by: { $0.key < $1.key }) where !text.contains("***") {
            Issue.record("\(name): no \"***\" where the key was in \(surface): …\(text.suffix(80))", sourceLocation: sourceLocation)
        }
    }

    // MARK: - Through ChatClient, as every caller sends a request

    /// The review's case and its neighbours: the key cut by the cap, 4 to 7 of its characters left. The request has the
    /// provider's temperature (0.7), as `Rig` sets it; a 401 is not a temperature refusal, so one request.
    @Test(arguments: cases)
    func aKeyTheCapCutsIsNotShown(_ name: String) async throws {
        let item = try Case(name)
        let rig = Rig(item.provider, replies: [item.reply])
        let (text, error) = await rig.ask(key: item.key)
        #expect(text.isEmpty, "\(name): answered \(text)")
        Self.expectCut(error, key: item.key, name)
    }

    /// The same without a temperature (`ChatClient.stream` masks there too, without `TemperatureSupport` around it).
    @Test(arguments: [Provider.anthropic, .openai])
    func aKeyTheCapCutsIsNotShownWithoutATemperature(_ provider: Provider) async throws {
        let item = try Case("http message / \(provider.rawValue) / 8 characters / 7 left")
        let rig = Rig(provider, replies: [item.reply])
        let (host, stub) = (rig.host, rig.stub)
        var config = rig.config
        if provider == .anthropic { config.anthropic.temperature = nil } else { config.openai.temperature = nil }
        let client = ChatClient(bedrock: BedrockClient(session: stub.session()))
        var error: Error?
        do {
            for try await _ in client.stream(TemperatureRetryTests.body(temperature: nil), config: config,
                                             loadCredentials: { _ in AWSSharedConfig.Resolved(credentials: DXCredential.aws, region: nil) },
                                             loadKey: { _, _ in item.key }) {}
        } catch let thrown {
            error = thrown
        }
        #expect(stub.requests(host).count == 1)
        Self.expectCut(error, key: item.key, "\(provider) without a temperature")
    }

    // MARK: - Controls (pass today)

    /// The whole key before the cap: masked as before, every path.
    @Test(arguments: paths.map(\.name), [Provider.anthropic, .openai])
    func aWholeKeyBeforeTheCapIsMasked(_ path: String, _ provider: Provider) async throws {
        let item = try #require(Self.paths.first { $0.name == path })
        let rig = Rig(provider, replies: [item.reply(Self.eight, item.cap - Self.eight.count - 2)])
        let (_, error) = await rig.ask(key: Self.eight)
        Self.expectCut(error, key: Self.eight, "\(path) / \(provider), the whole key before the cap")
    }

    /// The lower-level client masks the raw body before the cap (`SSEStream.events`, `masking: true`): the same boundary
    /// is not shown there. Only `ChatClient`'s path (`masking: false`, masked after the cap) shows it.
    @Test(arguments: paths.map(\.name), [eight, long])
    func theLowerLevelClientMasksBeforeTheCap(_ path: String, _ key: String) async throws {
        let item = try #require(Self.paths.first { $0.name == path })
        let error = try await DXWire.error(.anthropic, item.reply(key, item.cap - 7), key: key)
        Self.expectCut(error, key: key, "\(path), \(key.count) characters, SSEStream.events masking")
    }
}
