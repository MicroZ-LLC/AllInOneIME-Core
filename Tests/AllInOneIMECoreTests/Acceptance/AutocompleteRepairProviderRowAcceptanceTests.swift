import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(FrontContextOn())
struct AutocompleteRepairProviderRowAcceptanceTests {
    struct Setup: Sendable, CustomTestStringConvertible {
        let provider: Provider
        let window, hiding, chinese: Bool
        var testDescription: String { "\(provider) window \(window) hiding \(hiding) \(chinese ? "zh" : "en")" }
    }

    static let setups = [Provider.anthropic, .gemini, .openai, .bedrock].flatMap { provider in
        [true, false].flatMap { window in
            [true, false].flatMap { hiding in
                [true, false].map { Setup(provider: provider, window: window, hiding: hiding, chinese: $0) }
            }
        }
    }

    static func config(_ provider: Provider, window: Bool = true, hiding: Bool = false, autocomplete: Bool) -> Config {
        var config = Config.default
        config.provider = provider
        (config.agentPageContext, config.autocomplete) = (window, autocomplete)
        config.redaction = RedactionSettings(enabled: hiding)
        return config
    }

    static func row(_ key: String, _ value: String, _ config: Config, chinese: Bool) throws -> AIConfig.Row {
        let asked = try AIConfig.parse(#"{"changes": [{"key": "\#(key)", "value": \#(value)}]}"#)
        let rows = AIConfig.check(asked, config: config,
                                  environment: AutocompleteTests.assistant([.bedrock, .anthropic, .gemini, .openai, .apple], chinese: chinese)).rows
        #expect(rows.count == 1)
        return try #require(rows.first)
    }

    static func from(_ provider: Provider) -> Provider { provider == .bedrock ? .anthropic : .bedrock }

    static func bothWays(_ provider: Provider, _ config: (Bool) -> Config, chinese: Bool) throws -> String {
        let (on, off) = (try row("provider", "\"\(provider.rawValue)\"", config(true), chinese: chinese),
                         try row("provider", "\"\(provider.rawValue)\"", config(false), chinese: chinese))
        #expect(on.edit == .provider(provider) && off.edit == on.edit)
        #expect(on.text(chinese: chinese) == off.text(chinese: chinese), "\(on.text(chinese: chinese))")
        return on.text(chinese: chinese)
    }

    @Test(arguments: setups)
    func l3_aProviderRowSaysNothingOfAutocompleteAndIsNoYesToIt(_ setup: Setup) throws {
        let text = try Self.bothWays(setup.provider, {
            Self.config(Self.from(setup.provider), window: setup.window, hiding: setup.hiding, autocomplete: $0)
        }, chinese: setup.chinese)
        let name = setup.chinese && setup.provider == .openai ? "兼容 OpenAI 的服务" : setup.provider.displayName
        #expect(text.contains(name), "\(text)")
        #expect(!["AllInOneIME Cloud", "WhatsApp", "caret", "光标", "续写", "utocomplete"].contains { text.contains($0) }, "\(text)")
        _ = TestMac.id
        var config = Self.config(Self.from(setup.provider), autocomplete: true)
        AIConfig.apply([.provider(setup.provider)], to: &config)
        #expect(config.provider == setup.provider && config.autocomplete && !config.cloudAutocompleteAllowed)
    }

    @Test func l3_toClaudeTheRowReads() throws {
        #expect(try Self.bothWays(.anthropic, { Self.config(.bedrock, hiding: true, autocomplete: $0) }, chinese: false)
            == "AI provider: Amazon Bedrock → Claude API")
        #expect(try Self.bothWays(.anthropic, { Self.config(.bedrock, hiding: true, autocomplete: $0) }, chinese: true)
            == "AI 服务：Amazon Bedrock → Claude API")
    }

    @Test func l3_toAppleIntelligenceTheRowReads() throws {
        #expect(try Self.bothWays(.apple, { Self.config(.anthropic, hiding: true, autocomplete: $0) }, chinese: false)
            == "AI provider: Claude API → Apple Intelligence (on this Mac)")
        #expect(try Self.bothWays(.apple, { Self.config(.anthropic, hiding: true, autocomplete: $0) }, chinese: true)
            == "AI 服务：Claude API → Apple Intelligence（本机）")
    }
}
