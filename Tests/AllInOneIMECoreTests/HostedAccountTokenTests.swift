import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct HostedAccountTokenTests {
    @Test(arguments: [false, true])
    func aSignedOutAnswerRemovesOnlyTheTokenItWasAskedWith(signedInAgain: Bool) async throws {
        let secrets = APIKeys.keychain
        let account = Provider.hosted.rawValue
        try APIKeys.save("v1.first.mac", for: .hosted)
        let http = StubHTTP()
        http.register(host: "hosted.test", StubURLProtocol.Response(status: 401, headers: [:], chunks: [Data("{}".utf8)]))
        http.answers { _, _ in
            if signedInAgain { _ = secrets.write(account, "v1.second.mac", "", "", nil, nil) }
            return false
        }
        #expect(try await HostedAccount.current(baseURL: "https://hosted.test", session: http.session()) == nil)
        #expect(http.allRequests.count == 1)
        #expect(secrets.read(account) == (signedInAgain ? "v1.second.mac" : nil))
    }

    @Test func aSignInWhileTheOldTokenIsBeingRemovedKeepsItsToken() async throws {
        let kept = APIKeys.keychain
        let account = Provider.hosted.rawValue
        try APIKeys.save("v1.first.mac", for: .hosted)
        let http = StubHTTP()
        http.answers { request, loading in
            let signingIn = request.url?.path == "/login"
            loading.load(StubURLProtocol.Response(status: signingIn ? 200 : 401, headers: [:], chunks: [Data((signingIn
                ? #"{"token": "v1.second.mac", "email": "li@example.com", "freeLimit": 200, "freeRemaining": 200, "credits": 0, "plan": "free"}"#
                : "{}").utf8)]))
            return true
        }
        let session = http.session()
        let signIn = Locked<Task<HostedAccount, any Error>?>(initialState: nil)
        var platform = Platform.current
        platform.secrets.delete = { account in
            let saved = DispatchSemaphore(value: 0)
            signIn.withLock {
                $0 = Task {
                    defer { saved.signal() }
                    return try await HostedAccount.signIn(idToken: "an-id-token", baseURL: "https://hosted.test", session: session)
                }
            }
            _ = saved.wait(timeout: .now() + 1)
            return kept.delete(account)
        }
        try await Platform.$override.withValue(platform) {
            #expect(try await HostedAccount.current(baseURL: "https://hosted.test", session: session) == nil)
            let second = try #require(signIn.withLock { $0 })
            _ = try await second.value
        }
        #expect(kept.read(account) == "v1.second.mac")
    }
}
