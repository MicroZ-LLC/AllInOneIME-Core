import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #18 (finding "A key mention in one footer part can hide a
// collision in another", Scripts/key-names.py `is_word_after_key`), written by a separate agent (AGENTS.md rules 11 and
// 20): the implementer never edits this file; if a test looks wrong, say so in the PR.
//
// The script leaves a translated key name alone when a footer's translation says it no more often than the footer's
// English says that key (the trap "Space picks words; … Space again runs it": "Espace … Espace" is the key both times).
// It counts over the whole footer, so a key the English names in one part covers the same word said as an ordinary word
// in another part. "Space picks · type @ first for commands" translated "Space sélectionne · Espace réservé aux
// commandes": the English names Space once (part 1), the French says "Espace" once (part 2, where the English names no
// key), and nothing is reported; "Espace" is generated, and the panel draws it as a keycap at the start of part 2.
//
// The rule, as the review says it: the exception holds only where the translated occurrence corresponds to a key mention
// in the same footer part. A word said after a key in a part whose English doesn't name that key there is a collision,
// as any other: --check fails naming it, and it is not generated.
//
// Must not change: today's catalog (Cleanup079KeyNamesAcceptanceTests, Cleanup079KeyNamesSinglePartAcceptanceTests), and
// the exception itself where it holds part by part (the second test below).
@Suite(.serialized)
struct Cleanup079KeyNamesSamePartAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    /// The review's footer, in today's catalog (PanelPresenter: the panel's footer while words are offered).
    static let footer = "Space picks · type @ first for commands"

    /// The review's example, word for word: French "Space sélectionne · Espace réservé aux commandes" (today's catalog
    /// translates "Space" as "Espace" in French). The check fails naming "Espace", and it is not generated.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameSaidAsAWordInAPartWhoseEnglishNamesNoKeyIsCaught() throws {
        // Fails today: is_word_after_key (key-names.py:104-108) compares the counts over the whole footer, so the English
        // "Space" of part 1 covers the French "Espace" of part 2.
        let translation = "Space s\u{00E9}lectionne \u{00B7} Espace r\u{00E9}serv\u{00E9} aux commandes"
        let catalog = try SinglePart.catalog { strings in
            var entry = try #require(strings[Self.footer] as? [String: Any], "the premise: the footer \"\(Self.footer)\" in today's catalog")
            var localizations = try #require(entry["localizations"] as? [String: Any])
            let space = try #require(strings["Space"] as? [String: Any], "the premise: the key's entry \"Space\"")
            let french = ((space["localizations"] as? [String: Any])?["fr"] as? [String: Any])?["stringUnit"] as? [String: Any]
            try #require(french?["value"] as? String == "Espace", "the premise: today's catalog translates \"Space\" as \"Espace\" in French")
            localizations["fr"] = SinglePart.unit(translation)
            entry["localizations"] = localizations
            strings[Self.footer] = entry
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let check = try Script.run(folder, ["--check"])
        #expect(check.status != 0 && check.output.contains("\"Espace\""),
                "--check passes with \"Espace\" said as a word in a part whose English names no key (\"\(translation)\"): \(check.output)")
        let written = try Script.writeFresh(folder)
        #expect(!written.contains("\"Espace\""), "\"Espace\" generated as a key name: the panel draws it as a keycap in \"\(translation)\"")
    }

    /// The exception part by part (must not change, passes today): a footer whose English names Space in both of its
    /// parts, the second time inside the sentence ("Space picks · type @ first, then Space for commands"), translated with
    /// "Espace" at the same places. Each "Espace" is the key named in its own part: nothing is reported, and "Espace"
    /// stays generated. A fix that drops the exception, or reads only the key at the start of a part, fails here.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameSaidWhereTheSamePartOfTheEnglishNamesTheKeyIsNoCollision() throws {
        let english = "Space picks \u{00B7} type @ first, then Space for commands"
        let translation = "Espace s\u{00E9}lectionne \u{00B7} tapez @ d\u{2019}abord, puis Espace pour les commandes"
        let catalog = try SinglePart.catalog { strings in
            try #require(strings[english] == nil, "the premise: no entry \"\(english)\" today")
            strings[english] = ["comment": "空格 选词 · 先打 @ 再按空格用命令", "localizations": ["fr": SinglePart.unit(translation)]] as [String: Any]
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appendingPathComponent("Core").appendingPathComponent(Script.generated)
        try FileManager.default.removeItem(at: file)
        let write = try Script.run(folder, [])
        #expect(write.status == 0 && !write.output.contains("translates a key's name"),
                "\"Espace\", the key named in the same part of the English, was taken for a word: \(write.output)")
        let written = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        #expect(written.contains("\"Espace\""), "\"Espace\" (Space) no longer generated:\n\(written)")
        let check = try Script.run(folder, ["--check"])
        #expect(check.status == 0, "--check after the write: \(check.output)")
    }
}
