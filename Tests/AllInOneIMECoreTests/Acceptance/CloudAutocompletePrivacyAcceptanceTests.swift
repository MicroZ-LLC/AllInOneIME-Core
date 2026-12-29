import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompletePrivacyAcceptanceTests {
    enum Unmet: String, CaseIterable, Sendable {
        case notSignedIn, blankSession, noMarker, markerOfAnotherMac, macNotKnown, switchOff
        case onOnlyInThisAppFromAnEarlierVersion, noAIInThisApp, stoppedHere
        case passwordManager, terminal, secureInput

        var mac: String? { self == .macNotKnown ? nil : CloudAutocomplete.mac }
        var key: String? { self == .notSignedIn ? nil : self == .blankSession ? "  \n" : CloudAutocomplete.session }

        func config(app: String) -> Config {
            CloudAutocomplete.config { config in
                switch self {
                case .noMarker: config.cloudAutocompleteMac = nil
                case .markerOfAnotherMac: config.cloudAutocompleteMac = CloudAutocomplete.otherMac
                case .switchOff: config.autocomplete = false
                case .onOnlyInThisAppFromAnEarlierVersion:
                    config.turnAutocomplete(false)
                    config.appProfiles = [app: AppProfile(autocomplete: true)]
                case .noAIInThisApp: config.appProfiles = [app: AppProfile(noAI: true)]
                default: break
                }
            }
        }
    }

    @Test(arguments: Unmet.allCases, [ESRig.editor, ESRig.chatApp])
    func whileOneConditionIsUnmetNothingIsReadAndNothingLeavesTheMac(_ unmet: Unmet, usualApp: String) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac(unmet.mac) {
                let app = unmet == .passwordManager ? ESRig.passwordManager : usualApp
                let rig = CloudAutocompleteRig(unmet.config(app: app), key: unmet.key, app: app, focused: false)
                rig.host.terminal = unmet == .terminal
                if unmet == .secureInput { rig.secureInput.withLock { $0 = true } }
                if unmet == .stoppedHere {
                    for _ in 0..<Autocomplete.Learning.window { _ = rig.store.learn { $0.record(false, in: app) } }
                    #expect(rig.store.stopped(in: app), "the premise: it stopped here")
                }
                rig.focus()
                rig.expectSilence(unmet.rawValue)
            }
        }
    }

    @Test func inAPasswordFieldNothingLeavesTheMac() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(focused: false)
                rig.host.passwordField = true
                rig.focus()
                rig.expectSilence("a password field", noFieldRead: false)
            }
        }
    }

    @Test func aPlainFieldAfterAPasswordFieldIsServedAgain() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(focused: false)
                rig.host.passwordField = true
                rig.focus()
                rig.write("hunter two")
                rig.host.passwordField = false
                rig.writeInANewField()
                #expect(rig.requests.count == 1 && !rig.user.contains("hunter"), "\(rig.user)")
            }
        }
    }

    @Test func secureInputThatStartsInTheMiddleStopsIt() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig()
                rig.host.type(CloudAutocomplete.draft)
                rig.secureInput.withLock { $0 = true }
                rig.pauseEndsAndAnswerComes()
                #expect(rig.nothingGoes() && rig.host.ghost == nil && rig.model.requests.isEmpty)
            }
        }
    }

    @Test func signedOutTheSumsInGrayStay() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                for config in [CloudAutocomplete.config(), CloudAutocomplete.config { $0.cloudAutocompleteMac = nil }] {
                    let rig = CloudAutocompleteRig(config, key: config.cloudAutocompleteMac == nil ? CloudAutocomplete.session : nil)
                    rig.write("3+5=")
                    #expect(rig.host.ghost == "→ 8", "\(rig.host.ghost ?? "nothing")")
                    #expect(rig.requests.isEmpty && rig.model.requests.isEmpty)
                }
            }
        }
    }

    @Test func afterASignInItStartsWithoutANewFocus() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(key: nil)
                rig.expectSilence("nobody signed in")
                rig.key.withLock { $0 = CloudAutocomplete.session }
                rig.store.cloudAccountChanged()
                rig.edit { _ in }
                rig.host.type(" then,")
                rig.pauseEndsAndAnswerComes()
                #expect(rig.paths == ["/complete"])
            }
        }
    }

    @Test func afterASignOutNothingGoesAnyMore() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig()
                rig.write()
                #expect(rig.requests.count == 1)
                rig.key.withLock { $0 = nil }
                rig.store.cloudAccountChanged()
                rig.edit { _ in }
                rig.writeInANewField("The other thing is that")
                #expect(rig.nothingGoes(beyond: 1) && rig.model.requests.isEmpty && rig.host.noticeAlone == nil)
            }
        }
    }

    @Test(arguments: [true, false])
    func consentTakenBackBeforeThePauseEndsStopsTheRequest(sessionIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig()
                rig.host.type(CloudAutocomplete.draft)
                rig.config.withLock { $0.cloudAutocompleteMac = nil }
                if sessionIsTold { rig.host.send(.configChanged) }
                rig.pauseEndsAndAnswerComes()
                #expect(rig.nothingGoes() && rig.host.ghost == nil && rig.model.requests.isEmpty)
            }
        }
    }

    enum Refused: String, CaseIterable, Sendable {
        case noKey, noMarker, markerOfAnotherMac, macNotKnown, noAI
    }

    @Test(arguments: Refused.allCases, [true, false])
    func theConverterItselfRefusesAndAsksNoOtherModel(_ refused: Refused, behindACLI: Bool) async {
        await CloudAutocomplete.whileOnMac(refused == .macNotKnown ? nil : CloudAutocomplete.mac) {
            let config = CloudAutocomplete.config {
                if behindACLI { $0.questionBackend = .claudeSession }
                if refused == .noMarker { $0.cloudAutocompleteMac = nil }
                if refused == .markerOfAnotherMac { $0.cloudAutocompleteMac = CloudAutocomplete.otherMac }
                if refused == .noAI { $0.appProfiles = [ESRig.editor: AppProfile(noAI: true)] }
            }
            let (stub, model) = (StubHTTP(), ContinuingModel { _ in " from this Mac." })
            stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" tomorrow."))
            let converter = CloudAutocomplete.converter(stub, key: refused == .noKey ? nil : CloudAutocomplete.session, model: model) { config }
            await #expect(throws: (any Error).self) {
                try await converter.autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            }
            #expect(stub.allRequests.isEmpty && model.requests.isEmpty, "\(refused)")
        }
    }

    @Test func aTokenOfTheSessionIsInNoTextThatIsSent() async throws {
        try await CloudAutocomplete.whileOnMac {
            let config = CloudAutocomplete.config(), stub = StubHTTP()
            stub.register(host: CloudAutocomplete.host, CloudAutocomplete.answers(" tomorrow."))
            let converter = CloudAutocomplete.converter(stub, key: CloudAutocomplete.session, model: ContinuingModel()) { config }
            _ = try await converter.autocomplete(Autocomplete.Context(before: CloudAutocomplete.draft), app: ESRig.editor)
            let request = try #require(stub.allRequests.first)
            #expect(!RedactionTests.body(request).contains(CloudAutocomplete.session))
            #expect(!RedactionTests.body(request).contains(CloudAutocomplete.mac), "the marker stays on this Mac")
        }
    }
}
