import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct AccountMailTests {
    static func answering(_ status: Int, _ body: String) -> StubHTTP {
        let http = StubHTTP()
        http.answers { _, loading in
            loading.load(StubURLProtocol.Response(status: status, headers: [:], chunks: [Data(body.utf8)]))
            return true
        }
        return http
    }

    static func signedIn(_ email: String?) -> String {
        #"{"token": "v1.first.mac", \#(email.map { #""email": "\#($0)", "# } ?? "")"freeLimit": 200, "freeRemaining": 200, "credits": 0, "plan": "free"}"#
    }

    static func withDefaults(_ body: () async throws -> Void) async throws {
        var platform = Platform.current
        platform.machineID = TestMac.id
        platform.defaults = MemoryKeyValueStore()
        try await Platform.$override.withValue(platform) { try await body() }
    }

    static func signIn(_ email: String?) async throws {
        let http = answering(200, signedIn(email))
        _ = try await HostedAccount.signIn(idToken: "an-id-token", baseURL: "https://hosted.test", session: http.session())
        withExtendedLifetime(http) {}
    }

    @Test func keptAtTheSignInAndForgottenAtTheSignOut() async throws {
        try await Self.withDefaults {
            #expect(AccountMail.kept == nil)
            try await Self.signIn("li@example.com")
            #expect(AccountMail.current() == "li@example.com")
            try HostedAccount.signOut()
            #expect(AccountMail.kept == nil)
        }
    }

    @Test func forgottenWhenTheServiceSaysSignedOut() async throws {
        try await Self.withDefaults {
            try await Self.signIn("li@example.com")
            let http = Self.answering(401, "{}")
            _ = try await HostedAccount.current(baseURL: "https://hosted.test", session: http.session())
            withExtendedLifetime(http) {}
            #expect(AccountMail.kept == nil)
        }
    }

    @Test(arguments: [true, false]) func forgottenWhenASuggestionIsRefusedAsSignedOut(signsInAgain: Bool) async throws {
        try await Self.withDefaults {
            try APIKeys.save("v1.old.mac", for: .hosted)
            AccountMail.keep("old@example.com")
            let r = InlineAnswerSessionTests().rig()
            r.start("Hello ")
            r.model.hold = true
            r.host.type("there")
            r.clock.advance(1)
            r.host.fireTimers { if case .autocomplete = $0 { true } else { false } }
            #expect(r.host.settle(timeout: 10) { r.model.isWaiting() })
            #expect(AccountMail.kept == "old@example.com")
            if signsInAgain { try await Self.signIn("li@example.com") }
            r.model.release(CloudAutocomplete.refuses(401, "signed out"))
            #expect(r.host.settle(timeout: signsInAgain ? 0.5 : 10) { r.store.cloudState().signedOut } == !signsInAgain)
            #expect(AccountMail.kept == (signsInAgain ? "li@example.com" : nil))
        }
    }

    @Test func forgottenOnceTheSignInItselfIsGone() async throws {
        try await Self.withDefaults {
            try await Self.signIn("li@example.com")
            try APIKeys.remove(.hosted)
            #expect(AccountMail.kept == "li@example.com")
            #expect(try await HostedAccount.current() == nil && AccountMail.kept == nil)
        }
    }

    @Test func fetchedForASignInFromBeforeItWasKept() async throws {
        try await Self.withDefaults {
            let (known, failing) = (Self.answering(200, Self.signedIn("li@example.com")), Self.answering(500, "{}"))
            await AccountMail.fetch(baseURL: "https://hosted.test", session: known.session())
            #expect(AccountMail.kept == nil, "not signed in: nothing is asked")
            try APIKeys.save("v1.first.mac", for: .hosted)
            await AccountMail.fetch(baseURL: "https://hosted.test", session: failing.session())
            #expect(AccountMail.kept == nil && APIKeys.keychainKey(.hosted) == "v1.first.mac")
            await AccountMail.fetch(baseURL: "https://hosted.test", session: known.session())
            withExtendedLifetime((known, failing)) {}
            #expect(AccountMail.current() == "li@example.com")
        }
    }

    @Test(arguments: [401, 500, 503]) func onlyARefusedSignInEndsWhenTheEmailIsLookedUp(_ status: Int) async throws {
        try await Self.withDefaults {
            try APIKeys.save("v1.old.mac", for: .hosted)
            let http = Self.answering(status, "{}")
            #expect(await !AccountMail.fetch(baseURL: "https://hosted.test", session: http.session()))
            withExtendedLifetime(http) {}
            #expect(APIKeys.keychainKey(.hosted) == (status == 401 ? nil : "v1.old.mac") && AccountMail.kept == nil)
        }
    }

    @Test func anAccountWithoutAnEmailGivesNone() async throws {
        try await Self.withDefaults {
            try await Self.signIn(nil)
            #expect(AccountMail.kept == "" && AccountMail.current() == nil)
        }
    }
}
