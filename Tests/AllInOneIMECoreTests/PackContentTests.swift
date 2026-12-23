import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct PackContentTests {
    private func pack(_ language: String, _ title: String) -> CodingLanguagePack {
        CodingLanguagePack(language: language, title: title, version: "1.0.0", keywords: ["let"], snippets: [])
    }

    @Test func theChoicesAreTheBuiltInTheInstalledThenTheChosen() {
        var config = Config.default
        config.codingLanguage = "zig"
        let choices = CodingLanguagePack.choices(config, installed: [pack("java", "Java"), pack("rust", "Rust")])
        #expect(choices.map(\.language) == CodingLanguagePack.offered.map(\.language) + ["rust", "zig"])
        #expect(choices.suffix(2).map(\.title) == ["Rust", "zig"])
        config.codingLanguage = "rust"
        #expect(CodingLanguagePack.choices(config, installed: [pack("rust", "Rust")]).suffix(1).map(\.title) == ["Rust"])
    }

    @Test(arguments: [
        ("other.db", "\u{0}db", true), ("words.txt", "words", true), ("LICENSE", "text", true), ("empty.dat", "", true),
        ("compiled.db", "\u{1B}Lua", false), ("compiled.lua", "\u{1B}Lua", false), ("evil.SO", "ELF", false), ("evil.dylib", "x", false),
        ("run", "binary", false), (".hidden", "x", false), ("sub/other.db", "\u{0}db", false), ("sub/LICENSE", "text", false),
    ])
    func onlyScriptsAndPlainDataAtTheTopOfLua(path: String, text: String, allowed: Bool) throws {
        let lua = TestScratch.temporary("pack-content-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: lua) }
        let file = lua.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        guard !allowed else { return try LanguagePackStore.validateLua(lua) }
        #expect(throws: LanguagePackError.invalidContent("lua/ holds only Lua scripts and data files (\(file.lastPathComponent))")) {
            try LanguagePackStore.validateLua(lua)
        }
    }
}
