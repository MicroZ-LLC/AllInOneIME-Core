import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteRouteTests {
    func field(model: ContinuingModel, key: String?, _ change: (inout Config) -> Void) -> (host: FakeHost, clock: Uptime) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.autocomplete = true
        change(&config)
        let fixed = config
        let converter = Converter(client: BedrockClient(session: StubURLProtocol.session()), loadConfig: { fixed },
                                  loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                                  loadKey: { _, _ in key }, loadJargon: { _ in [] }, appleModel: model,
                                  hasAWSProfile: { _ in false })
        let clock = Uptime()
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.focus()
        return (host, clock)
    }

    func pauseEnds(_ host: FakeHost, _ clock: Uptime) {
        clock.advance(2)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle(timeout: 5) { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }

    func routeLookedUp(_ host: FakeHost) {
        _ = host.settle(timeout: 0.5) { false }
    }

    func pauses(_ host: FakeHost) -> [TimeInterval] {
        host.timerDelays.compactMap { if case .autocomplete = $0.key { $0.value } else { nil } }
    }

    @Test func aCLIWithNoFasterAIReadsAndAsksNothing() async {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel(.appleIntelligenceNotEnabled) { _ in " tomorrow." }
            let (host, clock) = field(model: model, key: nil) {
                $0.provider = .anthropic
                $0.questionBackend = .claudeSession
            }
            routeLookedUp(host)
            host.type("See you")
            pauseEnds(host, clock)
            #expect(host.fieldReads == 0 && model.requests.isEmpty && host.ghost == nil)
            #expect(pauses(host).isEmpty, "no pause started")
        }
    }

    @Test func aCLIWithAppleAsTheFasterAIGoesByTheOnDeviceModel() async {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel { _ in " tomorrow at noon." }
            let (host, clock) = field(model: model, key: nil) {
                $0.provider = .anthropic
                $0.questionBackend = .claudeSession
            }
            routeLookedUp(host)
            host.type("See you")
            #expect(Set(pauses(host)) == [Autocomplete.Route.onDevice.pause], "each key's pause the on-device model's")
            pauseEnds(host, clock)
            #expect(host.ghost == " tomorrow at noon." && model.requests.count == 1)
        }
    }

    @Test func aCLIWithAReadyProviderAsksIt() async {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel(.appleIntelligenceNotEnabled)
            let (host, _) = field(model: model, key: "test-key") {
                $0.provider = .anthropic
                $0.questionBackend = .claudeSession
            }
            routeLookedUp(host)
            host.type("See you")
            #expect(Set(pauses(host)) == [Autocomplete.Route.cloud(.anthropic).pause])
        }
    }

    @Test func cloudPickedWithNoOnDeviceModelSendsNothing() async {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel(.appleIntelligenceNotEnabled) { _ in " tomorrow." }
            let (host, clock) = field(model: model, key: "token") { $0.provider = .hosted }
            host.type("See you")
            pauseEnds(host, clock)
            #expect(host.fieldReads == 0 && model.requests.isEmpty)
            #expect(StubURLProtocol.requests(host: HostedService.host ?? "").isEmpty)
        }
    }

    @Test func aCLIWithCloudAsTheFallbackNeverSendsAutocompleteThere() async throws {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel(.appleIntelligenceNotEnabled) { _ in " tomorrow." }
            let (host, clock) = field(model: model, key: "token") {
                $0.provider = .hosted
                $0.questionBackend = .claudeSession
            }
            routeLookedUp(host)
            host.type("See you")
            pauseEnds(host, clock)
            #expect(host.fieldReads == 0 && model.requests.isEmpty)
            #expect(StubURLProtocol.requests(host: HostedService.host ?? "").isEmpty)
        }
        let converter = Converter(client: BedrockClient(session: StubURLProtocol.session()),
                                  loadConfig: {
                                      var config = Config.default
                                      config.provider = .hosted
                                      config.questionBackend = .claudeSession
                                      return config
                                  },
                                  loadKey: { _, _ in "token" }, loadJargon: { _ in [] },
                                  appleModel: ContinuingModel(.appleIntelligenceNotEnabled))
        await #expect(throws: AppleModelError.unavailable(.appleIntelligenceNotEnabled)) {
            _ = try await converter.autocomplete(Autocomplete.Context(before: "See you"), app: nil)
        }
        #expect(StubURLProtocol.requests(host: HostedService.host ?? "").isEmpty)
    }

    @Test func nothingIsAskedWithoutTyping() async {
        await withInterfaceLanguage("en") {
            let model = ContinuingModel { _ in " tomorrow." }
            let (host, clock) = field(model: model, key: nil) { $0.provider = .apple }
            host.document = "See you"
            host.focus()
            _ = host.session.applySettings()
            clock.advance(10)
            host.fireTimers()
            _ = host.settle(timeout: 1) { false }
            #expect(host.fieldReads == 0 && model.requests.isEmpty && pauses(host).isEmpty)
        }
    }
}
