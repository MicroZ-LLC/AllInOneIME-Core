import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, MemorySecrets())
struct Settings075Tests {
    typealias Field = SettingsDocument.Field

    static let languages = ["en", "zh-Hans"]

    static func config(_ language: String, _ rest: String = "", ai: String = #""provider": "anthropic""#) -> String {
        #"{"uiLanguage": "\#(language)", \#(ai), "inputLanguages": ["zh", "en"]"# + (rest.isEmpty ? "" : ", " + rest) + "}"
    }

    func service(_ text: String, platform: SettingsPlatform = .mac) throws -> (SettingsService, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("settings-075-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library), url)
    }

    func document(_ text: String, language: String, platform: SettingsPlatform = .mac) async throws -> SettingsDocument {
        let (service, url) = try service(text, platform: platform)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        return await withInterfaceLanguage(language) { service.document() }
    }

    static func allFields(_ document: SettingsDocument) -> [Field] {
        func all(_ fields: [Field]) -> [Field] {
            fields.flatMap { field in [field] + (field.items ?? []).flatMap { all($0.fields ?? []) } }
        }
        return document.sections.flatMap { all($0.fields) }
    }

    static func fileKeys(_ url: URL) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    @Test(arguments: languages)
    func theUseSelectionToggleLeavesTheDocument(language: String) async throws {
        for rest in ["", #""useSelection": true"#] {
            let document = try await document(Self.config(language, rest), language: language)
            let left = Self.allFields(document).filter { $0.id.localizedCaseInsensitiveContains("useSelection") }.map(\.id)
            #expect(left.isEmpty, "\(rest): \(left)")
        }
    }

    @Test(arguments: languages)
    func useSelectionOffIsNoToggleEither(language: String) async throws {
        let (service, url) = try service(Self.config(language, #""useSelection": false"#))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let document = await withInterfaceLanguage(language) { service.document() }
        #expect(!Self.allFields(document).contains { $0.id == "useSelection" && $0.kind == .toggle }, "no toggle")
        let set = await withInterfaceLanguage(language) { service.set("useSelection", to: .bool(true)) }
        #expect((try? set.get()) == nil, "no control sets it any more")
        #expect(try Config.load(from: url).useSelection == false)
    }

    @Test func theMovedAndRemovedKeysRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("settings-075-keys-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(#"""
            {"outputLanguages": ["ja", "en"], "improveTranslates": true,
             "jargonFile": "~/team-jargon.txt", "rememberQuestions": false, "questionContinueIn": ["chatgpt", "copy"],
             "useSelection": false}
            """#.utf8).write(to: url)
        func check(_ config: Config, _ when: String) {
            #expect(config.outputLanguages.map(\.code) == ["ja", "en"], "\(when)")
            #expect(config.improveTranslates, "\(when)")
            #expect(config.jargonFile == "~/team-jargon.txt", "\(when)")
            #expect(!config.rememberQuestions, "\(when)")
            #expect(config.questionContinueIn == [.chatgpt, .copy], "\(when)")
            #expect(!config.useSelection, "\(when)")
        }
        let loaded = try Config.load(from: url)
        check(loaded, "read")
        let written = folder.appendingPathComponent("written.json")
        try loaded.write(to: written)
        check(try Config.load(from: written), "written whole")
        try Config.change(at: url) { $0.maxTokens = 2500 }
        check(try Config.load(from: url), "after another change")
        let keys = try Self.fileKeys(url)
        for key in ["outputLanguages", "improveTranslates", "jargonFile", "rememberQuestions", "questionContinueIn",
                    "useSelection"] {
            #expect(keys[key] != nil, "\(key) is still the file's")
        }
        #expect(Config.allKeys.contains("useSelection") && Config.allKeys.contains("rememberQuestions"))
    }

    @Test func theMovedFieldsWriteTheSameKeys() async throws {
        let (service, url) = try service(Self.config("en", #""improveTranslates": true"#))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let changes: [(String, AIConfig.JSONValue)] = [
            ("outputLanguages", .array([.string("ja"), .string("en")])),
            ("improveTranslates", .bool(false)),
            ("jargonFile", .string("~/team-jargon.txt")),
            ("rememberQuestions", .bool(false)),
        ]
        for (id, value) in changes {
            let set = await withInterfaceLanguage("en") { service.set(id, to: value) }
            #expect((try? set.get()) != nil, "\(id): \(set)")
        }
        let config = try Config.load(from: url)
        #expect(config.outputLanguages.map(\.code) == ["ja", "en"])
        #expect(!config.improveTranslates && config.jargonFile == "~/team-jargon.txt" && !config.rememberQuestions)
        let keys = try Self.fileKeys(url)
        #expect(keys["outputLanguages"] as? [String] == ["ja", "en"])
        #expect(keys["improveTranslates"] as? Bool == false || keys["improveTranslates"] == nil)
        #expect(keys["jargonFile"] as? String == "~/team-jargon.txt")
        #expect(keys["rememberQuestions"] as? Bool == false)
    }

    @Test func readAndSearchAreNoLongerCommands() {
        let builtins = Command.builtins.map(\.name)
        let offered = Command.catalog([]).map(\.name)
        for name in ["read", "search"] {
            #expect(!builtins.contains(name), "\(name) among the built-ins: \(builtins)")
            #expect(!offered.contains(name), "\(name) offered: \(offered)")
        }
        #expect(Command.parse("@read https://example.com/page", in: Command.catalog([])) == nil)
        #expect(Command.parse("@search swift testing", in: Command.catalog([])) == nil)
        #expect(Command.parse("@read https://example.com/page") == nil)
        #expect(Command.parse("@search swift testing") == nil)
        #expect(!Command.matching("rea").map(\.name).contains("read"))
        #expect(!Command.matching("sea").map(\.name).contains("search"))
        for name in ["improve", "translate", "question", "agent", "open", "reply", "note", "reminder"] {
            #expect(offered.contains(name), "\(name): \(offered)")
        }
    }

    @Test func aWebAddressStillOpensThroughOpen() {
        #expect(Command.catalog([]).contains { $0.name == "open" })
        #expect(SearchResult.web("https://example.com/a/b")?.webURL?.host == "example.com")
        #expect(SearchResult.web("github.com/apple/swift")?.path == "https://github.com/apple/swift")
        #expect(SearchResult.web("www.apple.com")?.path == "https://www.apple.com")
        #expect(SearchResult.web("HTTPS://Example.com")?.webURL != nil)
        #expect(SearchResult.web("http://localhost:8080/a")?.webURL?.port == 8080)
        for notAnAddress in ["report.pdf", "Safari.app", "hello world", "/Users/me", "~/notes"] {
            #expect(SearchResult.web(notAnAddress) == nil, "\(notAnAddress)")
        }
    }

    @Test func theSearchSettingsAreGoneAndItsKeyStays() async throws {
        let account = "brave-search"
        try APIKeys.save("BSAsettings075test0000", account: account, label: "AllInOneIME: Brave Search")
        #expect(APIKeys.hasKeychainKey(account: account))
        for platform in [SettingsPlatform.mac, .windows] {
            for language in Self.languages {
                let (service, url) = try service(Self.config(language), platform: platform)
                defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                let document = await withInterfaceLanguage(language) { service.document() }
                #expect(!document.sections.contains { $0.id == "search" }, "\(platform) \(language): \(document.sections.map(\.id))")
                let left = Self.allFields(document).map(\.id).filter { $0.hasPrefix("search.") || $0 == "search" }
                #expect(left.isEmpty, "\(platform) \(language): \(left)")
                for section in document.sections {
                    #expect(!section.title.contains("@search") && !section.title.contains("Web Search") && !section.title.contains("网页搜索"),
                            "\(section.title)")
                }
                let tested = await service.perform(SettingsAction(field: "search.key", name: SettingsAction.test))
                #expect((try? tested.get()) == nil)
                let removed = await service.perform(SettingsAction(field: "search.key", name: SettingsAction.removeKey))
                #expect((try? removed.get()) == nil)
            }
        }
        #expect(APIKeys.hasKeychainKey(account: account), "the key saved for @search is left in the keychain")
    }

    @Test func aSavedWebSearchConfigKeyIsIgnored() async throws {
        let rest = #""maxTokens": 2500, "webSearch": {"backend": "brave", "enabled": true, "country": "us"}, "braveSearch": true"#
        let (service, url) = try service(Self.config("en", rest))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let config = try Config.load(from: url)
        #expect(config.maxTokens == 2500, "the rest of the file is read")
        #expect(!Config.allKeys.contains("webSearch") && !Config.allKeys.contains("braveSearch"))
        #expect(!Command.catalog(config.customCommands).contains { $0.name == "search" })
        let document = await withInterfaceLanguage("en") { service.document() }
        #expect(document.loadError == nil, "\(document.loadError ?? "")")
        #expect(!Self.allFields(document).contains { $0.id.hasPrefix("search.") })
        let set = await withInterfaceLanguage("en") { service.set("timeoutSeconds", to: .number(30)) }
        #expect((try? set.get()) != nil, "\(set)")
        #expect(try Config.load(from: url).timeoutSeconds == 30)
        let keys = try Self.fileKeys(url)
        #expect((keys["webSearch"] as? [String: Any])?["backend"] as? String == "brave", "left in the file untouched")
        #expect(keys["braveSearch"] as? Bool == true)
    }

    enum Apps {
        static let mail = "com.apple.mail"
        static let slack = "com.tinyspeck.slackmacgap"
        static let names = [mail: "Mail", slack: "Slack"]
        static func name(_ app: String) -> String? { names.first { $0.key.caseInsensitiveCompare(app) == .orderedSame }?.value }
    }

    static func learnedStore(in folder: URL) -> LearnedStore {
        LearnedStore(file: folder.appendingPathComponent("learned.json"), autocomplete: AutocompleteStore(),
                     temperature: TemperatureSupport(file: nil))
    }

    static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("settings-075-learned-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func theSelectionIsLearnedOffPerApp() throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = Self.learnedStore(in: folder)
        #expect(!learned.selectionOff(in: Apps.mail) && !learned.selectionOff(in: Apps.slack))
        #expect(learned.turnSelectionOff(in: Apps.mail))
        #expect(!learned.turnSelectionOff(in: Apps.mail), "already learned")
        #expect(!learned.turnSelectionOff(in: ""), "never an app without an id")
        #expect(learned.selectionOff(in: Apps.mail) && learned.selectionOff(in: Apps.mail.uppercased()))
        #expect(!learned.selectionOff(in: Apps.slack), "another app as before")
        #expect(!learned.typosOff(in: Apps.mail), "nothing else learned with it")
    }

    @Test func theLearnedListHasARowForTheSelectionOff() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = Self.learnedStore(in: folder)
        func row(_ app: String) -> String { LearnedStore.selectionOffText(app) { Apps.name($0) ?? $0 } }
        await withInterfaceLanguage("en") {
            learned.turnSelectionOff(in: Apps.mail)
            learned.turnTyposOff(in: Apps.slack)
            #expect(learned.selectionOffApps == [Apps.mail], "\(learned.selectionOffApps)")
            let typos = learned.items(appName: Apps.name)
            #expect(typos.map(\.kind) == [.typosOff(app: Apps.slack)], "\(typos)")
            #expect(row(Apps.mail).contains("Mail") && !typos.map(\.text).contains(row(Apps.mail)), "\(row(Apps.mail))")
            learned.forgetSelectionOff(in: Apps.mail.uppercased())
            #expect(!learned.selectionOff(in: Apps.mail) && learned.selectionOffApps.isEmpty)
            #expect(learned.typosOff(in: Apps.slack), "forgotten alone")
            learned.turnSelectionOff(in: Apps.mail)
            learned.forgetAll()
            #expect(!learned.selectionOff(in: Apps.mail) && learned.selectionOffApps.isEmpty && learned.items(appName: Apps.name).isEmpty)
        }
        await withInterfaceLanguage("zh-Hans") {
            #expect(row(Apps.mail).contains("Mail") && row(Apps.mail) != row(Apps.slack), "\(row(Apps.mail))")
        }
    }

    @Test func theSelectionOffOutlastsALaunch() throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = Self.learnedStore(in: folder)
        learned.turnSelectionOff(in: Apps.mail)
        #expect(learned.flush())
        let text = try String(contentsOf: folder.appendingPathComponent("learned.json"), encoding: .utf8)
        #expect(text.lowercased().contains(Apps.mail), "\(text)")
        let again = Self.learnedStore(in: folder)
        #expect(again.selectionOff(in: Apps.mail) && !again.selectionOff(in: Apps.slack))
    }

    static func sessionConfig(useSelection: Bool = true) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.useSelection = useSelection
        return config
    }

    func selectedField(in app: String, config: Config, learned: LearnedStore) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.learned = learned
        let host = FakeHost(services: services)
        host.app = app
        host.focus()
        host.document = "hello world"
        host.selection = 6..<11
        return host
    }

    func pickingImproveUsesTheSelection(_ host: FakeHost) -> Bool {
        host.press(FakeHost.at)
        host.type("i")
        host.press(FakeHost.tab)
        return host.composer.selection != nil
    }

    @Test func anAppThatLearnedTheSelectionOffDoesNotUseIt() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = Self.learnedStore(in: folder)
        let config = Self.sessionConfig()
        await withInterfaceLanguage("en") {
            #expect(pickingImproveUsesTheSelection(selectedField(in: Apps.mail, config: config, learned: learned)),
                    "before anything is learned, the selection is used")
            learned.turnSelectionOff(in: Apps.mail)
            let mail = selectedField(in: Apps.mail, config: config, learned: learned)
            #expect(!pickingImproveUsesTheSelection(mail), "learned off in Mail")
            #expect(mail.document == "hello world" && mail.marked.isEmpty && mail.inputLine != nil,
                    "written as without a selection, in the panel: \(mail.document) | \(mail.composing)")
            #expect(pickingImproveUsesTheSelection(selectedField(in: Apps.slack, config: config, learned: learned)), "Slack as before")
            for app in learned.selectionOffApps { learned.forgetSelectionOff(in: app) }
            #expect(pickingImproveUsesTheSelection(selectedField(in: Apps.mail, config: config, learned: learned)), "forgotten")
        }
    }

    @Test func theUseSelectionKeyStillTurnsItOffEverywhere() async throws {
        let folder = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let learned = Self.learnedStore(in: folder)
        let off = Self.sessionConfig(useSelection: false)
        await withInterfaceLanguage("en") {
            for app in [Apps.mail, Apps.slack] {
                let field = selectedField(in: app, config: off, learned: learned)
                #expect(!pickingImproveUsesTheSelection(field), "\(app)")
                #expect(field.document == "hello world")
            }
            #expect(learned.selectionOffApps.isEmpty && learned.items(appName: Apps.name).isEmpty,
                    "the setting isn't learned per app: \(learned.selectionOffApps)")
        }
    }
}
