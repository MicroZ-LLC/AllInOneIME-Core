import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #18 at fbcd7ad (finding "The jargon file's editing
// instructions remain Chinese-only", JargonLibrary.swift:41), written by a separate agent (AGENTS.md rules 11 and 20): the
// implementer never edits this file; if a test looks wrong, say so in the PR.
//
// PR #18 put the template's command hint (its second line) through the interface-language lookup
// (Cleanup079JargonTemplateLanguageAcceptanceTests). Its first line, the header that says how to write the list (one term
// per line, its meaning after "：", "=" or Tab, lines starting with # ignored), is still hard-coded in Chinese: a user
// with another interface language gets a translated hint under Chinese-only editing instructions.
//
// What must happen: the header goes through the catalog as the hint does (`tr`, `make strings`), still a comment (its
// leading "#" kept in every language), and still says how a meaning is separated and what "#" does. Seen through the
// name the shell uses, `JargonLibrary.template`, read in a test's own language (`$scopedLanguage`; the catalog's
// translation served to this test only, `CatalogLookupForTests`). Must not change: Simplified Chinese with "@" gives
// today's template byte for byte (Cleanup079JargonTemplateLanguageAcceptanceTests). Not asked here: the example lines
// ("# 例：" and the two terms), which the review doesn't name.
struct Cleanup079JargonHeaderLanguageAcceptanceTests {
    typealias Hint = Cleanup079JargonTemplateLanguageAcceptanceTests

    /// The template's header: its first line.
    static func header(_ template: String) -> String? {
        template.components(separatedBy: "\n").first
    }

    /// A catalog format's text between its placeholders (%@, %1$@), each piece trimmed, none empty.
    static func pieces(_ format: String) -> [String] {
        format.replacingOccurrences(of: "%%", with: "%")
            .replacingOccurrences(of: "%(\\d+\\$)?@", with: "\u{0}", options: .regularExpression)
            .components(separatedBy: "\u{0}").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The catalog's key, among those `language` translates, that is the English header's text: every piece of it is in
    /// `english`, the longest at least 20 characters (not a key name such as "Tab"). The one with the most text.
    static func headerKey(_ english: String, in language: String) -> String? {
        let table = CatalogLookupForTests.tables[language] ?? [:]
        return table.keys.filter { key in
            let pieces = Self.pieces(key)
            return (pieces.map(\.count).max() ?? 0) >= 20 && pieces.allSatisfy { english.contains($0) }
        }.max { Self.pieces($0).joined().count < Self.pieces($1).joined().count }
    }

    @Test func inEnglishTheHeaderIsEnglishAndStillAComment() throws {
        // Fails today: the header is the Chinese "# AllInOneIME 黑话库：…" (JargonLibrary.swift:41) in every language.
        let template = Hint.template("en", ";")
        let line = try #require(Self.header(template), "no header: \(template)")
        #expect(!Hint.hasChinese(line), "the English template's header is in Chinese: \(line)")
        #expect(line.hasPrefix("# "), "the English header lost its leading \"# \" (no longer a comment): \(line)")
        #expect(line.contains("=") && line.dropFirst().contains("#"),
                "the English header no longer says how a meaning is separated (\"=\") and what \"#\" does: \(line)")
    }

    /// In each language the catalog translates, the header is the catalog's translation of the English header, still a
    /// comment.
    @Test(arguments: Cleanup079KeyNamesSinglePartAcceptanceTests.languages)
    func theHeaderIsTheCatalogsTranslationAndStillAComment(_ language: String) throws {
        // Fails today: no catalog entry; the header is the Chinese one in every language.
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
