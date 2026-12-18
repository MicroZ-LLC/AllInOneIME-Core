import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #18 at becd9f1 (finding "The jargon template's example
// heading bypasses localization", JargonLibrary.swift:46), with the maintainer's decision, written by a separate agent
// (AGENTS.md rules 11 and 20): the implementer never edits this file; if a test looks wrong, say so in the PR.
//
// PR #18 put the template's header and command hint through the catalog (Cleanup079JargonHeaderLanguageAcceptanceTests,
// Cleanup079JargonTemplateLanguageAcceptanceTests), but the lines under them are still hard-coded in Chinese: the
// heading "# 例：" and the examples "# bandwidth：精力、时间", "# 抓手：着力点". A user with another interface language gets
// localized instructions followed by Chinese-only examples.
//
// The maintainer's decision: the example heading and the example lines are localized in every language the header and
// the instructions are in (English, Simplified Chinese, and the 7 languages the catalog translates them into), each
// line still a comment ("#" first), the template still an empty list. Seen through `JargonLibrary.template` read in a
// test's own language (`$scopedLanguage`), the catalog's translations served to this test only
// (`CatalogLookupForTests`). The example lines are those after the line naming the command; the first of them is the
// heading, each one after it an example: uncommented, it is one entry of the list with its meaning (as today), so that
// the examples stay examples of the format. How the implementer splits them into catalog entries is free: a line, a line
// without its "# ", or several lines together, each found by its English (a `key:` of its own too).
//
// Chinese characters: none in English, German, Spanish, French or Portuguese, and none (nor kana) in Korean. Japanese
// and Traditional Chinese are written with them ("例" is Japanese too): there the lines are held to the catalog's own
// translation instead, as the header's test does. Must not change: Simplified Chinese with "@" gives today's template
// byte for byte (Cleanup079JargonTemplateLanguageAcceptanceTests.inSimplifiedChineseWithAtTheTemplateIsTodaysByteForByte).
struct Cleanup079JargonExamplesLanguageAcceptanceTests {
    typealias Hint = Cleanup079JargonTemplateLanguageAcceptanceTests

