import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyRoundEightCatalogAcceptanceTests {
    static let rows = MagicKeyRoundEightCatalogData.rows

    @Test func thereAreThirteenRowsEachWithSevenLanguages() {
        #expect(Self.rows.count == 13, "\(Self.rows.count)")
        for row in Self.rows {
            #expect(Set(row.translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others), "\(row.key)")
        }
    }

    @Test(arguments: MagicKeyRoundEightCatalogData.rows.map(\.key))
    func theCatalogHoldsTheTextLiveWithEveryTranslation(_ key: String) throws {
        let row = try #require(Self.rows.first { $0.key == key })
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = MagicKeyRoundSevenCatalogAcceptanceTests.states(entry)
        for (language, text) in row.translations.sorted(by: { $0.key < $1.key }) {
            #expect(translated[language] == text, "\(language): \"\(translated[language] ?? "none")\", wanted \"\(text)\"")
            #expect(states[language] == "translated", "\(language): state \(states[language] ?? "none")")
        }
        #expect(entry["comment"] as? String == row.chinese, "zh-Hans of \"\(key)\": \"\(entry["comment"] as? String ?? "none")\"")
    }

    @Test func theTextsRoundEightReplacedAreNoLongerLive() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in MagicKeyRoundEightCatalogData.replacedKeys {
            #expect(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings) == nil, "\"\(english)\" is still live")
        }
    }

    @Test func theFrenchTextsUseNoBreakSpacesInsideQuotesAndBeforeColons() {
        let nbsp = "\u{00A0}"
        for row in Self.rows {
            guard let french = row.translations["fr"] else { continue }
            #expect(!french.contains("« ") && !french.contains(" »"), "\(row.key): \(french)")
            for mark in [":", "?", "!"] {
                #expect(!french.contains(" " + mark), "\(row.key): a plain space before \(mark): \(french)")
            }
            if french.contains("«") { #expect(french.contains("«" + nbsp) && french.contains(nbsp + "»"), "\(row.key): \(french)") }
            if french.contains(":") { #expect(french.contains(nbsp + ":"), "\(row.key): \(french)") }
        }
    }

    @Test func noLiveCatalogEntryOfTheseTextsHasAPlainSpaceInsideGermanQuotesAndNoThreeDots() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for row in Self.rows {
            let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(row.key, in: strings))
            for (language, text) in Cleanup079FalseTextAcceptanceTests.translations(entry) {
                #expect(!text.contains("..."), "\(language): \(text)")
                if language == "de" { #expect(!text.contains("„ ") && !text.contains(" “"), "\(row.key): \(text)") }
            }
        }
    }

    @Test func noLiveMagicKeyCatalogEntryHasThreeDotsInAnyLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let magic = Set(MagicKeyRoundEightCatalogData.servedKeys).union(MagicKeyTextAcceptanceTests.newTexts)
        for (key, value) in strings where value["extractionState"] as? String != "stale" && magic.contains(Cleanup079FalseTextAcceptanceTests.plain(key)) {
            let texts = [key, value["comment"] as? String ?? ""] + Cleanup079FalseTextAcceptanceTests.translations(value).values
            for text in texts { #expect(!text.contains("..."), "\"\(key)\": \(text)") }
        }
    }
}
