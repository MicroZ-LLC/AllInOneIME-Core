import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyRoundSevenCatalogAcceptanceTests {
    static let rows = MagicKeyRoundSevenCatalogData.rows

    static func states(_ entry: [String: Any]) -> [String: String] {
        (entry["localizations"] as? [String: Any] ?? [:]).compactMapValues {
            (($0 as? [String: Any])?["stringUnit"] as? [String: Any])?["state"] as? String
        }
    }

    @Test func thereAreTwentySevenRowsEachWithSevenLanguages() {
        #expect(Self.rows.count == 27, "\(Self.rows.count)")
        for row in Self.rows {
            #expect(Set(row.translations.keys) == Set(Cleanup079FalseTextAcceptanceTests.others), "\(row.key)")
        }
    }

    @Test(arguments: MagicKeyRoundSevenCatalogData.rows.map(\.key))
    func theCatalogHoldsTheTextLiveWithEveryTranslation(_ key: String) throws {
        let row = try #require(Self.rows.first { $0.key == key })
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = Self.states(entry)
        for (language, text) in row.translations.sorted(by: { $0.key < $1.key }) {
            #expect(translated[language] == text, "\(language): \"\(translated[language] ?? "none")\", wanted \"\(text)\"")
            #expect(states[language] == "translated", "\(language): state \(states[language] ?? "none")")
        }
        let chinese = entry["comment"] as? String ?? ""
        if let wanted = row.chinese {
            #expect(chinese == wanted, "zh-Hans of \"\(key)\": \"\(chinese)\"")
        } else {
            #expect(!chinese.isEmpty, "\"\(key)\" has no zh-Hans")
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

    @Test func theGermanTextsHaveNoSpaceInsideTheirQuotes() {
        for row in Self.rows {
            let german = row.translations["de"] ?? ""
            #expect(!german.contains("„ ") && !german.contains(" “"), "\(row.key): \(german)")
        }
    }

    @Test func noLiveCatalogEntryHasAPlainSpaceInsideGermanQuotes() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let magic = Set(Self.rows.map(\.key)).union(MagicKeyTextAcceptanceTests.newTexts)
        for (key, value) in strings where value["extractionState"] as? String != "stale" && magic.contains(Cleanup079FalseTextAcceptanceTests.plain(key)) {
            let german = Cleanup079FalseTextAcceptanceTests.translations(value)["de"] ?? ""
            #expect(!german.contains("„ ") && !german.contains(" “"), "\(key): \(german)")
        }
    }

    static let replacedTexts = [
        "Pressed anywhere, it opens the commands.",
        "Typed at the start of a line, it opens the commands.",
        "%@ moves or edits text: use ⌥Space.",
        "A key alone is needed for typing: use ⌥Space.",
        "Hold one modifier and press one key, like ⌥Space.",
        "Apps use ⌘ with a letter, digit or symbol for their menu shortcuts, so %@ can't open the commands.",
        "The magic key must be one symbol, not a letter, digit or space. These work: %@",
        "Right now %@ doesn't reach AllInOneIME (%@). %@ still opens the commands at the start of a line.",
        "%@ belongs to %@: it never reaches an input method.",
        "%@ is a macOS keyboard shortcut: it never reaches an input method.",
    ]

    @Test func theTextsThisRoundReplacedAreNoLongerLive() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in Self.replacedTexts {
            #expect(Cleanup079FalseTextAcceptanceTests.entry(english, in: strings) == nil, "\"\(english)\" is still live")
        }
    }

    static let oldSentences = ["The magic key must be one symbol", "魔法键只能是一个符号"]

    @Test func noLiveCatalogEntryStillSaysTheMagicKeyMustBeOneSymbol() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for (key, value) in strings where value["extractionState"] as? String != "stale" {
            let texts = [key, value["comment"] as? String ?? ""] + Cleanup079FalseTextAcceptanceTests.translations(value).values
            for text in texts {
                for old in Self.oldSentences { #expect(!text.contains(old), "\"\(old)\" in the live entry \"\(key)\"") }
            }
        }
    }

    @Test func noSourceFileStillSaysTheMagicKeyMustBeOneSymbol() throws {
        let root = Cleanup079FalseTextAcceptanceTests.catalogURL.deletingLastPathComponent().deletingLastPathComponent()
        let sources = root.appendingPathComponent("Sources")
        let walker = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            checked += 1
            for old in Self.oldSentences { #expect(!text.contains(old), "\"\(old)\" in \(url.lastPathComponent)") }
        }
        #expect(checked > 100, "\(checked) source files read")
    }
}
