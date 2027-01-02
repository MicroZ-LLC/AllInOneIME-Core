import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension Config {
    mutating func autocompleteOnHere() {
        _ = TestMac.id
        turnAutocomplete(true)
    }
}

extension FakeHost {
    func waitsForTheCloud() {
        afterSettings = { $0.cloudLookedUp() }
    }

    func cloudLookedUp() {
        guard session.autocomplete.active, session.services.loadSettings().cloudAutocompleteAllowed else { return }
        settle(timeout: 5) { session.autocomplete.fastRoute != nil }
    }
}

final class CloudModel: @unchecked Sendable {
    struct Request: Sendable {
        let request: URLRequest
        let text: String
        let system: String
        let prompt: String
        let messages: Int
        let maximumResponseTokens: Int?

        init(_ request: URLRequest) {
            self.request = request
            text = RedactionTests.body(request)
            let body = CloudAutocomplete.sent(request)
            let turns = body["messages"] as? [[String: Any]] ?? []
            func joined(_ parts: Any?) -> String { (parts as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n") }
            system = joined(body["system"])
            prompt = joined(turns.last?["content"])
            messages = turns.count
            maximumResponseTokens = (body["inferenceConfig"] as? [String: Any])?["maxTokens"] as? Int
        }

        var path: String { request.url?.path ?? "" }
    }

    static let session = "test-session-not-a-real-one"
    let http = StubHTTP()
    let onDevice = ContinuingModel { _ in " from this Mac." }
    private let lock = NSLock()
    private var _requests: [Request] = []
    private var held: [StubURLProtocol] = []
    private let answer: @Sendable (String) -> String
    private var _hold = false

    init(answer: @escaping @Sendable (String) -> String = { _ in "" }) {
        self.answer = answer
        http.answers { [weak self] request, loading in self?.takes(request, loading) ?? false }
    }

    var hold: Bool {
        get { lock.withLock { _hold } }
        set { lock.withLock { _hold = newValue } }
    }

    var requests: [Request] { lock.withLock { _requests } }
    var prompts: [String] { requests.map(\.prompt) }
    var waiting: Int { lock.withLock { held.count } }
    var stopped: Int { lock.withLock { held.filter { !$0.isOpen }.count } }
    func isWaiting() -> Bool { waiting == 1 }
    func wasStopped() -> Bool { stopped == 1 }

    private func takes(_ request: URLRequest, _ loading: StubURLProtocol) -> Bool {
        guard request.url?.host == HostedService.host else { return false }
        let asked = Request(request)
        let waits = lock.withLock {
            _requests.append(asked)
            if _hold { held.append(loading) }
            return _hold
        }
        if !waits { loading.load(CloudAutocomplete.answers(answer(asked.prompt))) }
        return true
    }

    func release(_ text: String) { release(CloudAutocomplete.answers(text)) }

    func release(_ response: StubURLProtocol.Response) {
        let waiting = lock.withLock {
            defer { held = [] }
            return held
        }
        for loading in waiting { loading.load(response) }
    }

    private func key(of provider: Provider, signedIn: Bool) -> String? { provider == .hosted && signedIn ? Self.session : nil }

    func converter(signedIn: Bool = true, apple: (any AppleModelBackend)? = nil, config: @escaping @Sendable () -> Config) -> Converter {
        Converter(client: BedrockClient(session: http.session()), loadConfig: config,
                  loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                  loadKey: { [self] provider, _ in key(of: provider, signedIn: signedIn) }, loadJargon: { _ in [] },
                  appleModel: apple ?? onDevice, hasAWSProfile: { _ in false })
    }
}
