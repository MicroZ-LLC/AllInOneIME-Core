import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteRouteTests {
    func field(model: CloudModel, signedIn: Bool = true, _ change: (inout Config) -> Void) -> (host: FakeHost, clock: Uptime) {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.autocompleteOnHere()
        change(&config)
        let fixed = config, clock = Uptime()
        var services = SessionServices(converter: model.converter(signedIn: signedIn) { fixed }, loadSettings: { fixed })
        let engine = FakeEngine()
        services.levelOne = { .engine(engine) }
        services.uptime = { clock.now }
        let host = FakeHost(services: services)
        host.appTypesKeys = true
        host.waitsForTheCloud()
        host.focus()
        return (host, clock)
    }

    func pauseEnds(_ host: FakeHost, _ clock: Uptime) {
        clock.advance(2)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
        host.settle { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil }
    }

    func pauses(_ host: FakeHost) -> [TimeInterval] {
        host.timerDelays.compactMap { if case .autocomplete = $0.key { $0.value } else { nil } }
    }

    @Test(arguments: Provider.allCases, [true, false])
    func whateverTheCommandsUseTheCloudIsAsked(_ provider: Provider, behindACLI: Bool) async {
        await withInterfaceLanguage("en") {
            let model = CloudModel { _ in " tomorrow at noon." }
            let (host, clock) = field(model: model) {
                $0.provider = provider
                if behindACLI { $0.questionBackend = .claudeSession }
            }
            host.type("See you")
            #expect(Set(pauses(host)) == [Autocomplete.Route.cloud(.hosted).pause])
            pauseEnds(host, clock)
            #expect(host.ghost == " tomorrow at noon." && model.requests.map(\.path) == ["/complete"] && model.onDevice.requests.isEmpty)
        }
    }

    enum Closed: String, CaseIterable, Sendable { case notAgreed, signedOut }

    @Test(arguments: Closed.allCases, Provider.allCases)
    func withoutTheYesOrTheSignInNothingIsReadOrAsked(_ closed: Closed, provider: Provider) async {
        await withInterfaceLanguage("en") {
            for behindACLI in [true, false] {
                let model = CloudModel { _ in " tomorrow." }
                let (host, clock) = field(model: model, signedIn: closed != .signedOut) {
                    $0.provider = provider
                    if behindACLI { $0.questionBackend = .claudeSession }
                    if closed == .notAgreed { $0.cloudAutocompleteMac = nil }
                }
                host.type("See you")
                pauseEnds(host, clock)
                #expect(host.fieldReads == 0 && host.ghost == nil && pauses(host).isEmpty, "no pause started")
                #expect(model.requests.isEmpty && model.onDevice.requests.isEmpty)
            }
        }
    }

    @Test func nothingIsAskedWithoutTyping() async {
        await withInterfaceLanguage("en") {
            let model = CloudModel { _ in " tomorrow." }
            let (host, clock) = field(model: model) { $0.provider = .apple }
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
