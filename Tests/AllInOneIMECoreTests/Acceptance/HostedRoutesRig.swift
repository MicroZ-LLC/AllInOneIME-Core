import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

final class HostedRoutesPublisher: Sendable {
    enum Publication: Sendable {
        case list([String])
        case files(list: Data, signature: Data)
        case status(Int)
        case fails(URLError.Code)
        case hangs
        case endless
    }

    private struct State {
        var publication: Publication
        var asked: [(at: TimeInterval, request: URLRequest)] = []
        var hanging: [CheckedContinuation<Void, Never>] = []
        var wasOnMain = false
        var endless: HostedRoutesEndless?
    }

    let key = Curve25519.Signing.PrivateKey()
    let clock: HostedRoutesClock
    private let state: Locked<State>

    init(clock: HostedRoutesClock, _ publication: Publication) {
        self.clock = clock
        state = Locked(initialState: State(publication: publication))
    }

    var asked: [(at: TimeInterval, request: URLRequest)] { state.withLock { $0.asked } }
    var listsAskedAt: [TimeInterval] { asked.filter { $0.request.url?.absoluteString.hasSuffix(".sig") == false }.map(\.at) }
    var wasOnMain: Bool { state.withLock { $0.wasOnMain } }
    var endless: HostedRoutesEndless? { state.withLock { $0.endless } }

    func publish(_ publication: Publication) { state.withLock { $0.publication = publication } }

    func release(as publication: Publication) {
        let hanging = state.withLock { state in
            state.publication = publication
            defer { state.hanging = [] }
            return state.hanging
        }
        for continuation in hanging { continuation.resume() }
    }

    static func json(_ origins: [String]) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["schema": 1, "routes": origins], options: [.sortedKeys, .withoutEscapingSlashes])
    }

    func signed(_ list: Data) throws -> Publication {
        .files(list: list, signature: Data(try key.signature(for: list).base64EncodedString().utf8))
    }

    func list(file: URL? = nil, publicKey: Data? = nil) -> HostedRouteList {
        HostedRouteList(
            file: file, publicKey: publicKey ?? key.publicKey.rawRepresentation, today: { [clock] in Self.date(clock.now) },
            fetch: { [self] in try await fetch($0) })
    }

    static func date(_ time: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + time) }

    private func fetch(_ request: URLRequest) async throws -> (HTTPStream.Body, URLResponse) {
        let onMain = Self.isMainThread()
        state.withLock { state in
            state.asked.append((clock.now, request))
            state.wasOnMain = state.wasOnMain || onMain
        }
        clock.noteActivity()
        if case .hangs = state.withLock({ $0.publication }) {
            await withCheckedContinuation { continuation in state.withLock { $0.hanging.append(continuation) } }
        }
        let url = try #require(request.url), wantsSignature = url.path.hasSuffix(".sig")
        switch state.withLock({ $0.publication }) {
        case let .list(origins):
            guard case let .files(list, signature) = try signed(Self.json(origins)) else { throw URLError(.unknown) }
            return try answer(200, wantsSignature ? signature : list, url)
        case let .files(list, signature): return try answer(200, wantsSignature ? signature : list, url)
        case let .status(status): return try answer(status, Data("no".utf8), url)
        case let .fails(code): throw URLError(code)
        case .hangs: throw URLError(.timedOut)
        case .endless:
            let endless = HostedRoutesEndless()
            state.withLock { if $0.endless == nil { $0.endless = endless } }
            return (HTTPStream.Body(reader: endless), try Self.response(200, url))
        }
    }

    private static let onMain: DispatchSpecificKey<Bool> = {
        let key = DispatchSpecificKey<Bool>()
        DispatchQueue.main.setSpecific(key: key, value: true)
        return key
    }()

    static func isMainThread() -> Bool { Thread.isMainThread || DispatchQueue.getSpecific(key: onMain) == true }

    private static func response(_ status: Int, _ url: URL) throws -> HTTPURLResponse {
        try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: [:]))
    }

    private func answer(_ status: Int, _ data: Data, _ url: URL) throws -> (HTTPStream.Body, URLResponse) {
        let body = HostedRoutesBody(clock: clock)
        body.arrives(data)
        body.ends()
        return (HTTPStream.Body(reader: body), try Self.response(status, url))
    }
}

final class HostedRoutesEndless: HTTPChunks {
    static let chunk = 1024
    private let state = Locked<(read: Int, isCancelled: Bool)>(initialState: (0, false))
    var read: Int { state.withLock { $0.read } }

    func next() async throws -> Data? {
        let read = state.withLock { state -> Int in
            state.read += Self.chunk
            return state.read
        }
        guard read < 10_000_000, !state.withLock({ $0.isCancelled }) else { throw URLError(.cancelled) }
        return Data(repeating: UInt8(ascii: " "), count: Self.chunk)
    }

    func cancel() { state.withLock { $0.isCancelled = true } }
}

final class HostedRoutesCall<Value: Sendable>: Sendable {
    private struct State {
        var texts: [(at: TimeInterval, text: String)] = []
        var value: Value?
        var error: (any Error)?
        var endedAt: TimeInterval?
    }

    private let state = Locked(initialState: State())
    private let clock: HostedRoutesClock
    private let task = Locked<Task<Void, Never>?>(initialState: nil)

