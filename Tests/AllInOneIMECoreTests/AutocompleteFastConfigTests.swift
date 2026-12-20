import Foundation
import Testing
@testable import AllInOneIMECore

struct AutocompleteFastConfigTests {
    func config(_ ai: AIChoice, provider: Provider = .anthropic) -> Config {
        var config = Config.default
        config.provider = provider
        config.ai = ai
        return config
    }

    @Test func aProviderChosenIsWhatAutocompleteAsks() {
        for provider in Provider.allCases {
            let chosen = config(.provider(provider), provider: provider)
            #expect(chosen.fastConfig(ready: { _ in false }, apple: .unsupportedSystem) == chosen)
        }
    }

    @Test func aCLIChosenGoesByItsFastFallbackOrNone() throws {
        let cli = config(.cli(.claude))
        let keyed = try #require(cli.fastConfig(ready: { $0 == .anthropic }, apple: .unsupportedSystem))
        #expect(keyed.provider == .anthropic && keyed.ai == .cli(.claude))
        let apple = try #require(cli.fastConfig(ready: { _ in false }, apple: .available))
        #expect(apple.provider == .apple && Autocomplete.route(apple) == .onDevice)
        #expect(Autocomplete.Words(language: "en").model(apple) == "Apple Intelligence on this Mac")
        #expect(cli.fastConfig(ready: { _ in false }, apple: .appleIntelligenceNotEnabled) == nil)
        #expect(cli.fastConfig(AIFacts()) == nil)
        #expect(cli.fastConfig(AIFacts(keys: [.anthropic: .saved(ending: nil)]))?.provider == .anthropic)
    }

    @Test func theConverterAnswersAsARequestWould() {
        let cli = config(.cli(.codex))
        func converter(key: String?, apple: AppleModelAvailability) -> Converter {
            Converter(loadConfig: { cli }, loadKey: { _, _ in key }, appleModel: StubAppleModel(apple), hasAWSProfile: { _ in false })
        }
        #expect(converter(key: nil, apple: .deviceNotEligible).fastConfig(cli) == nil)
        #expect(converter(key: nil, apple: .available).fastConfig(cli)?.provider == .apple)
        #expect(converter(key: "sk-ant-EXAMPLE", apple: .available).fastConfig(cli)?.provider == .anthropic)
        let none = converter(key: nil, apple: .deviceNotEligible)
        #expect(none.fast(cli).slow && none.fastConfig(cli) == nil, "the field's route and the switch disagree")
        let provider = config(.provider(.gemini), provider: .gemini)
        #expect(none.fastConfig(provider) == provider)
    }
}
