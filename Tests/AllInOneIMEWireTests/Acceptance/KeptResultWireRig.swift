@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

final class KeptTimers: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [(seconds: TimeInterval, work: @Sendable () -> Void)] = []

    func add(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { lock.withLock { waiting.append((seconds, work)) } }

    func take() -> [@Sendable () -> Void] { taken().map(\.work) }

    func fire() -> [TimeInterval] {
        let due = taken()
        due.forEach { $0.work() }
        return due.map(\.seconds)
    }

    private func taken() -> [(seconds: TimeInterval, work: @Sendable () -> Void)] {
        lock.withLock {
            defer { waiting = [] }
            return waiting
        }
    }
}

final class KeptWireHost: WireHost, @unchecked Sendable {
    let timers = KeptTimers()
    let keptResults: KeptResultStore?
    let clock = ManualClock()
    let versions = ["First version.", "Second version.", "Third version."]
    private(set) var requests = 0
    private(set) var focused: ComposerSession?

    init() {
        let timers = timers
        keptResults = KeptResultStore(schedule: { timers.add($0, $1) })
    }

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices()
        if let keptResults { services.keptResults = keptResults }
        return services
    }

    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
        switch effect {
        case let .startConversion(_, id), let .startCommand(_, _, id):
            requests += 1
            let answer = "```drafts\n" + versions.joined(separator: "\n---\n") + "\n```"
            let result = ConversionResult(versions: [CandidateLine(answer)])
            session.feed { $0.receive(result, isFinal: true, id: id) }
            return true
        default: return false
        }
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {}

    func panel(shown: Bool, in session: ComposerSession) {}
    func sessionFocused(_ session: ComposerSession) { focused = session }
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { _ = clock.after(seconds, work) }
}

final class KeptWirePC {
    let host = KeptWireHost()
    let server: WireServer
    private let queue = ManualQueue()

    init() {
        let queue = queue
        server = WireServer(environment: WireEnvironment(host: host, clock: host.clock, makeQueue: { _ in queue }))
    }

    func thread(pid: UInt32 = 7) throws -> KeptWireThread {
        try KeptWireThread(self, connection: #require(server.connect(WirePeer(pid: pid, integrity: .medium))))
    }

    func click(row: Int) throws {
        try #require(host.focused).told(.pick(row), from: .click)
        queue.drain()
    }

    func receive(_ frame: ClientFrame, on connection: ConnectionID) throws -> [EngineMessage] {
        let answers = server.receive(try WireJSON.encode(frame), on: connection)
        queue.drain()
        return try answers.map { try WireJSON.decode(EngineFrame.self, from: $0).message }
    }
}

final class KeptWireThread {
    private let pc: KeptWirePC
    private let connection: ConnectionID
    private var nextID: UInt32 = 1
    private var serial: UInt32 = 0
    private var time: UInt64 = 1000
    private var sid: UInt32 = 0
    private var opened: Set<UInt32> = []

    init(_ pc: KeptWirePC, connection: ConnectionID) throws {
        (self.pc, self.connection) = (pc, connection)
        try send(.hello(Hello(client: "test")))
    }

    static func field(_ process: String = "notepad.exe", secure: Bool = false, scopes: [Int] = [0]) -> WireField {
        WireField(app: "win:" + process, process: process, secure: secure, scopes: scopes, layout: "00000409")
    }

    func enter(_ sid: UInt32, _ field: WireField = field()) throws {
        if opened.insert(sid).inserted { try send(.open(sid: sid, field: field)) }
        (self.sid, serial) = (sid, serial + 1)
        try send(.focus(sid: sid, focus: serial, field: nil))
    }

    func leave() throws { try send(.blur(sid: sid)) }

    func composer() throws -> Composer { try #require(pc.host.focused).composer }

    func type(_ text: String) throws {
        for character in text {
            let key = try #require(GoldenWriter.usKey(character))
            try press(key.vk, key.scan, String(character), key.shift ? [.shift, .leftShift] : [])
        }
    }

    func improve(_ text: String = "helo") throws {
        try type("@improve " + text)
        try press(0x0D, 0x1C, "\r")
        try #require(try composer().isLevelTwo, "the premise: the versions are shown")
    }

    func escape() throws {
        for _ in 0..<4 where try composer().isComposing { try press(0x1B, 0x01, "\u{1B}") }
        try #require(try !composer().isComposing, "the premise: the command is closed")
    }

    func rows() throws -> [String] {
        try type("@")
        return try shown()
    }

    func shown() throws -> [String] {
        try PanelPresenter(config: .default, language: "en", terms: .windows).model(for: composer()).rows.map(\.text)
    }

    func offered() throws -> String? { try rows().first { $0.hasPrefix("Last ") } }

    private func press(_ vk: UInt16, _ scan: UInt16, _ text: String, _ modifiers: Modifiers = []) throws {
        time += 100
        let key = WireKey(vk: vk, scan: scan, text: text, textIgnoringModifiers: text, modifiers: modifiers)
        try send(.keyDown(KeyFrame(sid: sid, t: time, key: key, ctx: WireContext(sel: [0, 0]))))
    }

    private func send(_ message: ClientMessage) throws {
        defer { nextID += 1 }
        for answer in try pc.receive(ClientFrame(id: nextID, message), on: connection) {
            if case .error = answer { Issue.record("\(answer)") }
        }
    }
}
