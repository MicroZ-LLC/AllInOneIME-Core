import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct CloudAutocompleteRouteAcceptanceTests {
    @Test func r1_hostedIsACloudProviderLikeTheOthers() {
        #expect(Autocomplete.offersCloud(.hosted) && !Autocomplete.offersCloud(.apple))
        var config = Config.default
        config.provider = .hosted
        #expect(Autocomplete.route(config) == .cloud(.hosted))
        #expect(Autocomplete.Route.cloud(.hosted).pause == Autocomplete.Route.cloud(.anthropic).pause)
        #expect(Autocomplete.Route.cloud(.hosted).late == Autocomplete.Route.cloud(.anthropic).late)
    }

    @Test func r1_signedInAndTurnedOnTheServiceIsAskedAndNotThisMacsModel() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig()
                rig.write()
                #expect(rig.host.ghost == " tomorrow at noon.")
                #expect(rig.paths == ["/complete"] && rig.model.requests.isEmpty)
                #expect(Set(rig.host.timerDelays.compactMap { if case .autocomplete = $0.key { $0.value } else { nil } }) == [0.5])
            }
        }
    }

    static func withCLI(_ provider: Provider) -> Config {
        AutocompleteChatSend.config { ($0.provider, $0.questionBackend) = (provider, .claudeSession) }
    }

    @Test(arguments: Provider.allCases, [true, false])
    func l1_autocompleteAsksWithTheCloudAndTheUsersOtherSettings(_ provider: Provider, behindACLI: Bool) {
        let config = AutocompleteChatSend.config(words: ["Zorquil"]) {
            $0.provider = provider
            if behindACLI { $0.questionBackend = .claudeSession }
        }
        let asks = config.autocompleteConfig
        #expect(asks.provider == .hosted && Autocomplete.route(asks) == .cloud(.hosted))
        var back = asks
        back.provider = provider
        #expect(back == config, "nothing else differs")
    }

    @Test func r2_rewritingAndTranslatingKeepTheirFallbackToThisMac() {
        let config = Self.withCLI(.hosted)
        #expect(config.fastConfig(ready: { _ in false }, apple: .available)?.provider == .apple)
        #expect(config.fastConfig(ready: { _ in true }, apple: .available)?.provider == .hosted)
        #expect(config.fastConfig(ready: { _ in false }, apple: .appleIntelligenceNotEnabled) == nil)
    }

    @Test func r2_aCLIWithTheCloudAndNobodySignedInIsOffAndAppleDoesNotStandIn() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let config = CloudAutocomplete.config { $0.questionBackend = .claudeSession }
                CloudAutocompleteRig(config, key: nil).expectSilence("a CLI, the cloud behind it, nobody signed in")
                #expect(Autocomplete.switchState(config, signedIn: false)
                    == Autocomplete.SwitchState(on: false, available: true, reason: .signIn))
            }
        }
    }

    @Test func r2_aCLIWithTheCloudSignedInAsksTheService() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac {
                let rig = CloudAutocompleteRig(CloudAutocomplete.config { $0.questionBackend = .claudeSession })
                rig.write()
                #expect(rig.paths == ["/complete"] && rig.model.requests.isEmpty && rig.host.ghost == " tomorrow at noon.")
            }
        }
    }
}
