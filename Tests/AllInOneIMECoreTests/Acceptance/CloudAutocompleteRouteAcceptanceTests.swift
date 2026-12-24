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

    @Test func r1_applePickedByTheUserStaysOnThisMacAndNeedsNoSignIn() async {
        await withInterfaceLanguage("en") {
            CloudAutocomplete.onMac(nil) {
                var config = AutocompleteChatSend.config { $0.provider = .apple }
                config.turnAutocomplete(true)
                #expect(Autocomplete.route(config) == .onDevice && config.cloudAutocompleteMac == nil)
                let rig = CloudAutocompleteRig(config, key: nil)
                rig.write()
                #expect(rig.host.ghost == " from this Mac." && rig.model.requests.count == 1 && rig.requests.isEmpty)
            }
        }
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai, .bedrock])
    func r1_aProviderOfTheUsersOwnNeedsNeitherASignInNorTheMarker(_ provider: Provider) {
        CloudAutocomplete.onMac {
            let config = AutocompleteChatSend.config { $0.provider = provider }
            let state = Autocomplete.switchState(config, asks: config, signedIn: false)
            #expect(Autocomplete.route(config) == .cloud(provider) && config.cloudAutocompleteMac == nil)
            #expect(state == Autocomplete.SwitchState(on: true, available: true, reason: nil), "\(state)")
        }
    }

    @Test func r1_aProviderOfTheUsersOwnIsStillAskedWithNobodySignedIn() async {
        let sent = await AutocompleteChatSend.send(Autocomplete.Context(before: CloudAutocomplete.draft), answer: " tomorrow at noon.")
        #expect(sent.requests.count == 1 && sent.answer?.route == .cloud(.anthropic))
    }

    static func withCLI(_ provider: Provider) -> Config {
        AutocompleteChatSend.config { ($0.provider, $0.questionBackend) = (provider, .claudeSession) }
    }

    @Test(arguments: [AppleModelAvailability.available, .appleIntelligenceNotEnabled], [true, false])
    func r2_aCLIWithTheCloudBehindItAsksTheCloudSignedInOrNot(_ apple: AppleModelAvailability, signedIn: Bool) {
        let config = Self.withCLI(.hosted)
        let asks = config.autocompleteConfig(AIFacts(hostedSignedIn: signedIn, apple: apple))
        #expect(asks.map(Autocomplete.route) == .cloud(.hosted))
        let stub = StubHTTP()
        let converter = CloudAutocomplete.converter(stub, key: signedIn ? CloudAutocomplete.session : nil, model: ContinuingModel(apple)) { config }
        #expect(converter.autocompleteConfig(config).map(Autocomplete.route) == .cloud(.hosted))
        #expect(converter.autocompleteConfig(config, readingKeys: false, asksOnDevice: false).map(Autocomplete.route) == .cloud(.hosted))
    }

    @Test(arguments: [Provider.anthropic, .gemini, .openai, .bedrock, .apple], [AppleModelAvailability.available, .appleIntelligenceNotEnabled])
    func r2_aCLIWithAnotherProviderBehindItIsAsToday(_ provider: Provider, _ apple: AppleModelAvailability) {
        let config = Self.withCLI(provider)
        for ready in [true, false] {
            let asks = config.autocompleteConfig(ready: { _ in ready }, apple: apple)
            #expect(asks?.provider == config.fastConfig(ready: { _ in ready }, apple: apple)?.provider, "ready: \(ready)")
        }
    }

    @Test func r2_withoutACLIItIsTheProviderThatWasPicked() {
        for provider in Provider.allCases {
            let config = AutocompleteChatSend.config { $0.provider = provider }
            #expect(config.autocompleteConfig(AIFacts())?.provider == provider)
        }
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
                let asks = config.autocompleteConfig(AIFacts(hostedSignedIn: false, apple: .available))
                #expect(Autocomplete.switchState(config, asks: asks, signedIn: false)
                    == Autocomplete.SwitchState(on: false, available: false, reason: .signIn))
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
