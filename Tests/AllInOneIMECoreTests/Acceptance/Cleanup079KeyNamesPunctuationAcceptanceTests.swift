import Foundation
import Testing
@testable import AllInOneIMECore

// Acceptance tests asked for by the independent review of PR #18 at fbcd7ad (finding "Key names ending in punctuation
// bypass collision checks", Scripts/key-names.py:102), written by a separate agent (AGENTS.md rules 11 and 20): the
// implementer never edits this file; if a test looks wrong, say so in the PR.
//
// `mentions` counts the words of a footer that are a key name's translation with the punctuation around them taken off
// ("Espace." is "Espace"), but compares what is left with the name as it is. A name that itself ends in punctuation is
// then never found: French "Suppr." (Delete, as French keyboards label it) said as a word in "Space sélectionne · Suppr.
// réservée aux commandes" is stripped to "Suppr", which isn't "Suppr.", so nothing is reported and "Suppr." is generated.
// The panel (`PanelModel.isKey`) matches a footer's word exactly: "Suppr." at the start of that part is drawn as a keycap.
//
// The rule, as the review says it: a word that is the name exactly counts as a mention, before any punctuation is taken
// off. Must not change: the exception for a name said where the same part of the English names that key (the second test
// below), for a name ending in punctuation too.
@Suite(.serialized)
struct Cleanup079KeyNamesPunctuationAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    /// The review's footer, in today's catalog (PanelPresenter: the panel's footer while words are offered).
    static let footer = "Space picks · type @ first for commands"
    static let name = "Suppr."

    /// The catalog's entry "Delete" (a name of `PanelModel.keyNames`), translated in French as "Suppr.".
    static func delete(_ strings: inout [String: Any]) {
        strings["Delete"] = ["comment": "删除", "localizations": ["fr": SinglePart.unit(Self.name)]] as [String: Any]
    }

    /// The review's example, word for word: "Delete" translated "Suppr.", the footer translated "Space sélectionne ·
    /// Suppr. réservée aux commandes". The check fails naming "Suppr.", and it is not generated.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameEndingInAPeriodSaidAsAWordIsCaught() throws {
        // Fails today: mentions (key-names.py:100-102) strips the period from the footer's word "Suppr." and compares
        // "Suppr" with "Suppr.": no mention, so is_word_after_key finds nothing.
        let translation = "Space s\u{00E9}lectionne \u{00B7} Suppr. r\u{00E9}serv\u{00E9}e aux commandes"
        let catalog = try SinglePart.catalog { strings in
            var entry = try #require(strings[Self.footer] as? [String: Any], "the premise: the footer \"\(Self.footer)\" in today's catalog")
            var localizations = try #require(entry["localizations"] as? [String: Any])
            localizations["fr"] = SinglePart.unit(translation)
            entry["localizations"] = localizations
            strings[Self.footer] = entry
            Self.delete(&strings)
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let check = try Script.run(folder, ["--check"])
        #expect(check.status != 0 && check.output.contains("\"\(Self.name)\""),
                "--check doesn't name \"\(Self.name)\", said as a word in \"\(translation)\": \(check.output)")
        let written = try Script.writeFresh(folder)
        #expect(!written.contains("\"\(Self.name)\""), "\"\(Self.name)\" generated as a key name: the panel draws it as a keycap in \"\(translation)\"")
    }

    /// Must not change (passes today): "Suppr." said where the same part of the English names Delete ("Space picks · type
    /// @ first, then Delete for commands" translated "Espace sélectionne · tapez @ d’abord, puis Suppr. pour les
    /// commandes") is the key itself: nothing is reported, and "Suppr." is generated. A fix that counts every word ending
    /// in punctuation as a word after a key fails here.
    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameEndingInAPeriodSaidWhereTheEnglishNamesTheKeyIsNoCollision() throws {
        let english = "Space picks \u{00B7} type @ first, then Delete for commands"
        let translation = "Espace s\u{00E9}lectionne \u{00B7} tapez @ d\u{2019}abord, puis Suppr. pour les commandes"
        let catalog = try SinglePart.catalog { strings in
            try #require(strings[english] == nil, "the premise: no entry \"\(english)\" today")
            strings[english] = ["comment": "空格 选词 · 先打 @ 再按删除用命令", "localizations": ["fr": SinglePart.unit(translation)]] as [String: Any]
            Self.delete(&strings)
        }
        let folder = try Script.layout(catalog: catalog)
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appendingPathComponent("Core").appendingPathComponent(Script.generated)
        try FileManager.default.removeItem(at: file)
        let write = try Script.run(folder, [])
        #expect(write.status == 0 && !write.output.contains("translates a key's name"),
                "\"\(Self.name)\", the key named in the same part of the English, was taken for a word: \(write.output)")
        let written = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        #expect(written.contains("\"\(Self.name)\""), "\"\(Self.name)\" (Delete) not generated:\n\(written)")
        let check = try Script.run(folder, ["--check"])
        #expect(check.status == 0, "--check after the write: \(check.output)")
    }
}
