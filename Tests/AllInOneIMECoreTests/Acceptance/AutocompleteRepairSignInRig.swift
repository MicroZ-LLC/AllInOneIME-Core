import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class HeldSignIn: @unchecked Sendable {
    private struct State {
        var holdsNext = false
        var waiting = false
        var otherAIs: [String] = []
    }

    private let state = Locked(initialState: State())
    private let gate = DispatchSemaphore(value: 0)

    var isWaiting: Bool { state.withLock { $0.waiting } }
    var otherAIs: [String] { state.withLock { $0.otherAIs } }

    func holdTheNextRead() { state.withLock { $0.holdsNext = true } }

    func arrive() {
        let waited = state.withLock { state in
            defer { (state.waiting, state.holdsNext) = (false, false) }
            return state.waiting
        }
        if waited { gate.signal() }
    }

    private func key(of provider: Provider) -> String? {
        let waits = state.withLock { state in
            guard provider == .hosted else {
                state.otherAIs.append("the key of \(provider)")
                return false
            }
            defer { state.holdsNext = false }
            state.waiting = state.waiting || state.holdsNext
            return state.holdsNext
        }
        if waits { _ = gate.wait(timeout: .now() + FakeHost.patience) }
        return provider == .hosted ? CloudAutocomplete.session : ESRig.providerKey
    }

    func converter(_ stub: StubHTTP, model: ContinuingModel, config: @escaping @Sendable () -> Config) -> Converter {
        Converter(client: BedrockClient(session: stub.session()), loadConfig: config,
                  loadCredentials: { [self] profile in
                      state.withLock { $0.otherAIs.append("AWS credentials of \(profile)") }
                      return AWSSharedConfig.Resolved(credentials: AWSCredentials(accessKeyId: "AKIDTEST", secretAccessKey: "invented"), region: nil)
                  },
                  loadKey: { [self] provider, _ in key(of: provider) }, loadJargon: { _ in [] }, appleModel: model, hasAWSProfile: { _ in true })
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

final class AutocompleteSignInRig {
    let rig: AutocompleteChatRig
    let signIn = HeldSignIn()
    let model = ContinuingModel { _ in " from this Mac." }
    let stub = StubHTTP()

    init(_ change: (inout Config) -> Void = { _ in }) {
        stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" at noon."))
        rig = AutocompleteChatRig(change)
        let config = rig.es.config
        rig.host.session.services.converter = signIn.converter(stub, model: model) { config.withLock { $0 } }
    }

    deinit { signIn.arrive() }

    var bodies: [String] { stub.allRequests.map { RedactionTests.body($0) } }
    var hosts: [String?] { stub.allRequests.map { $0.url?.host } }

    func pauseEndsAndTheSignInIsAwaited() {
        rig.type(AutocompleteChatToday.draft)
        signIn.holdTheNextRead()
        rig.pauseEnds()
        #expect(rig.host.settle(timeout: 5) { signIn.isWaiting })
        #expect(rig.reader.runs == 1 && stub.allRequests.isEmpty, "the messages are read, and nothing went yet")
    }

    func nothingGoes() -> Bool { !rig.host.settle(timeout: 0.3) { !stub.allRequests.isEmpty } }
}
