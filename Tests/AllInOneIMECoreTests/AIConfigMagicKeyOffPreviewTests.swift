import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigMagicKeyOffPreviewTests {
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static func config(on: Bool) -> Config {
        var config = Config.default
        config.commandTrigger = "~"
        config.magicChord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
        config.commandTriggerOn = on
        return config
    }

    static func rows(_ symbol: String, config: Config, language: String) throws -> [AIConfig.Row] {
        let data = try JSONSerialization.data(withJSONObject: ["changes": [["key": "commandTrigger", "value": symbol]]])
        return AIConfig.check(try AIConfig.parse(String(decoding: data, as: UTF8.self)), config: config,
                              environment: AIConfig.Environment(language: language)).rows
    }

    static func wordForOff(_ language: String) throws -> String {
        CatalogLookupForTests.serve(["off"], in: Set(languages).subtracting(["en", "zh-Hans"]))
        let word = AIConfig.Text(language: language).onOff(false)
        switch language {
        case "en": #expect(word == "off")
        case "zh-Hans": #expect(word == "关")
        default:
            let catalog = try #require(CatalogLookupForTests.tables[language]?["off"])
            #expect(word == catalog)
        }
        return word
    }

    @Test(arguments: languages, ["~", "#"])
    func whileTheCharacterIsOffTheOldValueSaysOff(_ language: String, _ symbol: String) throws {
        let off = try Self.wordForOff(language)
        let rows = try Self.rows(symbol, config: Self.config(on: false), language: language)
        let row = try #require(rows.first)
        #expect(rows.count == 1 && row.status == .change, "\(rows)")
        #expect(row.old == off, "\(language): \(String(describing: row.old))")
        #expect(row.new == symbol)
        #expect(row.old != row.new)
        let text = row.text(language: language)
        #expect(text.hasSuffix("\(off) → \(symbol)"), "\(language): \(text)")
        #expect(!text.contains("~ → ~"), "\(language): \(text)")
    }

    @Test(arguments: languages)
    func whileTheCharacterIsOnTheOldValueIsTheCharacter(_ language: String) throws {
        let row = try #require(try Self.rows("#", config: Self.config(on: true), language: language).first)
        #expect(row.old == "~" && row.new == "#", "\(language): \(row)")
        #expect(row.text(language: language).hasSuffix("~ → #"))
    }

    @Test(arguments: languages)
    func whileTheCharacterIsOnTheSameCharacterIsNoChange(_ language: String) throws {
        let rows = try Self.rows("~", config: Self.config(on: true), language: language)
        #expect(rows.isEmpty, "\(language): \(rows)")
    }
}
