import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079JargonHeaderLanguageAcceptanceTests {
    typealias Hint = Cleanup079JargonTemplateLanguageAcceptanceTests

    static func header(_ template: String) -> String? {
        template.components(separatedBy: "\n").first
    }

    static func pieces(_ format: String) -> [String] {
        format.replacingOccurrences(of: "%%", with: "%")
            .replacingOccurrences(of: "%(\\d+\\$)?@", with: "\u{0}", options: .regularExpression)
            .components(separatedBy: "\u{0}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func headerKey(_ english: String, in language: String) -> String? {
        let table = CatalogLookupForTests.tables[language] ?? [:]
        return table.keys.filter { key in
            let pieces = Self.pieces(key)
            return (pieces.map(\.count).max() ?? 0) >= 20 && pieces.allSatisfy { english.contains($0) }
        }.max { Self.pieces($0).joined().count < Self.pieces($1).joined().count }
    }

    @Test func inEnglishTheHeaderIsEnglishAndStillAComment() throws {
        let template = Hint.template("en", ";")
        let line = try #require(Self.header(template), "no header: \(template)")
        #expect(!Hint.hasChinese(line), "the English template's header is in Chinese: \(line)")
        #expect(line.hasPrefix("# "), "the English header lost its leading \"# \" (no longer a comment): \(line)")
        #expect(line.contains("=") && line.dropFirst().contains("#"),
                "the English header no longer says how a meaning is separated (\"=\") and what \"#\" does: \(line)")
    }

    @Test(arguments: Cleanup079KeyNamesSinglePartAcceptanceTests.languages)
    func theHeaderIsTheCatalogsTranslationAndStillAComment(_ language: String) throws {
        let english = try #require(Self.header(Hint.template("en", "@")), "the premise: the English template's header")
        let key = try #require(Self.headerKey(english, in: language),
                               "the catalog has no \(language) translation of the English template's header \"\(english)\"")
        let translation = try #require(CatalogLookupForTests.tables[language]?[key])
        CatalogLookupForTests.serve([key], in: [language])

        let template = Hint.template(language, ";")
        let line = try #require(Self.header(template), "no header in \(language): \(template)")
        let piece = Self.pieces(translation).max { $0.count < $1.count } ?? ""
        #expect(!piece.isEmpty && line.contains(piece), "the \(language) header isn't the catalog's \"\(translation)\": \(line)")
        #expect(line != english, "the \(language) header is the English one: \(line)")
        #expect(line.hasPrefix("#"), "the \(language) header lost its leading \"#\" (no longer a comment): \(line)")
        #expect(JargonLibrary.parse(template).isEmpty, "\(language): entries in the template: \(JargonLibrary.parse(template))")
        if !["ja", "zh-Hant"].contains(language) {
            #expect(!Hint.hasChinese(line), "the \(language) template's header is in Chinese: \(line)")
        }
    }
}
