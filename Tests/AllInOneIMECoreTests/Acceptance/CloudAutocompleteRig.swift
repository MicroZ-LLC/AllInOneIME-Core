import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum CloudAutocomplete {
    static let mac = "test-mac-one"
    static let otherMac = "test-mac-two"
    static let session = "test-session-not-a-real-one"
    static let host = HostedService.host ?? ""
    static let draft = "Sounds good, see you"
    static let afternoon = Date(timeIntervalSince1970: 1_797_958_800)
    static let midnightUTC = Date(timeIntervalSince1970: 1_797_984_000)
    static let signIn = "Sign in to AllInOneIME to use it"
    static let turnOnAgain = "Autocomplete now uses AllInOneIME Cloud; turn it on again"
    static let usedUp = "Today's suggestions are used up"

    static func onMac<T>(_ mac: String? = mac, clock: FixedWallClock = FixedWallClock(afternoon), _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.machineID = mac
        platform.clock = clock
        return try Platform.$override.withValue(platform, operation: body)
    }

    static func whileOnMac<T>(_ mac: String? = mac, clock: FixedWallClock = FixedWallClock(afternoon),
                              _ body: () async throws -> T) async rethrows -> T {
        var platform = Platform.current
        platform.machineID = mac
        platform.clock = clock
        return try await Platform.$override.withValue(platform, operation: body)
    }

    static func config(on mac: String? = mac, _ change: (inout Config) -> Void = { _ in }) -> Config {
        AutocompleteChatSend.config { config in
            config.autocomplete = false
            config.provider = .hosted
            onMac(mac) { config.turnAutocomplete(true) }
            change(&config)
        }
    }

    static func answers(_ text: String) -> StubURLProtocol.Response {
        let line = String(decoding: (try? JSONSerialization.data(withJSONObject: ["text": text])) ?? Data(), as: UTF8.self)
        return StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                        chunks: [Data("data: \(line)\n\ndata: {\"stop\":\"end_turn\"}\n\n".utf8)])
    }

    static func refuses(_ status: Int, _ type: String) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: status, headers: ["Content-Type": "application/json"],
                                 chunks: [Data(#"{"error":{"type":"\#(type)","message":"no"}}"#.utf8)])
    }

    static func fails(_ code: URLError.Code, after text: String? = nil) -> StubURLProtocol.Response {
        let chunks = text.map { [Data("data: {\"text\":\"\($0)\"}\n\n".utf8)] } ?? []
        return StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"], chunks: chunks, failure: code)
    }

    static func failsInTheStream() -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                 chunks: [Data("data: {\"error\":{\"type\":\"overloaded_error\",\"message\":\"no\"}}\n\n".utf8)])
    }

    static func converter(_ stub: StubHTTP, key: String?, model: ContinuingModel, config: @escaping @Sendable () -> Config) -> Converter {
        Converter(client: BedrockClient(session: stub.session()), loadConfig: config,
                  loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                  loadKey: { provider, _ in provider == .hosted ? key : nil }, loadJargon: { _ in [] }, appleModel: model,
                  hasAWSProfile: { _ in false })
    }

    static func sent(_ request: URLRequest?) -> [String: Any] { AutocompleteChatSend.json(RedactionTests.body(request)) }

    static func texts(_ body: [String: Any]) -> [String] {
        let system = body["system"] as? [[String: Any]] ?? []
        let messages = (body["messages"] as? [[String: Any]] ?? []).flatMap { $0["content"] as? [[String: Any]] ?? [] }
        return (system + messages).compactMap { $0["text"] as? String }
    }
}

final class CloudAutocompleteRig {
    let stub = StubHTTP()
    let config: Locked<Config>
    let key: Locked<String?>
    let ownKey = Locked<String?>(initialState: nil)
    let model: ContinuingModel
    let clock = ESClock()
    let secureInput = Locked(initialState: false)
    let reader = ChatReaderStub()
    let store = AutocompleteStore(defaults: PreferencesStub(), writeDelay: 0)
    let host: FakeHost

