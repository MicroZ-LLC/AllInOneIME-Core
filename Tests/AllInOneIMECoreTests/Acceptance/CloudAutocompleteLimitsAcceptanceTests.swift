import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteLimitsAcceptanceTests {
    static let usedUp = CloudAutocomplete.refuses(402, "autocomplete_quota")
    static let signedOut = CloudAutocomplete.refuses(401, "unauthorized")
    static let answer = CloudAutocomplete.answers(" tomorrow at noon.")
    static let second = "The other thing is that"
    static let third = "My last point about it"

    static func expectClosed(_ rig: CloudAutocompleteRig, after count: Int, _ why: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let reads = rig.host.fieldReads
        rig.writeInANewField(second)
        #expect(rig.nothingGoes(beyond: count), "\(why): \(rig.paths)", sourceLocation: sourceLocation)
        #expect(rig.host.fieldReads == reads, "\(why): the field is read for nothing", sourceLocation: sourceLocation)
        expectSilent(rig, why, sourceLocation: sourceLocation)
    }

    static func expectSilent(_ rig: CloudAutocompleteRig, _ why: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(rig.host.ghost == nil && rig.host.noticeAlone == nil, "\(why): \(rig.host.noticeAlone ?? "a suggestion")", sourceLocation: sourceLocation)
        #expect(rig.model.requests.isEmpty, "\(why): this Mac's model stands in", sourceLocation: sourceLocation)
        #expect(!rig.paths.contains("/chat"), "\(why): \(rig.paths)", sourceLocation: sourceLocation)
    }

    @Test func r6_usedUpNothingMoreGoesUntilTheNextMidnightUTC() async {
        await withInterfaceLanguage("en") {
            let wall = FixedWallClock(CloudAutocomplete.afternoon)
            CloudAutocomplete.onMac(clock: wall) {
                let rig = CloudAutocompleteRig(answers: [Self.usedUp, Self.answer])
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.store.cloudState() == .init(usedUp: true))
                Self.expectSilent(rig, "used up")
                Self.expectClosed(rig, after: 1, "right after it")
                wall.now = CloudAutocomplete.midnightUTC.addingTimeInterval(-1)
                rig.clock.advance(7 * 3600)
                Self.expectClosed(rig, after: 1, "a second before midnight UTC")
                wall.now = CloudAutocomplete.midnightUTC.addingTimeInterval(1)
                #expect(rig.store.cloudState() == .init())
                rig.writeInANewField(Self.third)
                #expect(rig.paths == ["/complete", "/complete"] && rig.host.ghost == " tomorrow at noon.")
            }
        }
    }

    @Test func r6_usedUpTheSwitchStaysOnAndSaysIt() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [Self.usedUp])
                rig.write()
                let config = rig.config.withLock { $0 }
                let state = Autocomplete.switchState(config, asks: config, signedIn: true, cloud: rig.store.cloudState())
                #expect(state == .init(on: true, available: true, reason: .usedUp), "\(state)")
                #expect(config.autocomplete && config.cloudAutocompleteAllowed, "neither the switch nor the consent changes")
            }
        }
    }

    @Test func r6_signedOutByTheServiceNothingMoreGoesUntilASignIn() async {
        await withInterfaceLanguage("en") {
            let wall = FixedWallClock(CloudAutocomplete.afternoon)
            CloudAutocomplete.onMac(clock: wall) {
                let rig = CloudAutocompleteRig(answers: [Self.signedOut, Self.answer])
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.store.cloudState() == .init(signedOut: true))
                Self.expectSilent(rig, "signed out")
                wall.advance(by: 48 * 3600)
                rig.clock.advance(48 * 3600)
                Self.expectClosed(rig, after: 1, "two days later")
                rig.store.cloudAccountChanged()
                #expect(rig.store.cloudState() == .init())
                rig.edit { _ in }
                rig.writeInANewField(Self.third)
                #expect(rig.requests.count == 2 && rig.host.ghost == " tomorrow at noon.")
            }
        }
    }

    @Test func r6_aNewPlanOpensItAgainOnTheSameDay() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [Self.usedUp, Self.answer])
                rig.write()
                rig.store.cloudAccountChanged()
                rig.writeInANewField(Self.third)
                #expect(rig.requests.count == 2 && rig.host.ghost == " tomorrow at noon.")
            }
        }
    }

    @Test(arguments: [400, 404, 429, 500, 502, 503])
    func r6_whileTheServiceHasTroubleItWaitsAMinute(_ status: Int) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [CloudAutocomplete.refuses(status, "trouble"), Self.answer])
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.store.cloudState() == .init(), "the switch says nothing about it")
                Self.expectSilent(rig, "\(status)")
                Self.expectClosed(rig, after: 1, "\(status), right after it")
                rig.clock.advance(55)
                Self.expectClosed(rig, after: 1, "\(status), before the minute is over")
                rig.clock.advance(10)
                rig.writeInANewField(Self.third)
                #expect(rig.requests.count == 2 && rig.host.ghost == " tomorrow at noon.", "\(status): \(rig.paths)")
            }
        }
    }

    enum Unanswered: String, CaseIterable, Sendable {
        case timeout, lostConnection, lostInTheMiddle, errorInTheStream

        var response: StubURLProtocol.Response {
            switch self {
            case .timeout: CloudAutocomplete.fails(.timedOut)
            case .lostConnection: CloudAutocomplete.fails(.networkConnectionLost)
            case .lostInTheMiddle: CloudAutocomplete.fails(.networkConnectionLost, after: " tom")
            case .errorInTheStream: CloudAutocomplete.failsInTheStream()
            }
        }
    }

    @Test(arguments: Unanswered.allCases)
    func r6_aRequestThatEndsWithoutAnAnswerWaitsAMinuteToo(_ end: Unanswered) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [end.response, Self.answer])
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.store.cloudState() == .init(), "the switch says nothing about it")
                Self.expectSilent(rig, end.rawValue)
                Self.expectClosed(rig, after: 1, "\(end), right after it")
                rig.clock.advance(55)
                Self.expectClosed(rig, after: 1, "\(end), before the minute is over")
                rig.clock.advance(10)
                rig.writeInANewField(Self.third)
                #expect(rig.requests.count == 2 && rig.host.ghost == " tomorrow at noon.", "\(end): \(rig.paths)")
            }
        }
    }

    @Test func r6_aCancelledRequestClosesNothing() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [CloudAutocomplete.fails(.cancelled), Self.answer])
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.host.ghost == nil)
                rig.store.cloudFailed(CancellationError(), uptime: rig.clock.now)
                #expect(rig.store.cloudIsOpen(uptime: rig.clock.now) && rig.store.cloudState() == .init())
                rig.writeInANewField(Self.second)
                #expect(rig.requests.count == 2 && rig.host.ghost == " tomorrow at noon.", "\(rig.paths)")
            }
        }
    }

    @Test(arguments: Unanswered.allCases)
    func r6_aFailureOfTheUsersOwnProviderDoesNotCloseTheCloud(_ end: Unanswered) async throws {
        let gemini = try #require(HTTPProviders.host(of: CloudAutocomplete.config().settings(for: .gemini)))
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig()
                rig.stub.register(host: gemini, end.response)
                rig.ownKey.withLock { $0 = "test-key-not-a-real-one" }
                rig.edit { $0.provider = .gemini }
                rig.writeInANewField()
                #expect(rig.requests.map { $0.url?.host } == [gemini], "the premise: the user's own provider was asked")
                #expect(rig.host.ghost == nil && rig.store.cloudIsOpen(uptime: rig.clock.now), "\(end)")
                rig.edit {
                    $0.provider = .hosted
                    $0.turnAutocomplete(true)
                }
                rig.writeInANewField(Self.second)
                #expect(rig.requests.count == 2 && rig.paths.last == "/complete" && rig.host.ghost == " tomorrow at noon.", "\(end): \(rig.paths)")
            }
        }
    }

    @Test(arguments: [403, 408, 413])
    func r6_noOtherRefusalIsSaidWhileTheUserTypes(_ status: Int) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [CloudAutocomplete.refuses(status, "no")])
                rig.write()
                Self.expectSilent(rig, "\(status)")
                #expect(rig.store.cloudState() == .init())
            }
        }
    }

    @Test func r6_theCloudsLimitsStopNoOtherProvider() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [Self.usedUp])
                rig.write()
                rig.edit { $0.provider = .apple }
                rig.writeInANewField(Self.second)
                #expect(rig.requests.count == 1 && rig.model.requests.count == 1 && rig.host.ghost == " from this Mac.")
            }
        }
    }

    @Test func r6_theSumsInGrayStayWhenUsedUp() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(answers: [Self.usedUp])
                rig.write()
                rig.writeInANewField("3+5=")
                #expect(rig.host.ghost == "8" && rig.requests.count == 1)
            }
        }
    }

    @Test func r6_theAccountCopesWithAServerThatTellsNoAllowance() throws {
        let old = #"{"email":"a@example.org","freeLimit":20,"freeRemaining":3,"credits":0,"plan":"free"}"#
        let new = #"{"email":"a@example.org","freeLimit":20,"freeRemaining":3,"credits":0,"plan":"free","autocompleteLimit":200,"autocompleteRemaining":7}"#
        let before = try JSONDecoder().decode(HostedAccount.self, from: Data(old.utf8))
        #expect(before.autocompleteLimit == nil && before.autocompleteRemaining == nil && before.freeRemaining == 3)
        let after = try JSONDecoder().decode(HostedAccount.self, from: Data(new.utf8))
        #expect(after.autocompleteLimit == 200 && after.autocompleteRemaining == 7)
    }
}
