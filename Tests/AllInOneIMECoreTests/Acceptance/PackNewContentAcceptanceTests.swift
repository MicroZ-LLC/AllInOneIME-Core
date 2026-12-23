import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("New coding languages and new Lua data files need no new app", .serialized)
struct PackNewContentAcceptanceTests {
    static let builtIn = ["Not added", "Python", "Java", "Go", "TypeScript", "JavaScript", "C", "C++"]

    private struct Settings {
        let folder = TestScratch.temporary("new-content-\(UUID().uuidString)", isDirectory: true)
        let service: SettingsService
        var packs: CodingPackStore { CodingPackStore(directory: folder.appendingPathComponent("CodingPacks", isDirectory: true)) }
        var config: URL { folder.appendingPathComponent("config.json") }

        init(_ json: String) throws {
            let plugins = folder.appendingPathComponent("plugins", isDirectory: true), config = folder.appendingPathComponent("config.json")
            try FileManager.default.createDirectory(at: plugins, withIntermediateDirectories: true)
            try Data(json.utf8).write(to: config)
            service = SettingsService(store: SettingsStore(configURL: config), platform: .mac, library: PluginLibrary(directory: plugins),
                                      secrets: .inMemory())
        }

        func install(_ language: String, _ title: String) throws {
            let pack = CodingLanguagePack(language: language, title: title, version: "1.0.0", keywords: ["let"], snippets: [])
            try packs.keep(JSONEncoder().encode(pack), language: language)
        }

        var choices: [String] { service.document().field("codingLanguage")?.choices?.map(\.label) ?? [] }
        func cleanUp() { try? FileManager.default.removeItem(at: folder) }
    }

