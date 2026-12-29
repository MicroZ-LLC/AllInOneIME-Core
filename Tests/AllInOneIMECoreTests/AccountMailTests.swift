import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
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

    @Test func forgottenWhenASuggestionIsRefusedAsSignedOut() async throws {
        try await Self.withDefaults {
            try await Self.signIn("li@example.com")
            let host = InlineAnswerSessionTests().rig().host
            host.session.autocompleteUpdate(.answered(.failure(ProviderError.quotaExhausted), request: 0))
            #expect(AccountMail.kept == "li@example.com")
            host.session.autocompleteUpdate(.answered(.failure(ProviderError.signedOut), request: 0))
            #expect(AccountMail.kept == nil)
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

    @Test func anAccountWithoutAnEmailGivesNone() async throws {
        try await Self.withDefaults {
            try await Self.signIn(nil)
            #expect(AccountMail.kept == "" && AccountMail.current() == nil)
        }
    }
}
