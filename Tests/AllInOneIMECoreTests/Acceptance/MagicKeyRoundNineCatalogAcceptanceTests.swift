import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyRoundNineCatalogAcceptanceTests {
    @Test func thereAreTwoNewRowsEachWithSevenLanguages() {
        #expect(MagicKeyRoundNineCatalogData.rows.count == 2, "\(MagicKeyRoundNineCatalogData.rows.count)")
        for row in MagicKeyRoundNineCatalogData.rows {
            #expect(Set(row.translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others), "\(row.key)")
        }
    }

    @Test(arguments: (MagicKeyRoundNineCatalogData.rows + MagicKeyRoundNineCatalogData.changedRows).map(\.key))
    func theCatalogHoldsTheRoundNineTextWithEveryTranslation(_ key: String) throws {
        let row = try #require((MagicKeyRoundNineCatalogData.rows + MagicKeyRoundNineCatalogData.changedRows).first { $0.key == key })
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = MagicKeyRoundSevenCatalogAcceptanceTests.states(entry)
        for (language, text) in row.translations.sorted(by: { $0.key < $1.key }) {
            #expect(translated[language] == text, "\(language) of \"\(key)\": found \"\(translated[language] ?? "none")\", wanted \"\(text)\"")
            #expect(states[language] == "translated", "\(language) of \"\(key)\": state \(states[language] ?? "none"), wanted translated")
        }
        if let wanted = row.chinese {
            #expect(entry["comment"] as? String == wanted, "zh-Hans of \"\(key)\": found \"\(entry["comment"] as? String ?? "none")\", wanted \"\(wanted)\"")
        }
    }

    @Test func theDeletedTextsAreAbsentNotStale() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in MagicKeyRoundNineCatalogData.deletedKeys {
            let present = strings.keys.filter { Cleanup079FalseTextAcceptanceTests.plain($0) == Cleanup079FalseTextAcceptanceTests.plain(english) }
            #expect(present.isEmpty, "\"\(english)\" is still in the catalog (live or stale): \(present)")
        }
    }

    @Test func theTraditionalChineseTextsOfTheNameSentencesHaveNoFixedSpaceAroundTheName() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for row in MagicKeyRoundNineCatalogData.changedRows.dropFirst(2) {
            let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(row.key, in: strings))
            let text = Cleanup079FalseTextAcceptanceTests.translations(entry)["zh-Hant"] ?? ""
            #expect(!text.contains(" 佔用") && !text.contains("在 %") && !text.contains("$@ 裡"), "fixed space round a name in \"\(text)\"")
        }
    }

    @Test func noLiveRoundNineTextHasThreeDotsOrAPlainSpaceInsideGermanQuotes() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for row in MagicKeyRoundNineCatalogData.rows {
            let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(row.key, in: strings))
            for (language, text) in Cleanup079FalseTextAcceptanceTests.translations(entry) {
                #expect(!text.contains("..."), "\(language): \(text)")
                if language == "de" { #expect(!text.contains("„ ") && !text.contains(" “"), "\(row.key): \(text)") }
            }
        }
    }
}