    /// The template's example lines: the lines after the one that names the command, blank ones aside.
    static func examples(_ template: String) -> [String] {
        let lines = template.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.contains("improve") }) else { return [] }
        return lines[(index + 1)...].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Characters of the Chinese, Japanese and Korean scripts: Han, kana, Hangul, CJK punctuation and full-width forms
    /// ("："). `hangul`: Hangul counts too.
    static func cjk(_ text: String, hangul: Bool) -> [Character] {
        text.filter { character in
            character.unicodeScalars.contains { scalar in
                let v = scalar.value
                let han = (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) || (0xF900...0xFAFF).contains(v)
                let kana = (0x3040...0x30FF).contains(v), marks = (0x3000...0x303F).contains(v) || (0xFF00...0xFFEF).contains(v)
                let korean = (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) || (0x3130...0x318F).contains(v)
                return han || kana || marks || (hangul && korean)
            }
        }
    }

    /// What every language's template keeps: every line a comment, no entry, a heading and at least one example, each
    /// example uncommented one entry with its meaning.
    static func expectAList(_ template: String, _ language: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let lines = template.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        #expect(lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") },
                "\(language): a line that isn't a comment: \(lines)", sourceLocation: sourceLocation)
        #expect(JargonLibrary.parse(template).isEmpty, "\(language): entries in the template: \(JargonLibrary.parse(template))",
                sourceLocation: sourceLocation)
        let examples = Self.examples(template)
        #expect(examples.count >= 2, "\(language): no example heading and example under the instructions: \(examples)",
                sourceLocation: sourceLocation)
        for line in examples.dropFirst() {
            let uncommented = JargonLibrary.parse(String(line.trimmingCharacters(in: .whitespaces).dropFirst()))
            #expect(uncommented.count == 1 && uncommented.allSatisfy { !$0.meaning.isEmpty },
                    "\(language): the example \"\(line)\", uncommented, isn't a term with its meaning: \(uncommented)",
                    sourceLocation: sourceLocation)
        }
    }

    /// The catalog keys, among those `language` translates, that are the English example lines (`english`): a line, a
    /// line without its leading "# " (or "#"), or several lines in a row; a key by its text or by its English (a `key:`
    /// of its own). With the lines no key covers.
    static func exampleKeys(_ english: [String], in language: String) -> (keys: Set<String>, missing: [String]) {
        var candidates: [String: Set<Int>] = [:]
        for start in english.indices {
            for end in start..<english.count {
                candidates[english[start...end].joined(separator: "\n"), default: []].formUnion(start...end)
            }
            let line = english[start]
            for prefix in ["# ", "#"] where line.hasPrefix(prefix) {
                candidates[String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces), default: []].insert(start)
            }
        }
        let table = CatalogLookupForTests.tables[language] ?? [:], sources = CatalogLookupForTests.tables["en"] ?? [:]
        var keys = Set<String>(), covered = Set<Int>()
        for key in table.keys {
            guard let lines = candidates[key] ?? sources[key].flatMap({ candidates[$0] }) else { continue }
            keys.insert(key)
            covered.formUnion(lines)
        }
        return (keys, english.indices.filter { !covered.contains($0) }.map { english[$0] })
    }

    @Test func inEnglishTheExampleHeadingAndExamplesAreEnglish() throws {
        // Fails today: the heading "# 例：" and the examples "# bandwidth：精力、时间", "# 抓手：着力点" are hard-coded in
        // Chinese (JargonLibrary.swift:46-48) in every language.
        for trigger in ["@", ";"] {
            let template = Hint.template("en", trigger)
            let examples = Self.examples(template)
            let chinese = Self.cjk(examples.joined(separator: "\n"), hangul: true)
            #expect(chinese.isEmpty, "the English template's example lines have Chinese (\(String(chinese))): \(examples)")
            Self.expectAList(template, "en \(trigger)")
        }
    }

    /// In each language the catalog translates the header into, the example heading and examples are the catalog's
    /// translations of the English ones, still comments, still examples.
    @Test(arguments: Cleanup079KeyNamesSinglePartAcceptanceTests.languages)
    func theExamplesAreTheCatalogsTranslation(_ language: String) throws {
        // Fails today: no catalog entry for the example lines; they are the Chinese ones in every language.
        let english = Self.examples(Hint.template("en", "@"))
        try #require(english.count >= 2, "the premise: the English template has an example heading and examples: \(english)")
        let found = Self.exampleKeys(english, in: language)
        #expect(found.missing.isEmpty, "the catalog has no \(language) translation of the English example lines \(found.missing)")
        try #require(!found.keys.isEmpty)
        CatalogLookupForTests.serve(found.keys, in: [language])

        let template = Hint.template(language, ";")
        let examples = Self.examples(template), text = examples.joined(separator: "\n")
        for key in found.keys.sorted() {
            let translation = try #require(CatalogLookupForTests.tables[language]?[key])
            #expect(text.contains(translation.trimmingCharacters(in: .whitespacesAndNewlines)),
                    "the \(language) example lines aren't the catalog's \"\(translation)\": \(examples)")
        }
        #expect(examples != english, "the \(language) example lines are the English ones: \(examples)")
        if !["ja", "zh-Hant"].contains(language) {
            let foreign = Self.cjk(text, hangul: language != "ko")
            #expect(foreign.isEmpty, "the \(language) example lines have Chinese or Japanese (\(String(foreign))): \(examples)")
        }
        Self.expectAList(template, language)
    }

    /// Must not change (passes today): Simplified Chinese keeps its heading and examples (byte for byte: the template
    /// test pins the whole template), every line a comment, each example a term with its meaning.
    @Test func inSimplifiedChineseTheExamplesStayAList() {
        for trigger in ["@", ";"] {
            Self.expectAList(Hint.template("zh-Hans", trigger), "zh-Hans \(trigger)")
        }
    }
}
