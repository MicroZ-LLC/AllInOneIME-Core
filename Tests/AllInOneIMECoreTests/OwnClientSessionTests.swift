import AllInOneIMETestSupport
import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AllInOneIMECore

@Suite("The app's own clients share one session")
struct OwnClientSessionTests {
    static func same(_ first: URLSession, _ second: URLSession) -> Bool { first === second }

    @Test func twoOwnClientsHaveTheSameSession() {
        #expect(Self.same(BedrockClient().session, BedrockClient().session))
    }

    @Test func aChatClientOnItsDefaultsUsesTheOwnClientsSession() {
        #expect(Self.same(ChatClient().session, BedrockClient().session))
    }

    @Test func aConverterOnItsDefaultsUsesTheOwnClientsSession() {
        #expect(Self.same(Converter().client.session, BedrockClient().session))
    }

    @Test func twoConvertersShareOneSession() {
        #expect(Self.same(Converter().client.session, Converter().client.session))
    }

    @Test func aClientOnASessionOfItsOwnKeepsIt() {
        let own = StubURLProtocol.session()
        #expect(Self.same(BedrockClient(session: own).session, own))
        #expect(!Self.same(BedrockClient(session: own).session, BedrockClient().session))
    }
}
