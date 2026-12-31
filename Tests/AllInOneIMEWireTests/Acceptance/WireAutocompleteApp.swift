@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing

final class SuggestingHost: WireHost, @unchecked Sendable {
    let clock = ManualClock(now: 1000)
    let store = AutocompleteStore()
    var cloud: ScriptedCloud?
    var offers = true
    private(set) var session: ComposerSession?
    private(set) var ghosts: [String?] = []

    func perform(_ effect: Composer.Effect, in session: ComposerSession) {}
    func panel(shown: Bool, in session: ComposerSession) {}
    func ghostChanged(in session: ComposerSession) { ghosts.append(session.ghost) }
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { clock.after(seconds, work) }

    func sessionFocused(_ session: ComposerSession) {
        self.session = session
        guard offers, session.makeAutocomplete == nil else { return }
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.autocomplete = true
        config.cloudAutocompleteMac = cloud == nil ? nil : ScriptedCloud.pc
        let (made, clock, store) = (config, clock, store), converter = ScriptedCloud.converter(cloud, made)
        session.makeAutocomplete = { _ in
            AutocompleteLine(store: store, converter: converter, loadSettings: { made }, uptime: { clock.now },
                             deliver: { [weak session] event in session?.autocompleteReceived(event) })
        }
    }
}

final class WireAutocompleteApp {
    static let limits = WireLimits(contextBefore: 256, contextAfter: 200, readBefore: 1500)
    static let tab = WireKey(vk: 0x09, scan: 0x0F, text: "\t")
    static let escape = WireKey(vk: 0x1B, scan: 0x01, text: "\u{1B}")
    static let undo = WireKey(vk: 0x5A, scan: 0x2C, text: "\u{1A}", textIgnoringModifiers: "z", modifiers: [.control, .leftControl])

    let host = SuggestingHost()
    let server: WireServer
    let connection: ConnectionID
    var before = ""
    var after: String? = ""
    var readsBeforeAKeyArrives = 0
    var dropsKeys = false
    var answersReads = true
    private(set) var welcome: Welcome?
    private(set) var reads: [UInt32] = []
    private(set) var pushes: [EngineMessage] = []
    private(set) var panels: [Bool] = []
    private(set) var commits: [String] = []
    private let outbox = Outbox()
    private var late = ""
    private var readsLeft = 0
    private var nextID: UInt32 = 1
    private var serial: UInt32 = 0
    private var time: UInt64 = 1000

    private final class Outbox: @unchecked Sendable {
        let queue = ManualQueue()
        private let lock = NSLock()
        private var pushed: [Data] = []

        func add(_ data: Data) { lock.withLock { pushed.append(data) } }

        func take() -> [Data] {
            lock.withLock {
                defer { pushed = [] }
                return pushed
            }
        }
    }

    init(offers: Bool = true, cloud: ScriptedCloud? = nil, peer: WirePeer = .trustedClient,
         field: WireField = GoldenWriter.notepad, limits: WireLimits = limits) throws {
        (host.offers, host.cloud) = (offers, cloud)
        var configuration = WireServer.Configuration()
        configuration.limits = limits
        let outbox = outbox
        let environment = WireEnvironment(host: host, clock: host.clock, makeQueue: { _ in outbox.queue })
        server = WireServer(configuration: configuration, environment: environment)
        server.push = { _, data in outbox.add(data) }
        connection = try #require(server.connect(peer))
        for message in try send(.hello(Hello(client: "test"))) {
            if case let .welcome(_, told) = message { welcome = told }
        }
        try send(.open(sid: 1, field: field))
        try focus()
    }

    var ghost: String? { host.session?.ghost }
    var panelShown: Bool { panels.last ?? false }

    func focus(_ field: WireField? = nil) throws {
        if field == nil { serial += 1 }
        try send(.focus(sid: 1, focus: max(serial, 1), field: field))
        try handlePushes()
    }

    @discardableResult
    func send(_ message: ClientMessage) throws -> [EngineMessage] {
        defer { nextID += 1 }
        let answers = server.receive(try WireJSON.encode(ClientFrame(id: nextID, message)), on: connection)
        outbox.queue.drain()
        return try answers.map { try WireJSON.decode(EngineFrame.self, from: $0).message }
    }

    func context(limit: Int) -> WireContext {
        let caret = before.utf16.count
        return WireContext(sel: [caret, caret], before: Self.last(limit, of: before), after: after)
    }

    static func last(_ units: Int, of text: String) -> String { String(decoding: text.utf16.suffix(units), as: UTF16.self) }

    @discardableResult
    func press(_ key: WireKey) throws -> Bool {
        arrive()
        (time, readsLeft) = (time + 100, readsBeforeAKeyArrives)
        var handled = false
        for message in try send(.keyDown(KeyFrame(sid: 1, t: time, key: key, ctx: context(limit: 256)))) {
            guard case let .result(_, taken, outputs) = message else {
                Issue.record("\(message)")
                continue
            }
            handled = taken
            apply(outputs)
        }
        if !handled, !key.modifiers.contains(.control), let text = key.text.first, text >= " ", !dropsKeys {
            late = key.text
            if readsLeft == 0 { arrive() }
        }
        try handlePushes()
        return handled
    }

