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
}
