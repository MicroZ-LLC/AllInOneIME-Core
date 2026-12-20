import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite struct DiagnosticsCutKeyRound5Tests {
    typealias Rig = DiagnosticsTemperatureRetryUnmaskedTests.Rig

    static let eight = "DXK5q7Wm"
    static let seven = R4Key.seven
    static let long = DXKey.long

    static let keys: [(name: String, value: String)] = [("8 characters", eight), ("7 characters", seven), ("57 characters", long)]

    struct Path: Sendable {
        let name: String
        let cap: Int
        let reply: @Sendable (_ key: String, _ offset: Int) -> DXStub.Reply
    }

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
        Path(name: "raw body", cap: 300) { key, offset in
            DXKeyPath.body(401, #"{"detail":"\#(lead(offset - 11) + key). Check the key in Settings."}"#)
        },
        Path(name: "stream error event", cap: 300) { key, offset in
            DXKeyPath.line(#"data: {"type":"error","error":{"type":"authentication_error","message":"\#(message(key, at: offset))"}}"#)
        },
    ]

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

    static func surfaces(_ error: Error) -> [String: [String]] {
        var texts = DXShown.texts(error).mapValues { [$0] }
        for (surface, lines) in DXSurfaces.of(error).surfaces.all { texts[surface] = lines }
        texts["String(describing:)"] = [String(describing: error)]
        return texts
    }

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

    @Test(arguments: cases)
    func aKeyTheCapCutsIsNotShown(_ name: String) async throws {
        let item = try Case(name)
        let rig = Rig(item.provider, replies: [item.reply])
        let (text, error) = await rig.ask(key: item.key)
        #expect(text.isEmpty, "\(name): answered \(text)")
        Self.expectCut(error, key: item.key, name)
    }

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

    @Test(arguments: paths.map(\.name), [Provider.anthropic, .openai])
    func aWholeKeyBeforeTheCapIsMasked(_ path: String, _ provider: Provider) async throws {
        let item = try #require(Self.paths.first { $0.name == path })
        let rig = Rig(provider, replies: [item.reply(Self.eight, item.cap - Self.eight.count - 2)])
        let (_, error) = await rig.ask(key: Self.eight)
        Self.expectCut(error, key: Self.eight, "\(path) / \(provider), the whole key before the cap")
    }

    @Test(arguments: paths.map(\.name), [eight, long])
    func theLowerLevelClientMasksBeforeTheCap(_ path: String, _ key: String) async throws {
        let item = try #require(Self.paths.first { $0.name == path })
        let error = try await DXWire.error(.anthropic, item.reply(key, item.cap - 7), key: key)
        Self.expectCut(error, key: key, "\(path), \(key.count) characters, SSEStream.events masking")
    }
}
