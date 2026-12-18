import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

// Plan row 14 (G9), the Wire decoders: every frame a client (the Windows DLL, a settings window) can send, as the
// engine's server takes it (`WireServer.receive`). A case starts a connection, sometimes says hello and opens and
// focuses a session as the goldens do (so the frames after reach the sessions), sometimes with the settings (§12), then
// sends frames made from the goldens' own client frames, mutated: fields missing, null or of another type, integers out
// of range (ids, sids, serials, `sel` near Int.max or below 0, `deleteBefore`), negative counts, ids and sids that don't
// exist, messages of one type with another's fields, deep nesting, bytes cut, flipped, not UTF-8. The clock moves and
// panel rows are clicked by any number between them. The framing (`WireFrame.Reader`, `WireFrame.body(ofMessage:)`)
// gets the same bytes with any length prefix. Never a trap: the engine answers with an error, or closes the connection.
//
// Each run is in a child process (an exit test): a trap fails the test with the case and its input (WireFuzzKit.swift).

struct WireFuzzTests {
    static let regularCases = 1500

    static let goldens = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("WireGoldens", isDirectory: true)

    /// Each golden's client frames, as sent, in order.
    static let transcripts: [[Data]] = {
        let files = (try? FileManager.default.contentsOfDirectory(at: goldens, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "jsonl" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url in
            guard let transcript = try? WireTranscript(contentsOf: url) else { return nil }
            return transcript.steps.compactMap { step -> Data? in
                if case let .send(value, _) = step { return GoldenReplayer.outgoing(value) }
                return nil
            }
        }
    }()

    static let settingsConfig = (try? String(contentsOf: goldens.appendingPathComponent("fixtures/settings.json"), encoding: .utf8)) ?? "{}"

    static func mutator() -> FuzzMutator {
        let frames = transcripts.flatMap { $0 }
        let keys = ["v", "id", "type", "sid", "focus", "field", "app", "process", "secure", "readOnly", "scopes", "layout", "t",
                    "key", "vk", "scan", "extended", "text", "textIgnoringModifiers", "isDeadKey", "isRepeat", "modifiers", "usage",
                    "ctx", "sel", "before", "selText", "selTruncated", "comp", "rect", "hwnd", "versions", "client", "platform",
                    "arch", "pid", "tid", "capabilities", "re", "serial", "row", "deleteBefore", "op", "ops", "applied", "change",
                    "action", "value", "path", "settingsGet", "settingsSet", "settingsAction", "prompt", "answer", "code"]
        return FuzzMutator(samples: frames, knownKeys: keys)
    }

    enum Step: CustomStringConvertible {
        case frame(Data)
        case directive(String)

        var description: String {
            switch self {
            case let .frame(data): return "frame " + Fuzz.shown(data)
            case let .directive(text): return "directive \(text)"
            }
        }
    }

    struct Case: CustomStringConvertible {
        var trusted: Bool
        var settings: Bool
        var steps: [Step]
        var description: String { "trusted \(trusted) settings \(settings) steps:\n  " + steps.map(\.description).joined(separator: "\n  ") }
    }

    static func makeCase(_ mutator: FuzzMutator, _ g: inout SplitMix64) -> Case {
        var steps: [Step] = []
        if !g.oneIn(4), let golden = transcripts.isEmpty ? nil : g.pick(transcripts) {
            // A golden's start as it is: hello, open, focus and maybe some keys.
            steps += golden.prefix(1 + g.below(min(golden.count, 6))).map { .frame($0) }
        }
        for _ in 0..<(1 + g.below(10)) {
            switch g.below(12) {
            case 0: steps.append(.directive(g.pick(["advance \(g.pick([0, 1, 100, 1000, 30000, 600_000]))", "run tasks", "idle"])))
            case 1: steps.append(.directive("click row \(FuzzValues.integer(&g))"))
            case 2: steps.append(.frame(transcripts.isEmpty ? Data() : g.pick(g.pick(transcripts))))
            default: steps.append(.frame(mutator.document(&g)))
            }
        }
        return Case(trusted: !g.oneIn(5), settings: g.oneIn(4), steps: steps)
    }

    static func run(_ c: Case) {
        let engine = TestEngine()
        if c.settings { _ = engine.server.useTestSettings(config: settingsConfig) }
        guard let id = engine.server.connect(c.trusted ? .trustedClient : WirePeer(integrity: .low)) else { return }
        for step in c.steps {
            guard engine.server.isOpen(id) else { break }
            switch step {
            case let .frame(body): _ = engine.send(body, on: id)
            case let .directive(text):
                engine.server.perform(text, on: id)
                engine.runUntilIdle()
            }
        }
        engine.server.disconnect(id)
        engine.runUntilIdle()
    }

    @Test func theServerNeverTrapsOnAClientsFrames() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "Wire fuzz") {
            Self.serverChild()
        }
        let mutator = Self.mutator()
        Fuzz.report(result, name: "wire", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getpid()) {
            "\(Self.makeCase(mutator, &$0))"
        }
    }

    static func serverChild() {
        let mutator = Self.mutator()
        Fuzz.run("wire", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases), run: getppid()) { g, _, _ in
            Self.run(Self.makeCase(mutator, &g))
        }
    }

    /// Bytes as a transport reads them: a length prefix (any), then a body (a mutated frame, maybe cut or longer).
    static func framed(_ mutator: FuzzMutator, _ g: inout SplitMix64) -> (message: Data, limit: Int) {
        let body = mutator.document(&g)
        let length: UInt32 = g.oneIn(2) ? UInt32(truncatingIfNeeded: body.count) : g.pick([0, 1, 3, 4, UInt32(body.count) + 1, 65536, 65537, 1 << 20, UInt32.max, UInt32(Int32.max)])
        var message = Data([UInt8(length & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length >> 16 & 0xFF), UInt8(length >> 24)]) + body
        if g.oneIn(4) { message = message.prefix(g.below(message.count + 1)) }
        if g.oneIn(8) { message = message.dropFirst(g.below(3)) }  // a slice: its indices don't start at 0
        return (message, g.pick([WireFrame.clientLimit, WireFrame.settingsClientLimit, WireFrame.engineLimit, 0, 4]))
    }

    @Test func theFramingNeverTraps() async {
        let result = await #expect(processExitsWith: .success, observing: [\.standardErrorContent], "WireFrame fuzz") {
            Self.framingChild()
        }
        let mutator = Self.mutator()
        Fuzz.report(result, name: "wireframe", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 10), run: getpid()) {
            let (message, limit) = Self.framed(mutator, &$0)
            return "limit \(limit) message \(Fuzz.shown(message))"
        }
    }

    static func framingChild() {
        let mutator = Self.mutator()
        Fuzz.run("wireframe", seed: Fuzz.seed, count: Fuzz.cases(Self.regularCases * 10), run: getppid()) { g, _, _ in
            let (message, limit) = Self.framed(mutator, &g)
            _ = try? WireFrame.body(ofMessage: message, limit: limit)
            var reader = WireFrame.Reader(limit: limit)
            reader.append(message)
            while let body = try? reader.next() {
                _ = try? WireFrame.check(body)
                _ = WireFrame.isValidUTF8(body)
            }
        }
    }
}
