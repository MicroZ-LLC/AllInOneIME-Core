import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class HeldCredentials: @unchecked Sendable {
    private struct State {
        var asked: [String] = []
        var held: Set<Int>
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state: Locked<State>
    private let refreshes: Bool

    init(holding held: Set<Int> = [1], refreshes: Bool = false) {
        state = Locked(initialState: State(held: held))
        self.refreshes = refreshes
    }

    var asked: Int { state.withLock { $0.asked.count } }
    var isWaiting: Bool { state.withLock { !$0.waiting.isEmpty } }

    func arrive() {
        let waiting = state.withLock { state in
            defer { (state.waiting, state.held) = ([], []) }
            return state.waiting
        }
        waiting.forEach { $0.resume() }
    }

    func load(_ profile: String) async -> AWSSharedConfig.Resolved {
        let call = state.withLock { state in
            state.asked.append(profile)
            return state.asked.count
        }
        await withCheckedContinuation { continuation in
            let waits = state.withLock { state in
                guard state.held.contains(call) else { return false }
                state.waiting.append(continuation)
                return true
            }
            if !waits { continuation.resume() }
        }
        return AWSSharedConfig.Resolved(
            credentials: AWSCredentials(accessKeyId: Self.key(call), secretAccessKey: "invented"), region: nil,
            refresh: refreshes ? AWSCredentialRefresh { [self] in await load(profile) } : nil)
    }

    static func key(_ call: Int) -> String { "AKIDHELD\(call)" }
}

enum RepairBedrock {
    static let host = "bedrock-runtime.us-east-1.amazonaws.com"
    static let hosts: [Provider: String] = [
        .anthropic: "chat-anthropic.example", .gemini: "chat-gemini.example", .openai: "chat-openai.example", .bedrock: host,
    ]

    static func answer() throws -> StubURLProtocol.Response {
        .init(status: 200, headers: ["Content-Type": "application/vnd.amazon.eventstream"], chunks: [Data(try fixture("bedrock-converse-stream"))])
    }

    static let expired = StubURLProtocol.Response(
        status: 403, headers: ["Content-Type": "application/json", "x-amzn-ErrorType": "ExpiredTokenException"],
        chunks: [Data(#"{"message":"The security token included in the request is expired"}"#.utf8)])

    static func stub(_ answers: [StubURLProtocol.Response]) -> StubHTTP {
        let stub = StubHTTP()
        stub.register(host: host, answers)
        for provider in [Provider.anthropic, .gemini, .openai] {
            stub.register(host: hosts[provider] ?? "", .init(status: 200, headers: ["Content-Type": "text/event-stream"],
                                                             chunks: [RedactionTests.claudeAnswer(" at noon.")]))
        }
        return stub
    }

    static func setUp(_ config: inout Config, provider: Provider = .bedrock) {
        (config.provider, config.region, config.awsProfile) = (provider, "us-east-1", "work")
        config.anthropic = ProviderSettings(model: "es-model", baseURL: "https://chat-anthropic.example")
        config.gemini = ProviderSettings(model: "es-model", baseURL: "https://chat-gemini.example")
        config.openai = ProviderSettings(model: "es-model", baseURL: "https://chat-openai.example/v1")
    }

    static func converter(_ stub: StubHTTP, _ credentials: HeldCredentials, model: ContinuingModel = ContinuingModel { _ in " at noon." },
                          config: @escaping @Sendable () -> Config) -> Converter {
        Converter(client: BedrockClient(session: stub.session()), loadConfig: { config() }, loadCredentials: { await credentials.load($0) },
                  loadKey: { _, _ in ESRig.providerKey }, loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in true })
    }

    static func signedWith(_ request: URLRequest) -> String {
        let header = request.value(forHTTPHeaderField: "Authorization") ?? ""
        return header.components(separatedBy: "Credential=").last?.components(separatedBy: "/").first ?? ""
    }

    static func until(_ seconds: TimeInterval = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}

final class AutocompleteCredentialsRig {
    let rig: AutocompleteChatRig
    let credentials = HeldCredentials()
    let model = ContinuingModel { _ in " at noon." }
    let stub: StubHTTP

    init(_ change: (inout Config) -> Void = { _ in }) throws {
        stub = RepairBedrock.stub([try RepairBedrock.answer()])
        rig = AutocompleteChatRig {
            RepairBedrock.setUp(&$0)
            change(&$0)
        }
        let config = rig.es.config
        rig.host.session.services.converter = RepairBedrock.converter(stub, credentials, model: model) { config.withLock { $0 } }
    }

    deinit { credentials.arrive() }

    var bodies: [String] { stub.allRequests.map { RedactionTests.body($0) } }

    func pauseEndsAndCredentialsAreAwaited() {
        rig.type(AutocompleteChatToday.draft)
        rig.pauseEnds()
        #expect(rig.host.settle(timeout: 5) { credentials.isWaiting })
        #expect(rig.reader.runs == 1 && stub.allRequests.isEmpty, "the messages are read, and nothing went yet")
    }

    func nothingGoes() -> Bool { !rig.host.settle(timeout: 0.3) { !stub.allRequests.isEmpty } }
}
