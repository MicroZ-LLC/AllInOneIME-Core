import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct Cleanup079ImproveTranslatesAcceptanceTests {
    typealias Field = SettingsDocument.Field

    static let languages = ["en", "zh-Hans"]

    func service(_ json: String, platform: SettingsPlatform) throws -> (SettingsService, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("cleanup079-improve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(json.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library, secrets: .inMemory()), url)
    }

    static func config(_ language: String, _ rest: String) -> String {
        #"{"uiLanguage": "\#(language)", "provider": "anthropic", "inputLanguages": ["zh", "en"]"# + (rest.isEmpty ? "" : ", " + rest) + "}"
    }

    static func allFields(_ document: SettingsDocument) -> [Field] {
        func all(_ fields: [Field]) -> [Field] {
            fields.flatMap { field in [field] + (field.items ?? []).flatMap { all($0.fields ?? []) } }
        }
        return document.sections.flatMap { all($0.fields) }
    }

    @Test(arguments: [SettingsPlatform.mac, .windows])
    func offTheDocumentHasNoImproveTranslatesField(platform: SettingsPlatform) async throws {
        for language in Self.languages {
            for rest in ["", #""improveTranslates": false"#] {
                let (service, url) = try service(Self.config(language, rest), platform: platform)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                let document = await withInterfaceLanguage(language) { service.document() }
                let left = Self.allFields(document).filter { $0.id == "improveTranslates" }
                #expect(left.isEmpty, "\(platform), \(language), \(rest.isEmpty ? "no key" : rest): \(left.map(\.label))")
                let writing = document.sections.first { $0.id == "writing" }
                #expect(writing?.fields.contains { $0.id == "outputLanguages" } == true, "\(platform), \(language): \(writing?.fields.map(\.id) ?? [])")
            }
        }
    }

    @Test(arguments: [SettingsPlatform.mac, .windows])
    func onTheFieldShowsAndRestoringTheDefaultTakesItAway(platform: SettingsPlatform) async throws {
        for (language, label) in [("en", "@improve also translates"), ("zh-Hans", "@improve 同时翻译")] {
            let (service, url) = try service(Self.config(language, #""improveTranslates": true"#), platform: platform)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let document = await withInterfaceLanguage(language) { service.document() }
            let writing = try #require(document.sections.first { $0.id == "writing" }, "\(platform), \(language): no writing section")
            let field = try #require(writing.fields.first { $0.id == "improveTranslates" }, "\(platform), \(language): on, no field")
            #expect(field.kind == .toggle && field.value == .bool(true) && field.label == label, "\(platform), \(language): \(field)")
            let set = await withInterfaceLanguage(language) { service.set("improveTranslates", to: .bool(false)) }
            #expect((try? set.get()) != nil, "\(platform), \(language): \(set)")
            #expect(try Config.load(from: url).improveTranslates == false)
            let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            #expect(json["improveTranslates"] as? Bool == false || json["improveTranslates"] == nil, "\(json)")
            let after = await withInterfaceLanguage(language) { service.document() }
            #expect(after.field("improveTranslates") == nil, "\(platform), \(language): the field stays after Restore Default")
        }
    }

    @Test func onTheLabelNamesTheCommandWithTheMagicKey() async throws {
        let (service, url) = try service(Self.config("en", #""improveTranslates": true, "commandTrigger": "~""#), platform: .mac)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let document = await withInterfaceLanguage("en") { service.document() }
        #expect(document.field("improveTranslates")?.label == "~improve also translates", "\(String(describing: document.field("improveTranslates")))")
    }

    @Test func theKeyIsStillReadWrittenAndSynced() throws {
        let on = try JSONDecoder().decode(Config.self, from: Data(#"{"improveTranslates": true}"#.utf8))
        #expect(on.improveTranslates)
        let written = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(on)) as? [String: Any])
        #expect(written["improveTranslates"] as? Bool == true)
        #expect(try JSONDecoder().decode(Config.self, from: Data("{}".utf8)).improveTranslates == false)
        #expect(ICloudSync.settingsKeys.contains("improveTranslates"))
    }

    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func improveAsked() -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.commands = Command.catalog([])
        _ = c.handleKeyDown(at)
        for ch in "improve" { _ = c.handleKeyDown(k(String(ch))) }
        _ = c.handleKeyDown(tab)
        for ch in "hello" { _ = c.handleKeyDown(k(String(ch))) }
        _ = c.handleKeyDown(enterKey)
        return c
    }

    func presenter(improveTranslates: Bool) -> PanelPresenter {
        var config = Config.default
        config.setOrder([OutputLanguage("ja")])
        config.improveTranslates = improveTranslates
        return PanelPresenter(config: config, language: "en", terms: .mac)
    }

    @Test func onImproveAloneTranslatesToo() throws {
        let c = improveAsked()
        try #require(c.isAIChat, "the premise: @improve's conversation, asked: \(c.draft)")
        let on = presenter(improveTranslates: true).model(for: c)
        #expect(on.chat?.title == "@improve · Translate into Japanese", "\(String(describing: on.chat?.title))")
        #expect(on.status == .loading("Translating…"), "\(on.status)")
        let off = presenter(improveTranslates: false).model(for: c)
        #expect(off.chat?.title == "@improve · Polish", "\(String(describing: off.chat?.title))")
        #expect(off.status == .loading("Polishing…"), "\(off.status)")
        let improve = Command.improve
        #expect(WritingMode.parse(improve, "hello", improveTranslates: true) == (.both, "hello"))
        #expect(WritingMode.parse(improve, "hello", improveTranslates: false) == (.improve, "hello"))
    }

    @Test func offTheTwoCommandsTogetherStillGiveBoth() {
        #expect(WritingMode.parse(Command.improve, "@translate 你好") == (.both, "你好"))
        #expect(WritingMode.parse(Command.translate, "@improve 你好") == (.both, "你好"))
        #expect(WritingMode.parse(Command.improve, "@translate 你好", improveTranslates: false) == (.both, "你好"))
        #expect(WritingMode.parse(Command.translate, "@improve 你好", improveTranslates: false) == (.both, "你好"))
    }
}