    init(_ first: Config = CloudAutocomplete.config(), key: String? = CloudAutocomplete.session, app: String = ESRig.editor,
         apple: AppleModelAvailability = .available, answers: [StubURLProtocol.Response] = [CloudAutocomplete.answers(" tomorrow at noon.")],
         focused: Bool = true) {
        config = Locked(initialState: first)
        self.key = Locked(initialState: key)
        model = ContinuingModel(apple) { _ in " from this Mac." }
        stub.register(host: CloudAutocomplete.host, answers)
        let (box, held, own, clock, secureInput, reader) = (config, self.key, ownKey, clock, secureInput, reader)
        reader.gives(AutocompleteChatRig.friday)
        reader.apps.withLock { $0 = [ESRig.chatApp] }
        let converter = Converter(
            client: BedrockClient(session: stub.session()), loadConfig: { box.withLock { $0 } },
            loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
            loadKey: { provider, _ in (provider == .hosted ? held : own).withLock { $0 } }, loadJargon: { _ in [] }, appleModel: model,
            hasAWSProfile: { _ in false })
        var services = SessionServices(converter: converter, loadSettings: { box.withLock { $0 } })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        services.secureInputActive = { secureInput.withLock { $0 } }
        services.recentMessages = { reader.reader(for: $0) }
        services.buttonUsedWithin = { _ in false }
        services.pointerUsedWithin = { _ in false }
        services.keyPressedWithin = { _ in false }
        services.autocomplete = store
        host = FakeHost(services: services)
        host.app = app
        host.appTypesKeys = true
        if focused { focus() }
    }

    var requests: [URLRequest] { stub.allRequests.filter { $0.value(forHTTPHeaderField: "X-AIO-Attempt") != "second" } }
    var paths: [String] { requests.map { $0.url?.path ?? "" } }
    var pauses: Int { host.timerDelays.keys.filter { if case .autocomplete = $0 { true } else { false } }.count }
    var user: String { CloudAutocomplete.texts(CloudAutocomplete.sent(requests.last)).last ?? "" }

    func focus() {
        host.focus()
        lookedUp()
    }

    func lookedUp() {
        let session = key.withLock { $0 ?? "" }.trimmingCharacters(in: .whitespacesAndNewlines)
        let expected = !session.isEmpty && config.withLock {
            $0.cloudAutocompleteAllowed && $0.autocomplete && $0.allowsAI(in: host.app)
        } && !host.terminal && !PasswordManagers.contains(host.app)
        host.settle(timeout: expected ? 5 : 0.4) { expected && host.session.autocomplete.fastRoute == .some(.cloud(.hosted)) }
    }

    func edit(_ change: (inout Config) -> Void) {
        config.withLock { change(&$0) }
        host.send(.configChanged)
        lookedUp()
    }

    func pauseEnds(after seconds: TimeInterval = 0.6) {
        clock.advance(seconds)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
    }

    func pauseEndsAndAnswerComes() {
        pauseEnds()
        host.settle { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }

    func write(_ text: String = CloudAutocomplete.draft) {
        host.type(text)
        pauseEndsAndAnswerComes()
    }

    func writeInANewField(_ text: String = CloudAutocomplete.draft) {
        host.send(.blur)
        host.document = ""
        focus()
        write(text)
    }

    func nothingGoes(beyond count: Int = 0) -> Bool {
        !host.settle(timeout: 0.3) { requests.count > count }
    }

    func expectSilence(_ why: String, noFieldRead: Bool = true, sourceLocation: SourceLocation = #_sourceLocation) {
        write()
        #expect(nothingGoes(), "\(why): \(paths)", sourceLocation: sourceLocation)
        #expect(model.requests.isEmpty, "\(why): this Mac's model stands in", sourceLocation: sourceLocation)
        #expect(host.ghost == nil && host.noticeAlone == nil, "\(why): \(host.ghost ?? "-"), \(host.noticeAlone ?? "-")", sourceLocation: sourceLocation)
        #expect(reader.runs == 0, "\(why): the chat is read", sourceLocation: sourceLocation)
        if noFieldRead { #expect(host.fieldReads == 0 && pauses == 0, "\(why): the field is read", sourceLocation: sourceLocation) }
    }
}
