import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #18 at becd9f1 (finding "An unrelated language can hide a
// footer collision", Scripts/key-names.py:126), written by a separate agent (AGENTS.md rules 11 and 20): the implementer
// never edits this file; if a test looks wrong, say so in the PR.
//
// `translated` pools, for each translated name, the English key names it translates in any language (`found[value]`),
// and `is_word_after_key` excuses a footer's word when the same part of the English names any of those keys as often. So
// a translation in one language excuses a collision in another: with German "Delete" translated "Espace", the English
// part "type @ first, then Delete for commands" names Delete once, and that excuses French "Espace" said as an ordinary
// word at the start of the same part ("Espace réservé : …"), though in French "Espace" translates only Space, which that
// part of the English never names. Nothing is reported, "Espace" stays generated, and the panel draws it as a keycap.
//
// The rule, as the review says it: the generated set stays one for every language, and the exception counts only the
// keys that the footer's own language translates as that word. Must not change: the exception within one language (the
// second test: the German footer saying "Espace" where its English names Delete, the key German translates so), and
// today's catalog (Cleanup079KeyNamesAcceptanceTests).
@Suite(.serialized)
struct Cleanup079KeyNamesLanguageAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    /// A footer of two parts, not in today's catalog: its first part starts with a key, its second names Delete.
    static let footer = "Space picks \u{00B7} type @ first, then Delete for commands"
    static let name = "Espace"

    /// The real catalog with "Delete" (a name of `PanelModel.keyNames`) translated "Espace" in German only, and the
    /// footer above translated in `localizations` (language: text).
    static func catalog(_ localizations: [String: String]) throws -> Data {
        try SinglePart.catalog { strings in
            try #require(strings[Self.footer] == nil, "the premise: no entry \"\(Self.footer)\" today")
            let space = try #require(strings["Space"] as? [String: Any], "the premise: the key's entry \"Space\"")
            let french = ((space["localizations"] as? [String: Any])?["fr"] as? [String: Any]).flatMap { $0["stringUnit"] as? [String: Any] }
            try #require(french?["value"] as? String == Self.name, "the premise: today's catalog translates Space \"\(Self.name)\" in French")
            strings["Delete"] = ["comment": "删除", "localizations": ["de": SinglePart.unit(Self.name)]] as [String: Any]
            strings[Self.footer] = ["comment": "空格 选词 \u{00B7} 先打 @ 再按删除用命令",
                                    "localizations": localizations.mapValues(SinglePart.unit)] as [String: Any]
        }
    }

    /// The review's case: French "Espace choisir · Espace réservé : tapez d’abord @ pour les commandes", whose second
    /// part says "Espace" (the French for Space) as an ordinary word where the English names Delete, not Space. The
    /// check fails naming "Espace", and it is not generated.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aWordExcusedOnlyByAnotherLanguagesKeyNameIsCaught() throws {
        // Fails today: translated (key-names.py:123-126) pools German's "Delete" with French's "Space" under "Espace",
        // so the English "Delete" of part 2 excuses the French "Espace" there (is_word_after_key: 1 > 0 + 1 is false).
        let translation = "Espace choisir \u{00B7} Espace r\u{00E9}serv\u{00E9} : tapez d\u{2019}abord @ pour les commandes"
        let folder = try Script.layout(catalog: Self.catalog(["fr": translation]))
        defer { try? FileManager.default.removeItem(at: folder) }

        let check = try Script.run(folder, ["--check"])
        #expect(check.status != 0 && check.output.contains("\"\(Self.name)\""),
                "--check doesn't name \"\(Self.name)\", said as a word in French \"\(translation)\": \(check.output)")
        let written = try Script.writeFresh(folder)
        #expect(!written.contains("\"\(Self.name)\""),
                "\"\(Self.name)\" generated as a key name: the panel draws it as a keycap in \"\(translation)\"")
    }

    /// Must not change (passes today): the German footer "Leertaste wählt · tippe zuerst @, dann Espace für Befehle"
    /// says "Espace" where its English names Delete, the key German translates "Espace": the key itself, no collision.
    /// Nothing is reported, and "Espace" is generated. A fix that drops the exception, or counts no language's keys,
    /// fails here.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aWordExcusedByItsOwnLanguagesKeyNameStaysNoCollision() throws {
        let translation = "Leertaste w\u{00E4}hlt \u{00B7} tippe zuerst @, dann Espace f\u{00FC}r Befehle"
        let folder = try Script.layout(catalog: Self.catalog(["de": translation]))
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appendingPathComponent("Core").appendingPathComponent(Script.generated)
        try FileManager.default.removeItem(at: file)
        let write = try Script.run(folder, [])
        #expect(write.status == 0 && !write.output.contains("translates a key's name"),
                "\"\(Self.name)\", German's Delete named where the English names Delete, was taken for a word: \(write.output)")
        let written = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        #expect(written.contains("\"\(Self.name)\""), "\"\(Self.name)\" not generated:\n\(written)")
        let check = try Script.run(folder, ["--check"])
        #expect(check.status == 0, "--check after the write: \(check.output)")
    }
}
