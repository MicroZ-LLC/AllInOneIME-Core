import Foundation
import Testing
@testable import AllInOneIMECore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct RenewingSessionRuleAcceptanceTests {
    struct Rig {
        let made: Locked<Int>
        let clock: Uptime
        let client: BedrockClient

        init(patience: TimeInterval = RenewingSession.patience) {
            let made = Locked(initialState: 0), clock = Uptime()
            (self.made, self.clock) = (made, clock)
            let origins = WarmOrigins(file: nil)
            origins.remember(RenewingSessionRuleAcceptanceTests.origin + ":443")
            client = BedrockClient(sessions: RenewingSession(patience: patience) { delegate in
                made.withLock { $0 += 1 }
                return URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
            }, warmth: ConnectionWarmth(succeeded: origins, now: { clock.now }))
        }

        var sessionsMade: Int { made.withLock { $0 } }

        func timeOut(_ limit: TimeInterval, on session: URLSession? = nil) {
            RenewingSession.silent(session ?? client.session, .timedOut(limit))
        }

        func cancel(after silence: TimeInterval, on session: URLSession? = nil) {
            RenewingSession.silent(session ?? client.session, .cancelled(silence))
        }
    }

    static let origin = "https://bedrock-runtime.us-east-1.amazonaws.com"

    @Test func thePatienceIsFiveSecondsAndAnOldSessionLivesTenMinutes() {
        #expect(RenewingSession.patience == 5 && RenewingSession.oldSessionLife == 600)
    }

    @Test(arguments: [(15.0, true), (5.0, true), (4.0, false)])
    func oneTimeOutLeavesTheSessionWhenItsLimitIsFiveSecondsOrMore(_ limit: TimeInterval, _ leaves: Bool) throws {
        let rig = Rig(), first = rig.client.session
        rig.timeOut(limit)
        #expect((rig.client.session !== first) == leaves && rig.sessionsMade == (leaves ? 2 : 1))
    }

    @Test func twoShortTimeOutsInARowLeaveAndTheNewSessionStartsAtZero() throws {
        let rig = Rig(), first = rig.client.session
        rig.timeOut(4)
        #expect(rig.client.session === first)
        rig.timeOut(4)
        let second = rig.client.session
        #expect(second !== first && rig.sessionsMade == 2)
        rig.timeOut(4)
        #expect(rig.client.session === second)
    }

    @Test func anAnswerBetweenTwoTimeOutsStartsTheSumAgain() throws {
        let rig = Rig(), first = rig.client.session
        for _ in 0..<5 {
            rig.timeOut(4)
            RenewingSession.heard(first)
        }
        #expect(rig.client.session === first)
        rig.timeOut(4)
        rig.timeOut(4)
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test func aCancelLeavesOnlyAfterFiveSecondsWithoutAByte() throws {
        let rig = Rig(), first = rig.client.session
        for _ in 0..<100 { rig.cancel(after: 4.9) }
        #expect(rig.client.session === first && rig.sessionsMade == 1)
        rig.cancel(after: 5)
        #expect(rig.client.session !== first && rig.sessionsMade == 2)
    }

    @Test func aQuickCancelAddsNothingToTheSum() throws {
        let rig = Rig(), first = rig.client.session
        rig.timeOut(4)
        for _ in 0..<10 { rig.cancel(after: 1) }
        #expect(rig.client.session === first)
    }

    @Test func failuresOfAnOldSessionChangeNothing() throws {
        let rig = Rig(), first = rig.client.session
        for _ in 0..<4 { rig.timeOut(15, on: first) }
        let second = rig.client.session
        #expect(second !== first && rig.sessionsMade == 2)
        rig.timeOut(15, on: first)
        rig.timeOut(4, on: first)
        rig.cancel(after: 30, on: first)
        rig.timeOut(4)
        #expect(rig.client.session === second && rig.sessionsMade == 2)
    }

    @Test func aSessionGivenToTheClientIsKeptForGood() {
        let session = URLSession(configuration: .ephemeral)
        let client = BedrockClient(session: session)
        for _ in 0..<3 {
            RenewingSession.silent(client.session, .timedOut(30))
            RenewingSession.silent(client.session, .cancelled(30))
        }
        #expect(client.session === session)
    }

    @Test func aNewSessionKeepsToTheNinetySecondsBetweenTwoWarmUps() throws {
        let rig = Rig(), first = rig.client.session, url = try #require(URL(string: Self.origin))
        let target = WarmTarget(provider: .bedrock, address: "us-east-1")
        #expect(rig.client.warmth.due(url))
        rig.clock.advance(10)
        rig.timeOut(ConnectionWarmth.timeout)
        #expect(rig.client.session !== first)
        let converter = Converter(client: rig.client, loadConfig: { .default })
        #expect(rig.client.warmth.ready(url) == nil && converter.warmHead(for: target) == nil && !rig.client.warmth.due(url))
        rig.clock.advance(79)
        #expect(rig.client.warmth.ready(url) == nil && !rig.client.warmth.due(url), "89 seconds after the last request")
        rig.clock.advance(1)
        #expect(rig.client.warmth.ready(url) != nil && rig.client.warmth.due(url), "90 seconds after the last request")
    }

    @Test func aRequestBeforeTheSessionWasLeftStillHoldsTheWarmUpBack() throws {
        let rig = Rig(), url = try #require(URL(string: Self.origin))
        rig.client.warmth.sending(to: url.appendingPathComponent("model/test/converse"))
        rig.cancel(after: 6)
        #expect(!rig.client.warmth.due(url))
        rig.clock.advance(ConnectionWarmth.idle)
        #expect(rig.client.warmth.due(url))
    }
}
