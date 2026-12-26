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
        let http = StubHTTP(), asked = Locked(initialState: 0)
        http.answers { _, loading in
            let first = asked.withLock { count -> Bool in
                count += 1
                return count == 1
            }
            if first, signedInAgain { _ = secrets.write(account, "v1.second.mac", "", "", nil, nil) }
            loading.load(StubURLProtocol.Response(status: first ? 401 : 200, headers: [:], chunks: [Data((first
                ? "{}" : #"{"email": "li@example.com", "freeLimit": 200, "freeRemaining": 150, "credits": 0, "plan": "free"}"#).utf8)]))
            return true
        }
        let found = try await HostedAccount.current(baseURL: "https://hosted.test", session: http.session())
        #expect(found?.email == (signedInAgain ? "li@example.com" : nil))
        #expect(asked.withLock { $0 } == (signedInAgain ? 2 : 1))
        #expect(secrets.read(account) == (signedInAgain ? "v1.second.mac" : nil))
    }

    @Test func aSignInWhoseAccountCantBeReadKeepsTheOldToken() async throws {
        try APIKeys.save("v1.first.mac", for: .hosted)
        let http = StubHTTP()
        http.answers { _, loading in
            loading.load(StubURLProtocol.Response(status: 200, headers: [:], chunks: [Data(#"{"token": "v1.second.mac"}"#.utf8)]))
            return true
        }
        await #expect(throws: (any Error).self) {
            try await HostedAccount.signIn(idToken: "an-id-token", baseURL: "https://hosted.test", session: http.session())
        }
        #expect(APIKeys.keychain.read(Provider.hosted.rawValue) == "v1.first.mac")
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