    @Test func aLanguageTheAppHasNeverHeardOfIsInTheSettingsOnceItIsInstalledAndCanBeChosen() async throws {
        let settings = try Settings(#"{"inputLanguages": ["zh", "en"]}"#)
        defer { settings.cleanUp() }
        try await withInterfaceLanguage("en") {
            #expect(settings.choices == Self.builtIn, "the control")
            try settings.install("rust", "Rust")
            try settings.install("c#", "C Sharp")
            #expect(settings.choices == Self.builtIn + ["C Sharp", "Rust"])
            let rust = settings.service.document().field("codingLanguage")?.choices?.first { $0.label == "Rust" }
            #expect(rust?.value == .string("rust"))
            #expect((try? settings.service.set("codingLanguage", to: .string("rust")).get()) != nil)
            #expect(try Config.load(from: settings.config).codingLanguage == "rust")
            #expect(settings.choices == Self.builtIn + ["C Sharp", "Rust"], "chosen and installed is one line, not two")
            #expect(settings.service.document().field("codingLanguage")?.value == .string("rust"))
        }
    }

    @Test func anInstalledBuiltInLanguageIsNotInTheSettingsTwice() async throws {
        let settings = try Settings(#"{"inputLanguages": ["zh", "en"], "codingLanguage": "java"}"#)
        defer { settings.cleanUp() }
        try await withInterfaceLanguage("en") {
            for (language, title) in CodingLanguagePack.offered { try settings.install(language, title) }
            #expect(settings.choices == Self.builtIn)
        }
    }

    @Test func theChosenLanguageIsInTheSettingsEvenIfItsPackIsNotInstalled() async throws {
        let settings = try Settings(#"{"inputLanguages": ["zh", "en"], "codingLanguage": "zig"}"#)
        defer { settings.cleanUp() }
        try await withInterfaceLanguage("en") {
            try settings.install("rust", "Rust")
            #expect(settings.choices == Self.builtIn + ["Rust", "zig"])
            #expect(settings.service.document().field("codingLanguage")?.value == .string("zig"))
            try settings.install("zig", "Zig")
            #expect(settings.choices == Self.builtIn + ["Rust", "Zig"], "installed, it has its title")
            try settings.packs.remove("zig")
            #expect(settings.choices == Self.builtIn + ["Rust", "zig"])
        }
    }

    @Test(arguments: [nil, "java", "rust", "zig"] as [String?])
    func theListOfTheAppsWindowsAndMenuHasTheChosenLanguageOnceWhetherItIsInstalledOrNot(chosen: String?) {
        var config = Config.default
        config.codingLanguage = chosen
        func titles(_ installed: [(String, String)]) -> [String] {
            CodingLanguagePack.choices(config, installed: installed.map {
                CodingLanguagePack(language: $0.0, title: $0.1, version: "1.0.0", keywords: ["let"], snippets: [])
            }).map(\.title)
        }
        let builtIn = Array(Self.builtIn.dropFirst())
        #expect(titles([]) == builtIn + (chosen == nil || chosen == "java" ? [] : [chosen ?? ""]))
        #expect(titles([("java", "Java"), ("rust", "Rust")]) == builtIn + ["Rust"] + (chosen == "zig" ? ["zig"] : []))
        #expect(titles([("rust", "Rust"), ("zig", "Zig")]) == builtIn + ["Rust", "Zig"])
    }

    static let newData = ["lua/new_words.db": "\u{0}\u{1}words", "lua/pinyin_tips.txt": "a tip a line", "lua/table.TSV": "a\tb",
                          "lua/opencc.v2.json": "{}", "lua/empty.dat": ""]

    @Test(arguments: PackSwitchRig.Caller.allCases)
    func aPackWithNewDataFilesInItsLuaFolderIsInstalledWithThem(caller: PackSwitchRig.Caller) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        let new = try rig.publish("1.1.0", adding: Self.newData.merging(["lua/LICENSE": "a licence", "lua/deep/er/tool.lua": "return {}"]) { $1 })
        try rig.offer(new)
        #expect(try await rig.update(by: caller))
        #expect(rig.holds(new.files) && rig.look == "live 1.1.0")
    }

    struct Refused: Sendable, CustomTestStringConvertible {
        let path: String
        var bytes = "\u{0}data"
        var testDescription: String { path }
        var name: Substring { path.split(separator: "/").last ?? "" }
    }

    static let refused = [
        Refused(path: "lua/native.so"), Refused(path: "lua/native.dylib"), Refused(path: "lua/native.SO"), Refused(path: "lua/tool.sh"),
        Refused(path: "lua/tool.Py"), Refused(path: "lua/tool.exe"), Refused(path: "lua/program"), Refused(path: "lua/.db"),
        Refused(path: "lua/deep/words.db"), Refused(path: "lua/deep/tips.txt"), Refused(path: "lua/deep/LICENSE"),
        Refused(path: "lua/compiled.lua", bytes: "\u{1B}Lua"), Refused(path: "lua/compiled.luac", bytes: "\u{1B}Lua"),
        Refused(path: "lua/compiled.db", bytes: "\u{1B}Lua"), Refused(path: "lua/compiled.txt", bytes: "\u{1B}Lua"),
        Refused(path: "lua/deep/compiled.lua", bytes: "\u{1B}Lua"), Refused(path: "lua/tool.LUA", bytes: "return {}"),
    ]

    @Test(arguments: refused)
    func whatIsNoScriptAndNoPlainDataStaysOut(_ refused: Refused) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try rig.offer(rig.publish("1.1.0", adding: Self.newData.merging([refused.path: refused.bytes]) { $1 }))
        let before = rig.everything
        let error = LanguagePackError.invalidContent("lua/ holds only Lua scripts and data files (\(refused.name))")
        await #expect(throws: error) { try await rig.click() }
        #expect(rig.changes(since: before) == [] && rig.shell.count(.types) == 0)
    }

    @Test(arguments: ["app", "bundle", "framework", "Plugin"])
    func dataInsideAFolderThatIsAProgramStaysOut(kind: String) async throws {
        let rig = try PackSwitchRig()
        defer { rig.cleanUp() }
        try rig.offer(rig.publish("1.1.0", adding: ["lua/words.\(kind)/words.lua": "return {}"]))
        let before = rig.everything
        await #expect(throws: LanguagePackError.self) { try await rig.click() }
        #expect(rig.changes(since: before) == [] && rig.shell.count(.types) == 0)
    }

    @Test(arguments: ["words.db", "script.lua"])
    func aLinkInTheLuaFolderStaysOutWhateverItsNameIs(name: String) throws {
        let folder = TestScratch.temporary("new-content-\(UUID().uuidString)", isDirectory: true), files = FileManager.default
        defer { try? files.removeItem(at: folder) }
        try PackSwitchRig.write(PackSwitchRig.files(.chinesePinyin, "1.1.0").merging(Self.newData) { $1 }, to: folder)
        #expect(throws: Never.self, "the control: without the link it is fine") { try LanguagePackStore.validate(folder, pack: .chinesePinyin) }
        let link = folder.appendingPathComponent("lua/\(name)")
        try files.createSymbolicLink(at: link, withDestinationURL: folder.appendingPathComponent("default.yaml"))
        #expect(throws: LanguagePackError.self) { try LanguagePackStore.validate(folder, pack: .chinesePinyin) }
    }

    #if !os(Windows)
    @Test func aDataFileMarkedAsAProgramIsNoProgramOnceItIsTaken() throws {
        let folder = TestScratch.temporary("new-content-\(UUID().uuidString)", isDirectory: true), files = FileManager.default
        defer { try? files.removeItem(at: folder) }
        try PackSwitchRig.write(PackSwitchRig.files(.chinesePinyin, "1.1.0").merging(Self.newData) { $1 }, to: folder)
        let marked = folder.appendingPathComponent("lua/new_words.db").path
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: marked)
        let isTaken = (try? LanguagePackStore.validate(folder, pack: .chinesePinyin)) != nil
        #expect(!isTaken || !files.isExecutableFile(atPath: marked))
    }
    #endif

    @Test(arguments: [LanguagePack.koreanHangul, .hindiPhonetic])
    func aPackOfAnotherLanguageMayStillHaveNoLuaFolderAtAll(pack: LanguagePack) async throws {
        let rig = try PackSwitchRig(pack)
        defer { rig.cleanUp() }
        try rig.offer(rig.publish("1.1.0", adding: ["lua/words.txt": "words"]))
        await #expect(throws: LanguagePackError.self) { try await rig.click() }
        #expect(rig.look == "live 1.0.0" && rig.holds(rig.old))
    }
}
