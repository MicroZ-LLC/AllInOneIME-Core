import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct Cleanup079KeyNamesLanguageAcceptanceTests {
    typealias Script = Cleanup079KeyNamesAcceptanceTests
    typealias SinglePart = Cleanup079KeyNamesSinglePartAcceptanceTests

    static let footer = "Space picks \u{00B7} type @ first, then Delete for commands"
    static let name = "Espace"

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

    @Test(.enabled(if: Script.python3, Comment(rawValue: Script.noPython)))
    func aWordExcusedOnlyByAnotherLanguagesKeyNameIsCaught() throws {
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
