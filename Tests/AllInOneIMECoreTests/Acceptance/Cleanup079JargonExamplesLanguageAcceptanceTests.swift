import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079JargonExamplesLanguageAcceptanceTests {
    typealias Hint = Cleanup079JargonTemplateLanguageAcceptanceTests

    static func examples(_ template: String) -> [String] {
        let lines = template.components(separatedBy: "\n")
        guard let index = lines.firstIndex(where: { $0.contains("improve") }) else { return [] }
        return lines[(index + 1)...].filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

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
        for trigger in ["@", ";"] {
            let template = Hint.template("en", trigger)
            let examples = Self.examples(template)
            let chinese = Self.cjk(examples.joined(separator: "\n"), hangul: true)
            #expect(chinese.isEmpty, "the English template's example lines have Chinese (\(String(chinese))): \(examples)")
            Self.expectAList(template, "en \(trigger)")
        }
    }

    @Test(arguments: Cleanup079KeyNamesSinglePartAcceptanceTests.languages)
    func theExamplesAreTheCatalogsTranslation(_ language: String) throws {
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

    @Test func inSimplifiedChineseTheExamplesStayAList() {
        for trigger in ["@", ";"] {
            Self.expectAList(Hint.template("zh-Hans", trigger), "zh-Hans \(trigger)")
        }
    }
}
