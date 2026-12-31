import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct ZhuyinAndWubiInThePackTests {
    let root = TestScratch.temporary("pack-zhuyin-\(UUID().uuidString)", isDirectory: true)
    var store: LanguagePackStore { LanguagePackStore(directory: root.appendingPathComponent("packs", isDirectory: true)) }
    var pack: URL { store.folder(.chinesePinyin) }
    var user: URL { root.appendingPathComponent("Rime", isDirectory: true) }

    static let compiled: [PinyinScheme: [String]] = [
        .zhuyin: ["bopomofo.schema.yaml", "bopomofo.prism.bin", "terra_pinyin.table.bin", "terra_pinyin.reverse.bin"],
        .wubi: ["wubi86.schema.yaml", "wubi86.prism.bin", "wubi86.table.bin", "wubi86.reverse.bin"],
    ]

    private func write(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func installPack(version: String, with names: [String]) throws {
        for name in LanguagePack.chinesePinyin.requiredFiles + (LanguagePack.chinesePinyin.ownFiles?.files ?? []) + names {
            try write("# \(name)", pack.appendingPathComponent(name))
        }
        try JSONEncoder().encode(LanguagePackRecord(id: "zh-pinyin", version: version, source: .library))
            .write(to: pack.appendingPathComponent("install.json"))
    }

    private func compile(_ scheme: PinyinScheme) throws {
        for name in try #require(Self.compiled[scheme]) { try write("compiled", user.appendingPathComponent("build/\(name)")) }
    }

    private func config(_ scheme: PinyinScheme) -> Config {
        var config = Config.fresh
        config.setOrder([Language.chinese, .english])
        config.pinyinScheme = scheme.rawValue
        return config
    }

    private func listed() throws -> [String]? {
        PinyinScheme.listedSchemas(try String(contentsOf: user.appendingPathComponent("default.custom.yaml"), encoding: .utf8))
    }

    @Test(arguments: [PinyinScheme.zhuyin, .wubi])
    func theDataTheEarlierAppLinkedIsMissedOnceThatAppIsGone(_ scheme: PinyinScheme) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try installPack(version: "1.1.0", with: [])
        let app = root.appendingPathComponent("App.app/data", isDirectory: true)
        for name in scheme.packData { try write("# \(name)", app.appendingPathComponent(name)) }
        try store.linkData(.chinesePinyin, from: app, names: scheme.packData)
        #expect(!store.lacksFiles(.chinesePinyin, for: config(scheme)), "as the earlier app left it")

        try FileManager.default.removeItem(at: app)
        try store.linkData(.chinesePinyin, from: nil, names: scheme.packData)
        #expect(store.lacksFiles(.chinesePinyin, for: config(scheme)))
        #expect(!store.lacksFiles(.chinesePinyin, for: config(.full)), "pinyin needs none of it")
    }

    @Test(arguments: [PinyinScheme.zhuyin, .wubi])
    func whoTypedThatWayGoesOnUntilTheNewPackIsThere(_ scheme: PinyinScheme) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try installPack(version: "1.1.0", with: [])
        try compile(scheme)
        #expect(try PinyinScheme.applySchemaList(scheme, userDir: user, sharedData: pack) == .written)
        #expect(try listed() == ["rime_ice", scheme.rawValue], "librime types with what it compiled before")
        #expect(Doctor.Facts.Pack.of(.chinesePinyin, in: store, for: config(scheme), rimeUserFolder: user) == .outdated)

        try installPack(version: "1.2.0", with: scheme.packData)
        #expect(try PinyinScheme.applySchemaList(scheme, userDir: user, sharedData: pack) == .unchanged)
        #expect(Doctor.Facts.Pack.of(.chinesePinyin, in: store, for: config(scheme), rimeUserFolder: user) == .installed)
    }

    @Test(arguments: [PinyinScheme.zhuyin, .wubi])
    func whoNeverTypedThatWayTypesPinyinUntilThen(_ scheme: PinyinScheme) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try installPack(version: "1.1.0", with: [])
        #expect(try PinyinScheme.applySchemaList(scheme, userDir: user, sharedData: pack) == .unchanged, "full pinyin's, as with none")
        #expect(Doctor.Facts.Pack.of(.chinesePinyin, in: store, for: config(scheme), rimeUserFolder: user) == .lacksFiles)

        try compile(scheme)
        let partial = try #require(Self.compiled[scheme]?.last)
        try FileManager.default.removeItem(at: user.appendingPathComponent("build/\(partial)"))
        #expect(try PinyinScheme.applySchemaList(scheme, userDir: user, sharedData: pack) == .unchanged, "a compile cut short types nothing")
    }

    @Test(arguments: [(PinyinScheme.zhuyin, "Zhuyin"), (.wubi, "Wubi 86")])
    func theDoctorNamesTheWayOfTyping(_ scheme: PinyinScheme, _ name: String) {
        var facts = Doctor.Facts()
        facts.config = config(scheme)
        facts.packs = [.chinese: .lacksFiles]
        let finding = Doctor.findings(facts, language: "en").first { $0.area == .languagePacks && $0.status == .warning }
        #expect(finding?.detail == "\(name) needs a newer Chinese language pack; until then pinyin types as before")
        #expect(finding?.fix == .downloadPack(.chinese))
    }
}
