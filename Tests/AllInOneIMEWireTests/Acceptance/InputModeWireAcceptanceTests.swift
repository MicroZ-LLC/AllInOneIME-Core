@testable import AllInOneIMECore
import AllInOneIMETestSupport
@testable import AllInOneIMEWire
import Foundation
import Testing

private final class TaskbarClient {
    private let host = TestHost()
    private let queue = ManualQueue()
    private let pushed = Locked(initialState: [Data]())
    private let server: WireServer
    private let connection: ConnectionID
    private(set) var heard: [[String: String]] = []
    private(set) var frames: [String] = []
    private var nextID: UInt32 = 1
    private var serial: UInt32 = 0
    private var time: UInt64 = 1000

    init(_ capabilities: [String], starting input: Language = .chinese, field: WireField = GoldenWriter.notepad) throws {
        let (queue, pushed) = (queue, pushed)
        let environment = WireEnvironment(
            host: host, clock: AllInOneIMEWire.ManualClock(), makeQueue: { _ in queue },
            makeComposer: { _, _ in
                let composer = Composer(engine: FakeEngine())
                composer.inputLanguages = [.chinese, .english]
                composer.setInputMode(input)
                return composer
            })
        server = WireServer(environment: environment)
        server.push = { _, body in pushed.withLock { $0.append(body) } }
        host.holdsToTranslate = false
        connection = try #require(server.connect(.trustedClient))
        try send(.hello(Hello(client: "test", capabilities: capabilities)))
        try send(.open(sid: 1, field: field))
        try focus()
    }

    func session() throws -> ComposerSession {
        try send(.caret(sid: 1, rect: [0, 0, 1, 20], hwnd: nil, exact: true))
        return try #require(host.sessions[1])
    }

    func focus(_ field: WireField? = nil) throws {
        if field == nil { serial += 1 }
        try send(.focus(sid: 1, focus: serial, field: field))
    }

    func send(_ message: ClientMessage) throws {
        defer { nextID += 1 }
        let sent = try WireJSON.encode(ClientFrame(id: nextID, message))
        let answers = server.receive(sent, on: connection)
        queue.drain()
        try hear(answers + pushes())
    }

    func type(_ text: String) throws {
        for character in text {
            let key = try #require(GoldenWriter.usKey(character))
            try press(WireKey(vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character)))
        }
    }

    func press(_ key: WireKey) throws {
        time += 100
        try send(.keyDown(KeyFrame(sid: 1, t: time, key: key)))
    }

    func tapShift() throws {
        time += 1000
        try press(WireKey(vk: 0x10, scan: 0x2A, modifiers: [.shift, .leftShift]))
        time += 80
        try send(.keyUp(KeyFrame(sid: 1, t: time, key: WireKey(vk: 0x10, scan: 0x2A))))
    }

    func change(to input: Language) throws {
        try session().feed {
            $0.setInputMode(input)
            return []
        }
        queue.drain()
        try hear(pushes())
    }

    func inputs() -> [String] {
        defer { heard = [] }
        return heard.map { $0["input"] ?? "none" }
    }

    private func pushes() -> [Data] {
        pushed.withLock { bodies in
            defer { bodies = [] }
            return bodies
        }
    }

    private func hear(_ bodies: [Data]) throws {
        for body in bodies {
            frames.append(String(decoding: body, as: UTF8.self))
            let frame = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
            for output in frame["outputs"] as? [[String: Any]] ?? [] where output["op"] as? String == "inputMode" {
                heard.append(output.compactMapValues { $0 as? String })
            }
        }
    }
}

struct InputModeWireAcceptanceTests {
    private static let asks = ["allowForeground", "inputMode"]

    private static var password: WireField {
        var field = GoldenWriter.notepad
        (field.secure, field.scopes) = (true, [31])
        return field
    }

    @Test func theFieldTakingTheFocusIsToldItsInputInTheDocumentedForm() throws {
        let client = try TaskbarClient(Self.asks)
        #expect(client.heard == [["op": "inputMode", "input": "zh"]])
    }

    @Test(arguments: [(Language.english, "en"), (.french, "fr"), (.korean, "ko"), (.chinese, "zh")])
    func eachInputHasItsName(_ input: Language, _ name: String) throws {
        #expect(try TaskbarClient(Self.asks, starting: input).inputs() == [name])
    }

    @Test func aTapOfShiftTellsTheNewInputOnce() throws {
        let client = try TaskbarClient(Self.asks)
        _ = client.inputs()
        try client.tapShift()
        #expect(client.inputs() == ["en"])
        try client.type("plain words")
        #expect(client.inputs().isEmpty, "typing changes no input")
        try client.tapShift()
        #expect(client.inputs() == ["zh"])
    }

    @Test func eachFocusIsToldAgainWithTheInputAsItIsThen() throws {
        let client = try TaskbarClient(Self.asks)
        _ = client.inputs()
        try client.send(.blur(sid: 1))
        #expect(client.inputs().isEmpty)
        try client.focus()
        #expect(client.inputs() == ["zh"])
        try client.send(.blur(sid: 1))
        try client.change(to: .english)
        #expect(client.inputs().isEmpty, "a field that was left is told nothing")
        try client.focus()
        #expect(client.inputs() == ["en"])
    }

    @Test func aChangeThatNoKeyMadeIsTold() throws {
        let client = try TaskbarClient(Self.asks)
        _ = client.inputs()
        try client.change(to: .english)
        #expect(client.inputs() == ["en"])
        try client.change(to: .english)
        #expect(client.inputs().isEmpty)
    }

    @Test(arguments: [[], ["allowForeground"], ["inputmode", "settings"]])
    func aClientThatDidNotAnnounceItNeverGetsIt(_ capabilities: [String]) throws {
        let client = try TaskbarClient(capabilities)
        try client.tapShift()
        try client.change(to: .chinese)
        try client.send(.blur(sid: 1))
        try client.focus()
        try client.type("hi")
        #expect(!client.frames.contains { $0.contains("inputMode") }, "\(client.frames)")
    }

    @Test func aPasswordFieldIsToldNothing() throws {
        let client = try TaskbarClient(Self.asks, field: Self.password)
        try client.tapShift()
        try client.change(to: .english)
        #expect(client.inputs().isEmpty)
    }

    @Test func aFieldThatTurnsIntoAPasswordFieldIsToldNothingMore() throws {
        let client = try TaskbarClient(Self.asks)
        _ = client.inputs()
        try client.focus(Self.password)
        try client.tapShift()
        try client.change(to: .english)
        #expect(client.inputs().isEmpty)
    }

    @Test func tellingTheInputPutsNoTextIn() throws {
        let client = try TaskbarClient(Self.asks)
        try client.tapShift()
        #expect(!client.frames.contains { $0.contains("\"commit\"") || $0.contains("\"composition\"") }, "\(client.frames)")
    }
}