    func type(_ text: String) throws {
        for character in text {
            pass(0.15)
            try press(Self.key(character))
        }
    }

    static func key(_ character: Character) throws -> WireKey {
        let equals: [Character: Bool] = ["=": false, "+": true]
        let known = equals[character].map { (vk: UInt16(0xBB), scan: UInt16(0x0D), shift: $0) } ?? GoldenWriter.usKey(character)
        let key = try #require(known, "\(character)")
        return WireKey(vk: key.vk, scan: key.scan, text: String(character), textIgnoringModifiers: String(character),
                       modifiers: key.shift ? [.shift, .leftShift] : [])
    }

    func pressTab() throws -> Bool {
        pass(0.5)
        return try press(Self.tab)
    }

    func pass(_ seconds: Double) {
        let end = host.clock.now + seconds
        while let due = host.clock.nextDue, due <= end {
            host.clock.advance(to: due)
            do { try handlePushes() } catch { Issue.record("\(error)") }
        }
        host.clock.advance(to: end)
    }

    func handlePushes() throws {
        outbox.queue.drain()
        var waiting = outbox.take()
        while !waiting.isEmpty {
            let frame = try WireJSON.decode(EngineFrame.self, from: waiting.removeFirst())
            pushes.append(frame.message)
            if case let .apply(_, _, outputs) = frame.message { try answer(frame.id, outputs) }
            outbox.queue.drain()
            waiting += outbox.take()
        }
    }

    private func answer(_ id: UInt32, _ outputs: [Output]) throws {
        apply(outputs)
        if outputs.isEmpty {
            reads.append(id)
            if readsLeft > 0 { readsLeft -= 1 } else { arrive() }
            guard answersReads else { return }
        }
        try applied(id, context(limit: outputs.isEmpty ? Self.limits.readBefore : 256))
    }

    @discardableResult
    func applied(_ id: UInt32, _ context: WireContext) throws -> [EngineMessage] {
        try send(.applied(re: id, ok: true, reason: nil, ctx: context))
    }

    func reportCaret() throws {
        try send(.caret(sid: 1, rect: [812, 440, 9, 20], hwnd: 1, exact: true))
        try handlePushes()
    }

    func apply(_ outputs: [Output]) {
        for output in outputs {
            switch output {
            case let .commit(text, _, _, _):
                commits.append(text)
                before += text
            case let .panel(shown): panels.append(shown)
            default: break
            }
        }
    }

    private func arrive() {
        before += late
        late = ""
    }

    func settle(_ seconds: TimeInterval = 20, _ holds: () -> Bool) async throws -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            try handlePushes()
            if holds() { return true }
            guard Date() < end else { return false }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

final class ScriptedCloud: @unchecked Sendable {
    static let pc = "test-pc-one"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var clouds: [String: ScriptedCloud] = [:]

    let signedIn: Bool
    let answer: String
    private let session = "test-session-" + UUID().uuidString
    private var bodies: [String] = []
    private var lookups = 0

    init(signedIn: Bool = true, answer: String = " tomorrow at noon.") {
        (self.signedIn, self.answer) = (signedIn, answer)
        Self.lock.withLock { Self.clouds[session] = self }
    }

    var asked: [String] { Self.lock.withLock { bodies } }
    var signInLookups: Int { Self.lock.withLock { lookups } }

    private func key(of provider: Provider) -> String? {
        Self.lock.withLock { lookups += 1 }
        return provider == .hosted && signedIn ? session : nil
    }

    static func converter(_ cloud: ScriptedCloud?, _ config: Config) -> Converter {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Line.self]
        return Converter(client: BedrockClient(session: URLSession(configuration: configuration)), loadConfig: { config },
                         loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                         loadKey: { provider, _ in cloud?.key(of: provider) }, loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
    }

    private final class Line: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let body = String(decoding: request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data(), as: UTF8.self)
            let cloud = lock.withLock { () -> ScriptedCloud? in
                let sent = (request.allHTTPHeaderFields ?? [:]).values
                let cloud = clouds.first { session, _ in sent.contains { $0.contains(session) } }?.value
                cloud?.bodies.append(body)
                return cloud
            }
            guard let cloud, let url = request.url, url.host == HostedService.host,
                  let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                 headerFields: ["Content-Type": "text/event-stream"]) else {
                Issue.record("a request nobody expects")
                client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            let text = "data: {\"text\":\"\(cloud.answer)\"}\n\ndata: {\"stop\":\"end_turn\"}\n\n"
            client?.urlProtocol(self, didLoad: Data(text.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}

        private static func read(_ stream: InputStream) -> Data {
            var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
            stream.open()
            defer { stream.close() }
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { return data }
                data.append(buffer, count: count)
            }
        }
    }
}
