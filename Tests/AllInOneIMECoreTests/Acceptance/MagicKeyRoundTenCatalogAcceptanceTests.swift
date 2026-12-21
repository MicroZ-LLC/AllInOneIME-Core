import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyRoundTenCatalogAcceptanceTests {
    @Test func thereAreThreeNewRowsEachWithSevenLanguages() {
        #expect(MagicKeyRoundTenCatalogData.rows.count == 3, "\(MagicKeyRoundTenCatalogData.rows.count)")
        for row in MagicKeyRoundTenCatalogData.rows {
            #expect(Set(row.translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others), "\(row.key)")
        }
    }

    @Test(arguments: MagicKeyRoundTenCatalogData.rows.map(\.key))
    func theCatalogHoldsTheTextWithEveryTranslationAndItsChinese(_ key: String) throws {
        let row = try #require(MagicKeyRoundTenCatalogData.rows.first { $0.key == key })
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = MagicKeyRoundSevenCatalogAcceptanceTests.states(entry)
        for (language, text) in row.translations.sorted(by: { $0.key < $1.key }) {
            #expect(translated[language] == text, "\(language) of \"\(key)\": found \"\(translated[language] ?? "none")\", wanted \"\(text)\"")
            #expect(states[language] == "translated", "\(language) of \"\(key)\": state \(states[language] ?? "none"), wanted translated")
        }
        #expect(entry["comment"] as? String == row.chinese, "zh-Hans of \"\(key)\": found \"\(entry["comment"] as? String ?? "none")\"")
        #expect(entry["extractionState"] as? String != "stale", "\"\(key)\" is stale")
    }

    @Test func theReplacedTextsAreAbsentNotStale() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in MagicKeyRoundTenCatalogData.deletedKeys {
            let present = strings.keys.filter { Cleanup079FalseTextAcceptanceTests.plain($0) == Cleanup079FalseTextAcceptanceTests.plain(english) }
            #expect(present.isEmpty, "\"\(english)\" is still in the catalog (live or stale): \(present)")
        }
    }

    @Test func theControlReasonKeepsItsTranslationsAndOnlyItsChineseChanged() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let key = MagicKeyRoundTenCatalogData.controlReasonKey
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        #expect(entry["comment"] as? String == MagicKeyRoundTenCatalogData.controlReasonComment, "\(entry["comment"] as? String ?? "none")")
        let wanted = try #require(MagicKeyRoundEightCatalogData.rows.first { $0.key == key })
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = MagicKeyRoundSevenCatalogAcceptanceTests.states(entry)
        #expect(wanted.chinese == MagicKeyRoundTenCatalogData.controlReasonComment)
        for (language, text) in wanted.translations.sorted(by: { $0.key < $1.key }) {
            #expect(translated[language] == text, "\(language): found \"\(translated[language] ?? "none")\", wanted \"\(text)\"")
            #expect(states[language] == "translated", "\(language): state \(states[language] ?? "none")")
        }
        #expect(wanted.translations["zh-Hant"] == "%@ 用於編輯文字和終端機。")
    }

    @Test func theNewTextsHaveNoThreeDotsAndFollowTheFrenchAndGermanSpacingRules() {
        let nbsp = "\u{00A0}"
        for row in MagicKeyRoundTenCatalogData.rows {
            for (language, text) in row.translations {
                #expect(!text.contains("..."), "\(language): \(text)")
            }
            let french = row.translations["fr"] ?? ""
            #expect(!french.contains("« ") && !french.contains(" »"), "\(row.key): \(french)")
            for mark in [":", "?", "!"] { #expect(!french.contains(" " + mark), "\(row.key): a plain space before \(mark): \(french)") }
            if french.contains(":") { #expect(french.contains(nbsp + ":"), "\(row.key): \(french)") }
            let german = row.translations["de"] ?? ""
            #expect(!german.contains("„ ") && !german.contains(" “"), "\(row.key): \(german)")
        }
    }

    @Test func noLiveCatalogEntryHasThreeDotsOrTheOldSentencesInAnyLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let old = ["Change it in ", "Another app may be using it", "Turn off %@'s", "请在 Raycast 里", "可能被别的 App 占用了", "关掉%@的", "用于编辑文本和终端"]
        for (key, value) in strings where value["extractionState"] as? String != "stale" {
            let texts = [key, value["comment"] as? String ?? ""] + Cleanup079FalseTextAcceptanceTests.translations(value).values
            for text in texts {
                for phrase in old { #expect(!text.contains(phrase), "\"\(phrase)\" in the live entry \"\(key)\"") }
            }
        }
    }

    @Test func noSourceFileStillHasTheReplacedTexts() throws {
        let sources = CatalogLookupForTests.core.appendingPathComponent("Sources/AllInOneIMECore")
        let walker = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            checked += 1
            for old in ["Change it in ", "Another app may be using it", "Turn off \\(", "可能被别的 App 占用了", "用于编辑文本和终端"] {
                #expect(!text.contains(old), "\"\(old)\" in \(url.lastPathComponent)")
            }
        }
        #expect(checked > 100, "\(checked) source files read")
    }
}
