import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: who gets the token and the text", MemorySecrets())
struct HostedRoutesSecurityAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan
    static let token = HostedRoutesRig.token

    static func everyCall(_ rig: HostedRoutesRig) async {
        _ = rig.chat()
        _ = rig.chat(.complete)
        _ = rig.me()
        _ = rig.signIn()
        await rig.clock.advance(to: rig.clock.now + 60)
    }

    @Test(arguments: HostedRoutesListAcceptanceTests.badEntries.filter { !$0.isEmpty } + HostedRoutesListAcceptanceTests.badHosts.map { "https://" + $0 })
    func nothingIsSentToAHostThatIsNotOurs(entry: String) async throws {
        try APIKeys.save(Self.token, for: .hosted)
        let rig = await HostedRoutesRig([entry, HostedRoutesRig.third, Self.main])
        await Self.everyCall(rig)
        #expect(rig.sent.count >= 7)
        #expect(Set(rig.hosts) == [HostedRoutesRig.third, Self.main])
        #expect(rig.stub.allRequests.isEmpty)
    }

    @Test(arguments: [301, 302, 307, 308])
    func aRedirectIsNotFollowed(status: Int) async {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        var reply = HostedRoutesReply.answers(status, "")
        reply.headers["Location"] = "https://evil.com/chat"
        rig.network.reply(Self.japan, reply)
        let call = rig.chat()
        await rig.clock.advance(to: 60)
        #expect(rig.hosts == [Self.japan])
        #expect(call.providerError == HTTPProviders.httpError(provider: .hosted, status: status, body: []))
    }

    @Test func theKeyIsAskedForByTodaysHostOnly() async {
        let rig = await HostedRoutesRig([Self.japan, Self.main]), asked = Locked<[String]>(initialState: [])
        rig.network.reply(Self.japan, .says("hello"))
        let call = rig.chat { provider, host in
            asked.withLock { $0.append("\(provider.rawValue) \(host)") }
            return Self.token
        }
        await rig.clock.advance(to: 1)
        #expect(call.text == "hello" && rig.hosts == [Self.japan])
        #expect(asked.withLock { $0 } == ["hosted \(HostedService.host ?? "")"])
    }

    @Test func aKeyStaysBoundToTodaysHost() async throws {
        try APIKeys.save(Self.token, for: .hosted)
        #expect(APIKeys.savedHost(.hosted) == nil)
        for origins in [[Self.japan, Self.main], [Self.main, Self.japan]] {
            let rig = await HostedRoutesRig(origins)
            rig.network.reply(origins[0], .says("hello"))
            let call = rig.chat { try APIKeys.load($0, for: $1) }
            await rig.clock.advance(to: 1)
            #expect(call.text == "hello" && call.error == nil && rig.hosts == [origins[0]])
            #expect(APIKeys.savedHost(.hosted) == HostedService.host)
        }
    }

    @Test func aSignInAnsweredElsewhereSavesTheKeyForTodaysHost() async throws {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(200, HostedRoutesAccountAcceptanceTests.signedIn))
        let call = rig.signIn()
        await rig.clock.advance(to: 1)
        #expect(call.value?.email == "li@example.com" && rig.hosts == [Self.japan])
        #expect(try APIKeys.load(.hosted, for: try #require(HostedService.host)) == "v1.second.mac")
    }

    @Test func anAddressOfTheUsersOwnHasNoRoutes() async throws {
        try APIKeys.save(Self.token, for: .hosted)
        let own = "https://svc.test"
        let rig = await HostedRoutesRig(), clock = rig.clock
        let publisher = HostedRoutesPublisher(clock: clock, .list([Self.japan]))
        let routing = HostedRoutesRig.routing(rig.network, publisher.list()), session = rig.session
        let received = Locked<[URLRequest]>(initialState: [])
        rig.stub.answers { request, _ in
            received.withLock { $0.append(request) }
            return true
        }
        let calls = [HostedCall.chat, .complete].map { kind in
            HostedRoutesCall<Void>(clock: clock) { _ in
                let request = URLRequest(url: try #require(URL(string: own + kind.path)), timeoutInterval: 15)
                _ = try await routing.opener(kind, baseURL: own)(request, session)
            }
        }
        let me = HostedRoutesCall(clock: clock) { _ in try await HostedAccount.current(baseURL: own, session: session, routing: routing) }
        let signIn = HostedRoutesCall(clock: clock) { _ in
            try await HostedAccount.signIn(idToken: "an-id-token", baseURL: own, session: session, routing: routing)
        }
        #expect(await Timing.eventually { received.withLock { $0.count } == 4 })
        await clock.advance(to: 10)
        let asked = received.withLock { $0 }
        #expect(Set(asked.compactMap { $0.url?.absoluteString }) == Set(["/chat", "/complete", "/me", "/login"].map { own + $0 }))
        #expect(asked.count == 4)
        #expect(asked.allSatisfy { $0.value(forHTTPHeaderField: "X-AIO-Attempt") == nil && $0.value(forHTTPHeaderField: "X-AIO-Request") == nil })
        #expect(rig.sent.isEmpty && publisher.asked.isEmpty)
        for call in calls { call.cancel() }
        me.cancel()
        signIn.cancel()
    }

    @Test(arguments: [HostedService.baseURL + "/", "https://" + (HostedService.host ?? "").uppercased(), " " + HostedService.baseURL + " "])
    func todaysAddressWrittenAnotherWayHasRoutes(baseURL: String) async throws {
        try APIKeys.save(Self.token, for: .hosted)
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, .answers(200, HostedRoutesRig.account))
        let call = rig.me(baseURL: baseURL)
        await rig.clock.advance(to: 60)
        #expect(rig.sent.map(\.url) == [Self.main + "/me", Self.japan + "/me"])
        #expect(call.value??.email == "li@example.com")
    }

    static let echoes = [
        token, token.replacingOccurrences(of: "T", with: "\\u0054"), token.map { String(format: "%%%02X", $0.asciiValue ?? 0) }.joined(),
        "Bearer " + token,
    ]

    static func holdsToken(_ text: String, _ secret: String = token) -> Bool {
        let readable = [text, text.removingPercentEncoding ?? text, text.replacingOccurrences(of: "\\u0054", with: "T")]
        return readable.contains { $0.contains(secret.prefix(16)) || $0.contains(secret.suffix(16)) }
    }

    static func expectMasked(_ error: (any Error)?, _ secret: String = token, sourceLocation: SourceLocation = #_sourceLocation) {
        let text = "\(String(describing: error)) \(error?.localizedDescription ?? "")"
        #expect(error != nil, sourceLocation: sourceLocation)
        #expect(text.contains("***"), "\(text)", sourceLocation: sourceLocation)
        #expect(!holdsToken(text, secret), "\(text)", sourceLocation: sourceLocation)
    }

    @Test(arguments: echoes)
    func aTokenEchoedByEitherHostIsMasked(echo: String) async throws {
        try APIKeys.save(Self.token, for: .hosted)
        let body = HostedRoutesReply.serviceError("Bad", message: "no " + echo + " here")
        for origins in [[Self.main, Self.japan], [Self.japan, Self.main]] {
            let rig = await HostedRoutesRig(origins)
            rig.network.reply(origins[0], .answers(500, body))
            let first = rig.chat(), account = rig.me()
            await rig.clock.advance(to: 1)
            Self.expectMasked(first.error)
            Self.expectMasked(account.error)
            rig.network.reply(origins[0], .fails(.networkConnectionLost))
            rig.network.reply(origins[1], .answers(500, body))
            let second = rig.chat()
            await rig.clock.advance(to: 2)
            Self.expectMasked(second.error)
            #expect(rig.sent.count == 4)
        }
    }

    @Test(arguments: echoes)
    func aTokenInAGatewaysPageOrTheStreamIsMasked(echo: String) async {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(503, "<p>\(echo)</p>", type: "text/html"))
        rig.network.reply(Self.main, .fails(.cannotConnectToHost))
        let page = rig.chat()
        await rig.clock.advance(to: 1)
        #expect(rig.sent.count == 2)
        Self.expectMasked(page.error)
        let event = "data: " + HostedRoutesReply.serviceError("Bad", message: echo) + "\n\n"
        rig.network.reply(Self.japan, .fails(.cannotConnectToHost))
        rig.network.reply(Self.main, .streams(headersAfter: 0.1, [(0.2, .text(HostedRoutesReply.line("some"))), (0.3, .text(event)), (0.3, .end)]))
        let stream = rig.chat()
        await rig.clock.advance(to: 2)
        #expect(stream.text == "some")
        Self.expectMasked(stream.error)
    }

    @Test func theSignInsTokenIsMaskedOnTheSecondRouteToo() async {
        let idToken = "header.PAYLOADnotreal0123456789.signature"
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .fails(.cannotFindHost))
        rig.network.reply(Self.japan, .answers(500, HostedRoutesReply.serviceError("Bad", message: "no " + idToken)))
        let call = rig.signIn(idToken: idToken)
        await rig.clock.advance(to: 1)
        #expect(rig.sent.count == 2)
        Self.expectMasked(call.error, idToken)
    }

    @Test func nothingOfACallIsLogged() async throws {
        try APIKeys.save(Self.token, for: .hosted)
        let lines = Locked<[String]>(initialState: [])
        let stop = CoreLog.listen { line in lines.withLock { $0.append(line) } }
        defer { stop() }
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .answers(503, Self.token), .never, .answers(401, "{}"), .fails(.cannotFindHost))
        rig.network.reply(Self.main, .fails(.networkConnectionLost), .says("hello"), .answers(500, Self.token))
        for _ in 0..<2 { await Self.everyCall(rig) }
        let requests = rig.sent.compactMap { $0.header("X-AIO-Request") }
        #expect(requests.count >= 6)
        let secrets = [Self.token, HostedRoutesRig.typed, "an-id-token"] + requests
        #expect(!lines.withLock { $0 }.contains { line in secrets.contains { line.contains($0) } })
    }
}
