import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Cleanup079KeyNamesSamePartAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    static let footer = "Space picks · type @ first for commands"

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameSaidAsAWordInAPartWhoseEnglishNamesNoKeyIsCaught() throws {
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
