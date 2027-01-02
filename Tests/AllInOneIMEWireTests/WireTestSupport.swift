import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation

extension WirePeer {
    static let trustedClient = WirePeer(integrity: .medium)
}

final class ManualQueue: WireQueue, @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [@Sendable () -> Void] = []

    func sync<T>(_ work: () throws -> T) rethrows -> T {
        drain()
        return try work()
    }

    func async(_ work: @escaping @Sendable () -> Void) {
        lock.lock()
        jobs.append(work)
        lock.unlock()
    }

    func drain() { _ = drained() }

    func drained() -> Int {
        var ran = 0
        while let job = next() {
            job()
            ran += 1
        }
        return ran
    }

    private func next() -> (@Sendable () -> Void)? {
        lock.lock()
        defer { lock.unlock() }
        return jobs.isEmpty ? nil : jobs.removeFirst()
    }

    var busyFor: Double { 0 }
}

final class TestHost: WireHost, @unchecked Sendable {
    static let shiftHint = "Keep holding Shift"

    var provider: ScriptedProvider?
    var foreground = true
    var translating: TranslateMode.Session?
    var holdsToTranslate = true
    var heldKeys = HeldKeyProbe()
    var timers: ManualClock?
    var typingConfig = Config.default
    let learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
    let reportTrace = ReportTraceRecorder()
    var title = ""
    let caretMoves = Locked<[Int]>(initialState: [])
    let conversationAsked = Locked<(@Sendable () -> Void)?>(initialState: nil)
    var capsLockCanGoOff = false
    private(set) var capsLockTurnedOff = 0
    private let lock = NSLock()
    private var log: [String] = []
    private var known: [UInt32: ComposerSession] = [:]
    private var hinting = false

    var sessions: [UInt32: ComposerSession] {
        lock.lock()
        defer { lock.unlock() }
        return known
    }

    private func remember(_ session: ComposerSession) {
        lock.lock()
        known[session.sid] = session
        lock.unlock()
    }

    var performed: [String] {
        lock.lock()
        defer { lock.unlock() }
        return log
    }

    private func record(_ entry: String) {
        lock.lock()
        log.append(entry)
        lock.unlock()
    }

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices(loadSettings: { [unowned self] in
            var config = typingConfig
            config.translateAsYouType = holdsToTranslate
            return config
        })
        (services.learned, services.reportTrace) = (learned, reportTrace)
        services.uptime = { [unowned self] in timers?.now ?? ProcessInfo.processInfo.systemUptime }
        services.suggestions.holdHint = { [unowned self] in
            record("shift held: hint")
            return Self.shiftHint
        }
        services.suggestions.setTranslateAsYouType = { [unowned self] _ in record("shift held: toggle") }
        return services
    }

    func takes(_ effect: Composer.Effect, in session: ComposerSession) -> Bool {
        if effect == .cancelConversion { provider?.cancel(in: session) }
        if let provider, provider.start(effect, in: session) {
            record("sid \(session.sid): request")
            return true
        }
        if case let .notice(text) = effect {
            record("sid \(session.sid): notice \(text)")
            return true
        }
        record("sid \(session.sid): \(ComposerSession.kind(of: effect))")
        switch effect {
        case .armVoice, .startVoice, .stopVoice, .cancelVoice, .inputLanguageChanged, .report: return false
        default: return true
        }
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {
        if case let .moveCaret(back, _) = output {
            record("sid \(session.sid): moveCaret")
            caretMoves.withLock { $0.append(back) }
        }
        guard case let .notice(text) = output else { return }
        hinting = text == Self.shiftHint
        if !hinting { record("sid \(session.sid): notice \(text)") }
    }

    func panel(shown: Bool, in session: ComposerSession) {
        remember(session)
        guard hinting, session.input.notice != Self.shiftHint else { return }
        hinting = false
        record("shift hold ended")
    }

    func canTurnCapsLockOff(for session: ComposerSession) -> Bool { capsLockCanGoOff }

    func turnCapsLockOff(for session: ComposerSession) { capsLockTurnedOff += 1 }

    func caretMoved(in session: ComposerSession) { remember(session) }

    func ownsForeground(_ peer: WirePeer) -> Bool { foreground }

    func sessionClosed(_ session: ComposerSession) { provider?.cancel(in: session) }

    func readConversation(
        in session: ComposerSession, parts: ConversationRead.Parts, _ done: @escaping @Sendable (ConversationRead) -> Void
    ) {
        let read = ConversationRead(title: title, titleIsSpecific: !title.isEmpty)
        conversationAsked.withLock { $0 = { done(read) } }
    }

    func translateSession(in session: ComposerSession) -> TranslateMode.Session? { translating }

    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) {
        if let timers { _ = timers.after(seconds, work) } else { SystemClock().after(seconds, work) }
    }
}

final class TestEngine: @unchecked Sendable {
    let clock = ManualClock()
    let host = TestHost()
    let server: WireServer
    private let lock = NSLock()
    private var queues: [ManualQueue] = []
    private var pushed: [(ConnectionID, Data)] = []

    static let enginePid: UInt32 = 3100

    init(fixture: ScriptedProvider.Fixture? = nil, inputLanguage: Language = .english,
         configure: (inout WireServer.Configuration) -> Void = { _ in }, log: @escaping @Sendable (String) -> Void = { _ in }) {
        var configuration = WireServer.Configuration()
        configuration.enginePid = Self.enginePid
        configuration.engineVersion = "test"
        configure(&configuration)
        let queuesBox = QueueBox()
        let environment = WireEnvironment(
            host: host, clock: clock,
            makeQueue: { _ in queuesBox.make() },
            makeComposer: { _, _ in
                let composer = Composer(engine: LatinEngine())
                composer.setInputMode(inputLanguage)
                return composer
            },
            log: log)
        server = WireServer(configuration: configuration, environment: environment)
        queuesBox.owner = self
        if let fixture { host.provider = ScriptedProvider(fixture: fixture, clock: clock) }
        server.push = { [unowned self] id, data in
            lock.lock()
            pushed.append((id, data))
            lock.unlock()
        }
    }

    fileprivate func add(_ queue: ManualQueue) {
        lock.lock()
        queues.append(queue)
        lock.unlock()
    }

    func runUntilIdle() {
        var ran: Int
        repeat {
            lock.lock()
            let all = queues
            lock.unlock()
            ran = all.reduce(0) { $0 + $1.drained() }
        } while ran > 0
    }

    func takePushes(for id: ConnectionID) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        let mine = pushed.filter { $0.0 == id }.map(\.1)
        pushed.removeAll { $0.0 == id }
        return mine
    }

    func send(_ body: Data, on id: ConnectionID) -> [Data] {
        let answers = server.receive(body, on: id)
        let before = takePushes(for: id)
        runUntilIdle()
        return before + answers + takePushes(for: id)
    }

    func send(_ frame: ClientFrame, on id: ConnectionID) -> [EngineFrame] {
        send(try! WireJSON.encode(frame), on: id).map { try! WireJSON.decode(EngineFrame.self, from: $0) }
    }
}

private final class QueueBox: @unchecked Sendable {
    weak var owner: TestEngine?
    func make() -> WireQueue {
        let queue = ManualQueue()
        owner?.add(queue)
        return queue
    }
}

extension Language {
    init?(goldenName: String) {
        switch goldenName {
        case "english": self = .english
        case "chinese": self = .chinese
        case "french": self = .french
        case "korean": self = .korean
        case "hindi": self = .hindi
        default: return nil
        }
    }
}
