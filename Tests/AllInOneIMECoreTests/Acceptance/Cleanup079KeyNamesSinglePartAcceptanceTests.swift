import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #8 (finding "The collision check skips single-part
// footers", Scripts/key-names.py), written by a separate agent (AGENTS.md rules 11 and 20): the implementer never edits
// this file; if a test looks wrong, say so in the PR.
//
// The panel draws "%@ / Esc as typed" (PanelPresenter+OneAt) as a footer, but key-names.py reads as footers only the
// entries whose English has " · ": a translation "%@ / Esc unverändert" with a key name translated as "unverändert" is not
// caught, and "unverändert" is generated as a key name (drawn as a keycap in that footer). Decided: a single-part footer
// with a leading key is a footer too.
//
// The rule, as the script's intent says it (its docstring: "a part that starts with a key"; `key_length`): an entry is a
// footer when a part of its English starts with a key, now with one part as well as with several. An entry whose only part
// doesn't start with a key is ordinary text: its words aren't checked (else every sentence of the catalog would be read
// as a footer), and a key name translated as one of them is generated without a complaint.
//
// Must not change: the script on today's catalog writes the file the repository has and its check passes
// (Cleanup079KeyNamesAcceptanceTests.withTodaysCatalogTheScriptWritesTheSameFileAndItsCheckPasses). A trap the test
// below names: a single-part entry may start with a key and still be a sentence that names keys later as keys ("Space
// picks words; … Space again runs it …"): the translations' "Espace", "Espacio", "Espaço", "Leertaste" there are the
// key's own name, not a word after a key, and must stay generated.
@Suite(.serialized)
struct Cleanup079KeyNamesSinglePartAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests

    static let footer = "%@ / Esc as typed"
    static let languages = ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"]

    /// A word of its own per language, in no entry of today's catalog.
    static func word(_ prefix: String, _ language: String) -> String {
        prefix + language.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func unit(_ value: String) -> [String: Any] { ["stringUnit": ["state": "translated", "value": value]] }

    /// The real catalog with `change` made to its strings, as JSON.
    static func catalog(_ change: (inout [String: Any]) throws -> Void) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: Script.realCatalog()) as? [String: Any])
        var strings = try #require(root["strings"] as? [String: Any])
        try #require(strings["Delete"] == nil, "the premise: the core's catalog has no entry \"Delete\" today")
        try change(&strings)
        root["strings"] = strings
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    /// The finding's case, in each of the 7 languages: the footer "%@ / Esc as typed" translated with a word of its own
    /// after Esc, and "Delete" (a name of `keyNames`) translated as that word. The check fails naming each word, and none
    /// is generated.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameThatIsAWordOfASinglePartFooterIsCaught() throws {
        // Fails today: footer_words (key-names.py:76) skips an entry whose English has no " · ".
        let words = Dictionary(uniqueKeysWithValues: Self.languages.map { ($0, Self.word("qqastyped", $0)) })
        let text = String(decoding: try Script.realCatalog(), as: UTF8.self)
        for word in words.values { try #require(!text.contains(word), "the premise: \(word) is new") }
        let catalog = try Self.catalog { strings in
            var entry = try #require(strings[Self.footer] as? [String: Any], "the premise: the footer \"\(Self.footer)\"")
            try #require(!Self.footer.contains(" · "), "the premise: a footer of one part")
            entry["localizations"] = words.mapValues { Self.unit("%@ / Esc " + $0) }
            strings[Self.footer] = entry
            strings["Delete"] = ["comment": "删除", "localizations": words.mapValues(Self.unit)] as [String: Any]
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let check = try Script.run(folder, ["--check"])
        #expect(check.status != 0, "--check passes with \"Delete\" translated as a word of \"\(Self.footer)\": \(check.output)")
        for (language, word) in words.sorted(by: { $0.key < $1.key }) {
            #expect(check.output.contains(word), "--check doesn't name \(language)'s \"\(word)\": \(check.output)")
        }
        let written = try Script.writeFresh(folder)
        for (language, word) in words.sorted(by: { $0.key < $1.key }) {
            #expect(!written.contains("\"\(word)\""), "\(language)'s \"\(word)\" generated as a key name:\n\(written)")
        }
    }

    /// The review's own example, word for word: German "%@ / Esc unverändert", "Delete" translated "unverändert".
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func theReviewsExampleUnveraendertIsCaught() throws {
        // Fails today, as above.
        let word = "unver\u{00E4}ndert"
        let catalog = try Self.catalog { strings in
            var entry = try #require(strings[Self.footer] as? [String: Any], "the premise: the footer \"\(Self.footer)\"")
            var localizations = entry["localizations"] as? [String: Any] ?? [:]
            localizations["de"] = Self.unit("%@ / Esc " + word)
            entry["localizations"] = localizations
            strings[Self.footer] = entry
            strings["Delete"] = ["comment": "删除", "localizations": ["de": Self.unit(word)]] as [String: Any]
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let check = try Script.run(folder, ["--check"])
        #expect(check.status != 0 && check.output.precomposedStringWithCanonicalMapping.contains(word),
                "--check doesn't name \"\(word)\" of \"%@ / Esc \(word)\": \(check.output)")
        let written = try Script.writeFresh(folder).precomposedStringWithCanonicalMapping
        #expect(!written.contains("\"\(word)\""), "\"\(word)\" generated as a key name:\n\(written)")
    }

    /// The rule's other side: an entry of one part that doesn't start with a key ("Pick it with the mouse") is ordinary
    /// text, not a footer. "Delete" translated as one of its words is generated, the write names no problem, and the
    /// check then passes.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aWordOfASinglePartTextWithoutALeadingKeyIsNoCollision() throws {
        // Must not change (passes today): such an entry isn't read as a footer.
        let english = "Pick it with the mouse"
        let words = Dictionary(uniqueKeysWithValues: Self.languages.map { ($0, Self.word("qqmouse", $0)) })
        let catalog = try Self.catalog { strings in
            try #require(strings[english] == nil, "the premise: no entry \"\(english)\" today")
            strings[english] = ["comment": "用鼠标选", "localizations": words.mapValues { Self.unit("Pick it " + $0) }] as [String: Any]
            strings["Delete"] = ["comment": "删除", "localizations": words.mapValues(Self.unit)] as [String: Any]
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appendingPathComponent("Core").appendingPathComponent(Script.generated)
        try FileManager.default.removeItem(at: file)
        let write = try Script.run(folder, [])
        #expect(write.status == 0 && !write.output.contains("translates a key's name"),
                "a text that doesn't start with a key was read as a footer: \(write.output)")
        let written = try String(contentsOf: file, encoding: .utf8)
        for (language, word) in words.sorted(by: { $0.key < $1.key }) {
            #expect(written.contains("\"\(word)\""), "\(language)'s \"\(word)\" not generated:\n\(written)")
        }
        let check = try Script.run(folder, ["--check"])
        #expect(check.status == 0, "--check after the write: \(check.output)")
    }

    /// No false positive on today's catalog with single-part footers read: a sentence that starts with a key and names
    /// keys later as keys ("Space picks words; … Space again …") reports nothing, and those translations of "Space" stay
    /// generated. (The whole-file comparison is Cleanup079KeyNamesAcceptanceTests'; this names the trap.)
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func todaysCatalogReportsNoCollisionAndKeepsSpacesNames() throws {
        // Passes today; fails with a fix that reads every single-part entry that starts with a key as a footer.
        let folder = try Script.layout(catalog: Script.realCatalog())
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Core").appendingPathComponent(Script.generated)
        try FileManager.default.removeItem(at: file)
        let write = try Script.run(folder, [])
        #expect(write.status == 0 && !write.output.contains("translates a key's name"), "today's catalog: \(write.output)")
        let written = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        for name in ["Espace", "Espacio", "Espa\u{00E7}o", "Leertaste", "スペース", "空白鍵"] {
            #expect(written.contains("\"\(name)\""), "\"\(name)\" (Space) no longer generated:\n\(written)")
        }
        let check = try Script.run(folder, ["--check"])
        #expect(check.status == 0, "--check on today's catalog: \(check.output)")
    }
}
