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

    static func switchSentence(_ setup: Setup) throws -> String {
        let text = try row("autocomplete", "true", config(setup.provider, window: setup.window, hiding: setup.hiding, autocomplete: false),
                           chinese: setup.chinese).text(chinese: setup.chinese)
        let opening = setup.chinese ? "续写（Beta）：关 → 开。" : "Autocomplete (Beta): off → on. "
        #expect(text.hasPrefix(opening))
        return String(text.dropFirst(opening.count))
    }

    @Test(arguments: setups)
    func r6_theRowSaysWhatAutocompleteThenSendsAndWhere(_ setup: Setup) throws {
        func change(autocomplete: Bool) throws -> AIConfig.Row {
            try Self.row("provider", "\"\(setup.provider.rawValue)\"",
                         Self.config(Self.from(setup.provider), window: setup.window, hiding: setup.hiding, autocomplete: autocomplete), chinese: setup.chinese)
        }
        let (on, off) = (try change(autocomplete: true), try change(autocomplete: false))
        let (text, before) = (on.text(chinese: setup.chinese), off.text(chinese: setup.chinese))
        let sentence = try Self.switchSentence(setup)
        #expect(text.hasPrefix(before) && text.hasSuffix(sentence) && text.components(separatedBy: sentence).count == 2, "\(text)")
        #expect(on.edit == .provider(setup.provider) && off.edit == on.edit)
        #expect(sentence.contains(setup.provider.displayName) && !sentence.contains(Self.from(setup.provider).displayName))
        #expect(text.contains("WhatsApp") == setup.window)
    }

    @Test func r6_toClaudeTheRowReads() throws {
        let config = Self.config(.bedrock, autocomplete: true)
        let english = try Self.row("provider", "\"anthropic\"", config, chinese: false).text(chinese: false)
        #expect(english.hasPrefix("AI provider: Amazon Bedrock → Claude API. "))
        #expect(english.hasSuffix(AutocompleteChatWordsAcceptanceTests.texts[1].text))
        let chinese = try Self.row("provider", "\"anthropic\"", config, chinese: true).text(chinese: true)
        #expect(chinese.hasPrefix("AI 服务：Amazon Bedrock → Claude API。"))
        #expect(chinese.hasSuffix(AutocompleteChatWordsAcceptanceTests.texts[5].text))
    }

    @Test func r6_withAutocompleteOffTheRowIsAsBefore() throws {
        let config = Self.config(.bedrock, hiding: true, autocomplete: false)
        #expect(try Self.row("provider", "\"anthropic\"", config, chinese: false).text(chinese: false) == "AI provider: Amazon Bedrock → Claude API")
        #expect(try Self.row("provider", "\"anthropic\"", config, chinese: true).text(chinese: true) == "AI 服务：Amazon Bedrock → Claude API")
    }

    @Test(arguments: [true, false])
    func r6_withAppleIntelligenceNothingIsSaidToBeSent(autocomplete: Bool) throws {
        let config = Self.config(.anthropic, hiding: true, autocomplete: autocomplete)
        #expect(try Self.row("provider", "\"apple\"", config, chinese: false).text(chinese: false)
            == "AI provider: Claude API → Apple Intelligence (on this Mac)")
        #expect(try Self.row("provider", "\"apple\"", config, chinese: true).text(chinese: true)
            == "AI 服务：Claude API → Apple Intelligence（本机）")
    }

    @Test(arguments: [true, false])
    func r6_whileTheWindowFeatureIsOffTheRowNamesNoMessages(chinese: Bool) throws {
        try Features.$frontContextInTests.withValue(false) {
            let text = try Self.row("provider", "\"anthropic\"", Self.config(.bedrock, autocomplete: true), chinese: chinese).text(chinese: chinese)
            #expect(text.hasSuffix(chinese ? AutocompleteChatWordsAcceptanceTests.nearChinese : AutocompleteChatWordsAcceptanceTests.near))
        }
    }
}
