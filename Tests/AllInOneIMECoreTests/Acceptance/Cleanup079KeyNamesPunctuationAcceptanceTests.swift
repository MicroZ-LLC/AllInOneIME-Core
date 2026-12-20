import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Cleanup079KeyNamesPunctuationAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    static let footer = "Space picks · type @ first for commands"
    static let name = "Suppr."

    static func delete(_ strings: inout [String: Any]) {
        strings["Delete"] = ["comment": "删除", "localizations": ["fr": SinglePart.unit(Self.name)]] as [String: Any]
    }

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aKeyNameEndingInAPeriodSaidAsAWordIsCaught() throws {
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
