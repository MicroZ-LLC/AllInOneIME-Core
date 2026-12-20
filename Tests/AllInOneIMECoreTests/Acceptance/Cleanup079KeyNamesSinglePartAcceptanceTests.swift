import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Cleanup079KeyNamesSinglePartAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests

    static let footer = "%@ / Esc as typed"
    static let languages = ["de", "es", "fr", "ja", "ko", "pt-BR", "zh-Hant"]

    static func word(_ prefix: String, _ language: String) -> String {
        prefix + language.replacingOccurrences(of: "-", with: "").lowercased()
    }

    static func unit(_ value: String) -> [String: Any] { ["stringUnit": ["state": "translated", "value": value]] }

    static func catalog(_ change: (inout [String: Any]) throws -> Void) throws -> Data {
        var root = try #require(try JSONSerialization.jsonObject(with: Script.realCatalog()) as? [String: Any])
        var strings = try #require(root["strings"] as? [String: Any])
        try #require(strings["Delete"] == nil, "the premise: the core's catalog has no entry \"Delete\" today")
        try change(&strings)
        root["strings"] = strings
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
    }

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameThatIsAWordOfASinglePartFooterIsCaught() throws {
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

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func theReviewsExampleUnveraendertIsCaught() throws {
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

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aWordOfASinglePartTextWithoutALeadingKeyIsNoCollision() throws {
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

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func todaysCatalogReportsNoCollisionAndKeepsSpacesNames() throws {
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
