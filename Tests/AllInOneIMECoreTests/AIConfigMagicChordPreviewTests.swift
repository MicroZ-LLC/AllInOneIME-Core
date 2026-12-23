import Foundation
import Testing
@testable import AllInOneIMECore

struct AIConfigMagicChordPreviewTests {
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func config(chord: KeyShortcut?) -> Config {
        var config = Config.default
        config.commandTrigger = "~"
        config.magicChord = chord
        return config
    }

    static func rows(_ symbol: String, config: Config, language: String) throws -> [AIConfig.Row] {
        let data = try JSONSerialization.data(withJSONObject: ["changes": [["key": "commandTrigger", "value": symbol]]])
        return AIConfig.check(try AIConfig.parse(String(decoding: data, as: UTF8.self)), config: config,
                              environment: AIConfig.Environment(language: language)).rows
    }

    @Test(arguments: languages, ["~", "#"])
    func withACombinationTheOldValueIsItsName(_ language: String, _ symbol: String) throws {
        let rows = try Self.rows(symbol, config: Self.config(chord: Self.optionSpace), language: language)
        let row = try #require(rows.first)
        #expect(rows.count == 1 && row.status == .change, "\(rows)")
        #expect(row.old == "⌥␣", "\(language): \(String(describing: row.old))")
        #expect(row.new == symbol)
        let text = row.text(language: language)
        #expect(text.hasSuffix("⌥␣ → \(symbol)"), "\(language): \(text)")
        #expect(!text.contains("~ → ~"), "\(language): \(text)")
    }

    @Test func theOldValueNamesTheCombinationThatIsSet() throws {
        let optionF5 = KeyShortcut(keyCode: 0x60, modifiers: .option, name: "⌥F5")
        let row = try #require(try Self.rows("#", config: Self.config(chord: optionF5), language: "en").first)
        #expect(row.old == "⌥F5" && row.new == "#", "\(row)")
    }

    @Test(arguments: languages)
    func withoutACombinationTheOldValueIsTheCharacter(_ language: String) throws {
        let row = try #require(try Self.rows("#", config: Self.config(chord: nil), language: language).first)
        #expect(row.old == "~" && row.new == "#", "\(language): \(row)")
        #expect(row.text(language: language).hasSuffix("~ → #"))
    }

    @Test(arguments: languages)
    func withoutACombinationTheSameCharacterIsNoChange(_ language: String) throws {
        let rows = try Self.rows("~", config: Self.config(chord: nil), language: language)
        #expect(rows.isEmpty, "\(language): \(rows)")
    }
}
