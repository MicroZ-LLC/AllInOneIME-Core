import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: the route that won goes first for a while", MemorySecrets())
struct HostedRoutesPreferenceAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan

    static func japanWon(_ rig: HostedRoutesRig) async {
        rig.network.reply(main, .never)
        rig.network.reply(japan, .says("second"))
        let call = rig.chat()
        await rig.clock.advance(to: rig.clock.now + 5.3)
        #expect(call.text == "second")
        #expect(rig.sent.count == 2)
    }

    @Test func aWinLastsTenMinutes() async throws {
        let rig = await HostedRoutesRig()
        await Self.japanWon(rig)
        for (time, origin) in [(10.0, Self.japan), (605.2, Self.japan), (606, Self.main)] {
            await rig.clock.advance(to: time)
            #expect(try await rig.startOfNextChat() == origin, "at \(time)")
        }
    }

    @Test func aWinCountsForEveryKindOfCall() async throws {
        try APIKeys.save(HostedRoutesRig.token, for: .hosted)
        let rig = await HostedRoutesRig()
        await Self.japanWon(rig)
        rig.network.reply(Self.japan, .says("hello"), .answers(200, HostedRoutesRig.account), .answers(503, "down"))
        _ = rig.chat(.complete)
        await rig.clock.advance(to: 7)
        let me = rig.me()
        await rig.clock.advance(to: 8)
        #expect(me.value??.email == "li@example.com")
        let signIn = rig.signIn()
        await rig.clock.advance(to: 9)
        #expect(signIn.providerError != nil)
        #expect(rig.sent.dropFirst(2).map(\.url) == ["/complete", "/me", "/login"].map { Self.japan + $0 })
    }

    @Test func aWinIsForgottenByANewProcessAndIsInNoFile() async throws {
        let file = TestScratch.temporary("hosted-routes-\(UUID().uuidString)/cloud-routes.json")
        let rig = await HostedRoutesRig([Self.main, Self.japan], file: file)
        let before = try Data(contentsOf: file)
        await Self.japanWon(rig)
        #expect(try Data(contentsOf: file) == before)
        #expect(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path) == [file.lastPathComponent])
        let restarted = HostedRoutesRig.routing(rig.network, rig.publisher.list(file: file))
        rig.network.reply(Self.main, .says("again"))
        let call = rig.chat(client: rig.client(restarted))
        await rig.clock.advance(to: 7)
        #expect(call.text == "again" && rig.hosts.last == Self.main)
    }

    @Test func aRouteNoLongerListedIsNotPreferred() async throws {
        let rig = await HostedRoutesRig()
        rig.publisher.publish(.list([Self.main]))
        await rig.clock.advance(to: 6 * 3600 - 10)
        await Self.japanWon(rig)
        await rig.clock.advance(to: 6 * 3600)
        #expect(try await rig.startOfNextChat() == Self.japan)
        #expect(await Timing.eventually { rig.routing.list.current.origins == [Self.main] })
        #expect(try await rig.startOfNextChat() == Self.main)
    }

    @Test func theLastRoutesNextIsTheFirst() async throws {
        let rig = await HostedRoutesRig()
        await Self.japanWon(rig)
        rig.network.reply(Self.japan, .never)
        rig.network.reply(Self.main, .says("back"))
        await rig.clock.advance(to: 10)
        let call = rig.chat()
        await rig.clock.advance(to: 20)
        #expect(call.text == "back")
        #expect(rig.hosts.suffix(2) == [Self.japan, Self.main])
        #expect(rig.times.suffix(2) == [10, 15])
        #expect(try await rig.startOfNextChat() == Self.main)
    }

    @Test(arguments: [(200, true), (402, true), (401, false), (400, false), (403, false), (404, false), (429, false), (500, false)])
    func onlyAGoodAnswerIsPreferred(status: Int, isPreferred: Bool) async throws {
        let rig = await HostedRoutesRig()
        rig.network.reply(Self.main, .never)
        rig.network.reply(Self.japan, status == 200 ? .says("hello") : .answers(status, "{}"))
        _ = rig.chat()
        await rig.clock.advance(to: 6)
        #expect(rig.sent.count == 2)
        #expect(try await rig.startOfNextChat() == (isPreferred ? Self.japan : Self.main))
    }

    @Test func todaysHostsRefusalOfTheTokenIsAGoodAnswer() async throws {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .never)
        rig.network.reply(Self.main, .answers(401, "{}"))
        let call = rig.chat()
        await rig.clock.advance(to: 6)
        #expect(call.providerError == .signedOut)
        #expect(try await rig.startOfNextChat() == Self.main)
    }

    @Test func aFastErrorDoesNotMakeARoutePreferred() async throws {
        let rig = await HostedRoutesRig([Self.japan, Self.main])
        rig.network.reply(Self.japan, .fails(.networkConnectionLost, after: 0.1))
        rig.network.reply(Self.main, .says("hello"))
        _ = rig.chat()
        await rig.clock.advance(to: 1)
        rig.network.reply(Self.main, .answers(500, "{}"))
        let failed = rig.chat()
        await rig.clock.advance(to: 2)
        #expect(failed.providerError != nil && rig.sent.count == 3)
        await rig.clock.advance(to: 602)
        #expect(try await rig.startOfNextChat() == Self.japan)
    }

    @Test(arguments: [false, true])
    func aWinOverASendThatHadLittleTimeIsNotRemembered(otherFailed: Bool) async throws {
        let rig = await HostedRoutesRig()
        await Self.japanWon(rig)
        await rig.clock.advance(to: 500)
        rig.network.reply(Self.japan, .says("slow", after: 5.2))
        rig.network.reply(Self.main, otherFailed ? .fails(.cannotConnectToHost, after: 0.1) : .never)
        let call = rig.chat()
        await rig.clock.advance(to: 510)
        #expect(call.text == "slow")
        #expect(rig.hosts.suffix(2) == [Self.japan, Self.main])
        await rig.clock.advance(to: 700)
        #expect(try await rig.startOfNextChat() == (otherFailed ? Self.japan : Self.main))
    }

    static func owned() -> RenewingSession {
        RenewingSession { URLSession(configuration: .ephemeral, delegate: $0, delegateQueue: nil) }
    }

    @Test(arguments: [[HostedRoutesRig.main], [HostedRoutesRig.main, HostedRoutesRig.japan]])
    func aSilentSendsSessionIsLeftWhenTheSecondWins(origins: [String]) async throws {
        let rig = await HostedRoutesRig(origins)
        let client = ChatClient(bedrock: BedrockClient(sessions: Self.owned(), hosted: rig.routing))
        rig.network.reply(Self.main, .never, .says("hello"))
        rig.network.reply(Self.japan, .says("hello"))
        for time in [6.0, 7] {
            let call = rig.chat(client: client)
            await rig.clock.advance(to: time)
            #expect(call.text == "hello")
        }
        #expect(rig.sent.count == 3)
        #expect(rig.sent[2].session != rig.sent[0].session)
    }

    @Test func aStreamOnTheSessionLeftIsNotCut() async throws {
        let rig = await HostedRoutesRig([Self.main])
        let client = ChatClient(bedrock: BedrockClient(sessions: Self.owned(), hosted: rig.routing))
        let pieces = [(1.0, HostedRoutesReply.Piece.text(HostedRoutesReply.line("one "))), (10, .text(HostedRoutesReply.line("two") + HostedRoutesReply.stop)), (10, .end)]
        rig.network.reply(Self.main, .streams(headersAfter: 0.5, pieces), .never, .says("hello"))
        let streaming = rig.chat(client: client)
        await rig.clock.advance(to: 1)
        let silent = rig.chat(client: client)
        await rig.clock.advance(to: 7)
        #expect(silent.text == "hello")
        #expect(rig.sent[0].session == rig.sent[1].session)
        await rig.clock.advance(to: 20)
        #expect(streaming.text == "one two" && streaming.error == nil)
    }

    @Test func aSessionThatAnswersIsKept() async throws {
        let rig = await HostedRoutesRig([Self.main])
        let client = ChatClient(bedrock: BedrockClient(sessions: Self.owned(), hosted: rig.routing))
        rig.network.reply(Self.main, .says("hello"))
        for time in [1.0, 2] {
            _ = rig.chat(client: client)
            await rig.clock.advance(to: time)
        }
        #expect(rig.sent.count == 2 && rig.sent[0].session == rig.sent[1].session)
    }
}