    init(clock: HostedRoutesClock, _ work: @escaping @Sendable (HostedRoutesCall) async throws -> Value) {
        self.clock = clock
        let started = Task { [self] in
            let result: Result<Value, any Error>
            do { result = .success(try await work(self)) } catch { result = .failure(error) }
            state.withLock { state in
                switch result {
                case let .success(value): state.value = value
                case let .failure(error): state.error = error
                }
                state.endedAt = clock.now
            }
            clock.noteActivity()
        }
        task.withLock { $0 = started }
    }

    func heard(_ text: String) {
        state.withLock { $0.texts.append((clock.now, text)) }
        clock.noteActivity()
    }

    func cancel() { task.withLock { $0 }?.cancel() }

    var texts: [(at: TimeInterval, text: String)] { state.withLock { $0.texts } }
    var text: String { texts.map(\.text).joined() }
    var value: Value? { state.withLock { $0.value } }
    var error: (any Error)? { state.withLock { $0.error } }
    var endedAt: TimeInterval? { state.withLock { $0.endedAt } }
    var urlError: URLError.Code? { (error as? URLError)?.code }
    var providerError: ProviderError? { error as? ProviderError }
}

final class HostedRoutesRig: Sendable {
    static let main = HostedService.baseURL
    static let japan = "https://jp.allinoneime.com"
    static let third = "https://k.allinoneime.com"
    static let token = "v1.TESTTOKENnotreal.0123456789abcdef"
    static let typed = "zephyr quokkas munch marmalade"
    static let account = #"{"email":"li@example.com","freeLimit":200,"freeRemaining":150,"credits":0,"plan":"free"}"#

    let clock = HostedRoutesClock()
    let network: HostedRoutesNetwork
    let publisher: HostedRoutesPublisher
    let stub = StubHTTP()
    let session: URLSession
    let routing: HostedRouting

    init(_ origins: [String] = [main, japan], file: URL? = nil) async {
        network = HostedRoutesNetwork(clock: clock)
        publisher = HostedRoutesPublisher(clock: clock, .list(origins))
        session = stub.session()
        routing = Self.routing(network, publisher.list(file: file))
        await routing.list.refreshIfDue()?.value
    }

    static func routing(_ network: HostedRoutesNetwork, _ list: HostedRouteList) -> HostedRouting {
        let clock = network.clock
        return HostedRouting(
            list: list,
            transport: HostedTransport(
                send: { try await network.send($0, $1, $2) }, sleep: { try await clock.sleep($0) }, uptime: { clock.now }))
    }

    var sent: [HostedRoutesNetwork.Sent] { network.sent }
    var hosts: [String] { sent.map { "https://" + $0.host } }
    var times: [TimeInterval] { sent.map(\.at) }
    var cancels: [TimeInterval?] { sent.map(\.cancelledAt) }

    static func body(_ text: String = typed) -> ConverseRequest {
        ConverseRequest(system: [.init("Answer briefly")], messages: [.init(role: "user", text: text)], inferenceConfig: .init(maxTokens: 64))
    }

    static func config(_ provider: Provider = .hosted, timeout: TimeInterval) -> Config {
        var config = Config.default
        config.provider = provider
        config.timeoutSeconds = timeout
        return config
    }

    func client(_ routing: HostedRouting? = nil) -> ChatClient {
        ChatClient(bedrock: BedrockClient(session: session, temperatureSupport: TemperatureSupport(file: nil), hosted: routing ?? self.routing))
    }

    func stream(
        _ path: HostedService.Path = .chat, timeout: TimeInterval? = nil, client: ChatClient? = nil,
        key: ChatClient.KeyLoader = { _, _ in token }
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        (client ?? self.client()).stream(
            Self.body(), config: Self.config(timeout: timeout ?? (path == .chat ? 15 : Autocomplete.timeout)), hostedPath: path,
            loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) }, loadKey: key)
    }

    func chat(
        _ path: HostedService.Path = .chat, timeout: TimeInterval? = nil, client: ChatClient? = nil,
        key: ChatClient.KeyLoader = { _, _ in token }
    ) -> HostedRoutesCall<Void> {
        let stream = stream(path, timeout: timeout, client: client, key: key)
        return HostedRoutesCall(clock: clock) { call in
            for try await event in stream { if case let .textDelta(text) = event { call.heard(text) } }
        }
    }

    func me(baseURL: String = HostedService.baseURL) -> HostedRoutesCall<HostedAccount?> {
        HostedRoutesCall(clock: clock) { [session, routing] _ in
            try await HostedAccount.current(baseURL: baseURL, session: session, routing: routing)
        }
    }

    func signIn(idToken: String = "an-id-token", baseURL: String = HostedService.baseURL) -> HostedRoutesCall<HostedAccount> {
        HostedRoutesCall(clock: clock) { [session, routing] _ in
            try await HostedAccount.signIn(idToken: idToken, baseURL: baseURL, session: session, routing: routing)
        }
    }

    func startOfNextChat() async throws -> String {
        let count = sent.count
        network.reply(Self.main, .says("next"))
        network.reply(Self.japan, .says("next"))
        let call = chat()
        await clock.advance(to: clock.now + 0.3)
        #expect(call.text == "next")
        #expect(sent.count == count + 1)
        return "https://" + (try #require(sent.dropFirst(count).first)).host
    }
}
