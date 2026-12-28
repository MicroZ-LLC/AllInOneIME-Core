import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: the account and signing in", MemorySecrets())
struct HostedRoutesAccountAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan
    static let signedIn = #"{"token":"v1.second.mac","email":"li@example.com","freeLimit":200,"freeRemaining":200,"credits":0,"plan":"free"}"#
    static var stored: String? { APIKeys.keychain.read(Provider.hosted.rawValue) }

    static func rig(_ origins: [String] = [main, japan]) async throws -> HostedRoutesRig {
        try APIKeys.save(HostedRoutesRig.token, for: .hosted)
        return await HostedRoutesRig(origins)
    }

    @Test func aSilentAccountIsAskedForOnTheNextRoute() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .answers(200, HostedRoutesRig.account))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(call.value??.email == "li@example.com" && call.endedAt == 5.3)
        #expect(rig.sent.map(\.url) == [Self.main + "/me", Self.japan + "/me"])
        #expect(rig.times == [0, 5] && rig.cancels == [5.3, nil])
        #expect(rig.sent.allSatisfy { $0.request.httpMethod == "GET" && $0.body.isEmpty })
        #expect(rig.sent.map { $0.header("X-AIO-Attempt") } == ["first", "second"])
        #expect(rig.sent[0].header("X-AIO-Request") != nil && rig.sent[0].header("X-AIO-Request") == rig.sent[1].header("X-AIO-Request"))
        for sent in rig.sent {
            let headers = (sent.request.allHTTPHeaderFields ?? [:]).filter { !$0.key.lowercased().hasPrefix("x-aio-") }
            #expect(headers == ["Content-Type": "application/json", "Authorization": "Bearer " + HostedRoutesRig.token])
        }
    }

    @Test func aSilentAccountEndsAfterTwentySeconds() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .never)
        let call = rig.me()
        await rig.clock.advance(to: 200)
        #expect(call.urlError == .timedOut && call.endedAt == 20)
        #expect(Self.stored == HostedRoutesRig.token)
    }

    @Test func anAccountThatBreaksOffIsNotAskedForAgain() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .streams(headersAfter: 1, [(3, .fails(.networkConnectionLost))]))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1 && call.urlError == .networkConnectionLost)
    }

    @Test func todaysHostSignsOut() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .answers(401, "{}"))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1)
        #expect(call.endedAt != nil && call.error == nil && call.value == .some(nil))
        #expect(Self.stored == nil)
    }

    @Test(arguments: [[HostedRoutesRig.japan, HostedRoutesRig.main], [HostedRoutesRig.japan, HostedRoutesRig.third, HostedRoutesRig.main], [HostedRoutesRig.japan]])
    func anotherHostsRefusalIsCheckedWithTodaysHost(origins: [String]) async throws {
        let rig = try await Self.rig(origins)
        rig.network.reply(Self.japan, .answers(401, "{}", after: 0.2))
        rig.network.reply(Self.main, .answers(200, HostedRoutesRig.account))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.japan, Self.main] && rig.times == [0, 0.2])
        #expect(call.value??.email == "li@example.com")
        #expect(Self.stored == HostedRoutesRig.token)
    }

    @Test func bothHostsRefusalSignsOut() async throws {
        let rig = try await Self.rig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(401, "{}"))
        rig.network.reply(Self.main, .answers(401, "{}"))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2 && call.endedAt != nil && call.error == nil && call.value == .some(nil))
        #expect(Self.stored == nil)
    }

    @Test(arguments: [false, true])
    func anotherHostsRefusalNeverSignsOutAlone(mainIsFirst: Bool) async throws {
        let rig = try await Self.rig(mainIsFirst ? [Self.main, Self.japan] : [Self.japan, Self.main])
        rig.network.reply(Self.main, .fails(.networkConnectionLost, after: 0.2))
        rig.network.reply(Self.japan, .answers(401, "{}"))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2 && call.error != nil)
        #expect(Self.stored == HostedRoutesRig.token)
    }

    @Test func aRefusalWhileTodaysHostIsStillSilentWaitsForIt() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .answers(200, HostedRoutesRig.account, after: 9))
        rig.network.reply(Self.japan, .answers(401, "{}"))
        let call = rig.me()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 2 && call.endedAt == 9 && call.value??.email == "li@example.com")
        #expect(Self.stored == HostedRoutesRig.token)
    }

    @Test func aNewSignInMeanwhileIsAskedForInACallOfItsOwn() async throws {
        let rig = try await Self.rig()
        rig.network.reply(Self.main, .answers(401, "{}", after: 1), .never)
        rig.network.reply(Self.japan, .answers(200, HostedRoutesRig.account))
        let call = rig.me()
        await rig.clock.advance(to: 0.5)
        try APIKeys.save("v1.second.mac", for: .hosted)
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.main, Self.main, Self.japan] && rig.times == [0, 1, 6])
        #expect(rig.sent.map { $0.header("Authorization") } == ["Bearer " + HostedRoutesRig.token, "Bearer v1.second.mac", "Bearer v1.second.mac"])
        #expect(rig.sent[0].header("X-AIO-Request") != rig.sent[1].header("X-AIO-Request"))
        #expect(call.value??.email == "li@example.com" && Self.stored == "v1.second.mac")
    }

    @Test(arguments: [URLError.Code.cannotFindHost, .cannotConnectToHost, .dnsLookupFailed])
    func aSignInThatWasSurelyNotSentUsesTheNextRoute(code: URLError.Code) async throws {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(code))
        rig.network.reply(Self.japan, .answers(200, Self.signedIn))
        let call = rig.signIn()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.map(\.url) == [Self.main + "/login", Self.japan + "/login"] && rig.times == [0, 0.2])
        #expect(rig.sent[0].request.httpBody == rig.sent[1].request.httpBody && rig.sent[0].body.contains("an-id-token"))
        #expect(rig.sent.allSatisfy { $0.header("X-AIO-Attempt") == nil })
        #expect(call.value?.email == "li@example.com")
        #expect(Self.stored == "v1.second.mac")
        #expect(try APIKeys.load(.hosted, for: try #require(HostedService.host)) == "v1.second.mac")
    }

    @Test(arguments: [URLError.Code.timedOut, .networkConnectionLost, .secureConnectionFailed, .notConnectedToInternet, .cancelled])
    func aSignInThatMayHaveBeenSentIsNotSentAgain(code: URLError.Code) async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(code))
        let call = rig.signIn()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1 && call.urlError == code)
    }

    @Test(arguments: [500, 502, 503, 504, 401])
    func aSignInsStatusIsAnAnswerFromAnyHost(status: Int) async {
        for origins in [[Self.main, Self.japan], [Self.japan, Self.main]] {
            let rig = await HostedRoutesRig(origins)
            rig.network.reply(origins[0], .answers(status, "down"))
            let call = rig.signIn()
            await rig.clock.advance(to: 60)
            #expect(rig.hosts == [origins[0]])
            #expect(call.providerError == HTTPProviders.httpError(provider: .hosted, status: status, body: Array("down".utf8)))
        }
    }

    @Test func aSlowSignInIsNotSentAgain() async {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .answers(200, Self.signedIn, after: 14))
        let call = rig.signIn()
        await rig.clock.advance(to: 60)
        #expect(rig.sent.count == 1 && call.value?.email == "li@example.com" && call.endedAt == 14)
    }

    @Test func aReportAndTheSignInPageAreAskedAsBefore() async throws {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        await #expect(throws: (any Error).self) { try await ReportDelivery.send(ReportMessage(title: "t", body: "b"), session: rig.session) }
        await #expect(throws: (any Error).self) { try await HostedSignIn().idToken(for: "a-code", session: rig.session) }
        let asked = rig.stub.allRequests
        #expect(asked.map { $0.url?.absoluteString } == [Self.main + "/report", "https://\(HostedService.authDomain)/oauth2/token"])
        for request in asked {
            #expect(request.value(forHTTPHeaderField: "X-AIO-Attempt") == nil && request.value(forHTTPHeaderField: "X-AIO-Request") == nil)
        }
        #expect(rig.sent.isEmpty)
    }
}
