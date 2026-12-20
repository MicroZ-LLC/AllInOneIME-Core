import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, MemorySecrets(), SuggestionsOneAtATime())
struct SettingsV2PerAppAcceptanceTests {
    typealias Apps = SettingsV2Apps
    typealias JSON = AIConfig.JSONValue

    static let bank = "com.example.bank"

    func service(_ text: String, platform: SettingsPlatform = .mac) throws -> (service: SettingsService, store: SettingsStore, url: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("settings-v2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let store = SettingsStore(configURL: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: store, platform: platform, library: library), store, url)
    }

    func appProfiles(in url: URL) throws -> [String: JSON] {
        let file = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        guard let apps = file["appProfiles"] else { return [:] }
        guard case let .object(profiles)? = JSON(apps) else { Issue.record("appProfiles isn't an object"); return [:] }
        return profiles
    }

    func synced(_ config: Config) -> [String: JSON] { ICloudSync.values(of: config, in: Set(ICloudSync.Category.allCases)) }

    func offered(_ field: SettingsDocument.Field?) -> [JSON] {
        (field?.choices ?? []).filter { $0.disabled != true && $0.value != .null }.map(\.value)
    }

    func refused(_ result: Result<Void, SettingsProblem>) -> Bool {
        if case let .failure(problem) = result { return problem.code == .badValue }
        return false
    }

    static let theTwo: [JSON] = [.string("title"), .string("titleAndLink"), .string("markdownLink")]

    static let oldFile = """
        {
          "uiLanguage": "en",
          "inputLanguages": ["zh", "en"],
          "codingLanguage": "python",
          "suggestionsInsert": "id",
          "appProfiles": {
            "com.tinyspeck.slackmacgap": {"inputLanguage": "en", "translateAlways": true, "noAI": true, "suggestionsInsert": "titleAndLink"},
            "com.apple.mail": {"rewriteStyles": ["委婉", "正式"], "typeOut": false},
            "com.apple.dt.Xcode": {"inputLanguage": "code", "autocomplete": true, "suggestions": false},
            "com.example.bank": {"noAI": true},
            "com.apple.Terminal": {"suggestionsInsert": "source", "typeOut": true},
            "com.apple.Notes": {"suggestionsInsert": "id", "autocomplete": false, "rewriteStyles": []}
          }
        }
        """

    @Test func onlyWithTitleAndWithTitleAndLinkAreOffered() {
        #expect(SuggestionsInsert.offered == [.title, .titleAndLink, .markdownLink])
        UIText.$scopedLanguage.withValue("en") {
            #expect(SuggestionsInsert.offered.map(\.label) == ["With title", "With title and link", "Markdown link"])
        }
    }

    @Test(arguments: SettingsPlatform.allCases)
    func everywhereTheTwoAreOffered(_ platform: SettingsPlatform) throws {
        let (service, _, url) = try service(#"{"uiLanguage": "en"}"#, platform: platform)
        let field = try #require(service.document().field("suggestionsInsert"))
        #expect(field.value == nil, "unset: the source's own")
        #expect(offered(field) == Self.theTwo, "\(field.choices ?? [])")
        #expect(refused(service.set("suggestionsInsert", to: .string("id"))))
        #expect(refused(service.set("suggestionsInsert", to: .string("source"))))
        #expect((try? service.set("suggestionsInsert", to: .string("titleAndLink")).get()) != nil)
        #expect(try Config.load(from: url).suggestionsInsert == .titleAndLink)
    }

    @Test(arguments: SettingsPlatform.allCases, ["id", "source"])
    func anOldChoiceEverywhereIsShownUntilRestored(_ platform: SettingsPlatform, _ old: String) throws {
        let (service, _, url) = try service(#"{"uiLanguage": "en", "suggestionsInsert": "\#(old)"}"#, platform: platform)
        let field = try #require(service.document().field("suggestionsInsert"))
        #expect(field.value == .string(old))
        let shown = field.choices?.first { $0.value == .string(old) }
        #expect(shown?.label == (old == "id" ? "ID only" : "Source's default") && shown?.disabled == true, "\(field.choices ?? [])")
        #expect(offered(field) == Self.theTwo)
        #expect(try Config.load(from: url).suggestionsInsert == SuggestionsInsert(rawValue: old), "honored as it is")
        #expect((try? service.set("suggestionsInsert", to: .null).get()) != nil)
        #expect(try Config.load(from: url).suggestionsInsert == nil)
        #expect(service.document().field("suggestionsInsert")?.value == nil)
        #expect(refused(service.set("suggestionsInsert", to: .string(old))))
    }

    @Test(arguments: SettingsPlatform.allCases)
    func anAppsOwnOffersTheTwoAndShowsAnOldOne(_ platform: SettingsPlatform) throws {
        let text = """
            {"uiLanguage": "en", "appProfiles": {
              "com.tinyspeck.slackmacgap": {"suggestionsInsert": "id", "noAI": true},
              "com.apple.Terminal": {"suggestionsInsert": "source"},
              "com.apple.mail": {"suggestionsInsert": "title"}}}
            """
        let (service, _, url) = try service(text, platform: platform)
        let document = service.document()
        func field(_ app: String) -> SettingsDocument.Field? { document.field("apps.\(app).suggestionsInsert") }
        for app in [Apps.slack, Apps.terminal, Apps.mail] {
            #expect(offered(field(app)) == Self.theTwo + [.string("off")], "\(app): \(field(app)?.choices ?? [])")
        }
        let slack = field(Apps.slack)?.choices?.first { $0.value == .string("id") }
        #expect(field(Apps.slack)?.value == .string("id") && slack?.label == "ID only" && slack?.disabled == true)
        let terminal = field(Apps.terminal)?.choices?.first { $0.value == .string("source") }
        #expect(field(Apps.terminal)?.value == .string("source") && terminal?.label == "Source's default" && terminal?.disabled == true)
        #expect((try? service.set("apps.\(Apps.slack).suggestionsInsert", to: .null).get()) != nil)
        #expect(try Config.load(from: url).profile(for: Apps.slack) == AppProfile(noAI: true))
        #expect((try? service.set("apps.\(Apps.terminal).suggestionsInsert", to: .string("titleAndLink")).get()) != nil)
        #expect(try Config.load(from: url).profile(for: Apps.terminal)?.suggestionsInsert == .titleAndLink)
        #expect(refused(service.set("apps.\(Apps.mail).suggestionsInsert", to: .string("id"))))
        #expect(refused(service.set("apps.\(Apps.mail).suggestionsInsert", to: .string("source"))))
        #expect(try Config.load(from: url).profile(for: Apps.mail)?.suggestionsInsert == .title)
    }

    @Test func theOldValuesStillPutInWhatTheySay() async throws {
        try await withInterfaceLanguage("en") {
            let text = """
                {"suggestionsInsert": "id", "appProfiles": {
                  "com.tinyspeck.slackmacgap": {"suggestionsInsert": "source"},
                  "com.apple.mail": {"suggestionsInsert": "titleAndLink"}}}
                """
            let settings = try JSONDecoder().decode(Config.self, from: Data(text.utf8)).suggestionsSettings()
            #expect(settings.insert == .id && settings.insert(for: Apps.slack) == .source && settings.insert(for: Apps.mail) == .titleAndLink)
            let expected = [
                (SuggestionsApps.editor, SuggestionsInsertChoiceTests.github(.id, .ordinary)),
                (Apps.slack, SuggestionsInsertChoiceTests.github(.source, .chat)),
                (Apps.mail, SuggestionsInsertChoiceTests.github(.titleAndLink, .ordinary)),
            ]
            for (app, inserted) in expected {
                let world = try SuggestionsInsertChoiceTests.githubWorld()
                world.switches.insert = settings.insert
                world.switches.appInserts = settings.appInserts
                let field = world.field(app: app)
                field.type("#12")
                #expect(field.settle { field.issuesShown == ["#1234", "#1299"] }, "\(app): \(field.rows.map(\.text))")
                field.host.send(.pick(0))
                #expect(field.document == inserted, "\(app)")
            }
        }
    }

    @Test(arguments: SettingsPlatform.allCases)
    func anUpgradeLeavesAppProfilesAsTheyAre(_ platform: SettingsPlatform) throws {
        let (service, store, url) = try service(Self.oldFile, platform: platform)
        let original = try Data(contentsOf: url)
        let written = try appProfiles(in: url)
        _ = service.document()
        store.save()
        store.refresh()
        #expect(try Data(contentsOf: url) == original, "nothing written")

        let config = try Config.load(from: url)
        let slack = config.profile(for: Apps.slack), xcode = config.profile(for: Apps.xcode), notes = config.profile(for: Apps.notes)
        #expect(slack?.inputLanguage == .english && slack?.translateAlways == true && slack?.noAI == true && slack?.suggestionsInsert == .titleAndLink)
        #expect(config.profile(for: Apps.mail)?.typeOut == false)
        #expect(xcode?.startingInput == .code && xcode?.autocomplete == true && xcode?.suggestions == false)
        #expect(config.profile(for: Self.bank)?.noAI == true)
        #expect(config.profile(for: Apps.terminal)?.suggestionsInsert == .source && config.profile(for: Apps.terminal)?.typeOut == true)
        #expect(notes?.suggestionsInsert == .id && notes?.autocomplete == false)
        #expect(config.suggestionsInsert == .id)

        let values = synced(config)
        #expect(values["suggestionsInsert"] == .string("id"))
        for (app, profile) in written {
            guard case var .object(fields) = profile else { Issue.record("\(app)"); continue }
            for own in ICloudSync.thisMacsOwnAppFields { fields[own] = nil }
            #expect(values[ICloudSync.appPrefix + app] == (fields.isEmpty ? nil : .object(fields)), "\(app)")
        }

        #expect((try? service.set("suggestions", to: .bool(false)).get()) != nil)
        #expect(try Config.load(from: url).suggestions == false)
        #expect(try appProfiles(in: url) == written)
    }

    @Test func settingsV2LeavesAppProfilesAloneButForRemove() throws {
        let (service, store, url) = try service(Self.oldFile)
        let written = try appProfiles(in: url)
        let profiles = store.config.appProfiles
        let values = synced(store.config).filter { $0.key.hasPrefix(ICloudSync.appPrefix) }
        #expect((try? service.set("suggestionsInsert", to: .string("title")).get()) != nil)
        #expect((try? service.set("suggestionsInsert", to: .null).get()) != nil)
        _ = service.document()
        #expect(!store.config.previousAppSettings(appName: Apps.name).isEmpty)
        let learned = LearnedStore(file: nil, autocomplete: AutocompleteStore(), temperature: TemperatureSupport(file: nil))
        _ = learned.items(appName: Apps.name)
        learned.forgetAll()
        store.save()
        #expect(try appProfiles(in: url) == written)
        #expect(store.config.appProfiles == profiles)
        #expect(synced(store.config).filter { $0.key.hasPrefix(ICloudSync.appPrefix) } == values)
    }

    @Test func theExplicitRemoveChangesThatAppAlone() throws {
        let (_, store, url) = try service(Self.oldFile)
        let written = try appProfiles(in: url)
        let before = synced(store.config)
        store.config.removePreviousAppSettings(for: Apps.slack)
        store.save()
        var file = try appProfiles(in: url)
        #expect(file[Apps.slack] == .object(["noAI": .bool(true), "suggestionsInsert": .string("titleAndLink")]))
        for (app, profile) in written where app != Apps.slack { #expect(file[app] == profile, "\(app)") }
        var after = synced(store.config)
        for key in Set(before.keys).union(after.keys) where key != ICloudSync.appPrefix + Apps.slack {
            #expect(after[key] == before[key], "\(key)")
        }
        #expect(after[ICloudSync.appPrefix + Apps.slack] == .object(["noAI": .bool(true), "suggestionsInsert": .string("titleAndLink")]))

        store.config.removePreviousAppSettings(for: Apps.mail)
        store.save()
        file = try appProfiles(in: url)
        #expect(file[Apps.mail] == nil && store.config.profile(for: Apps.mail) == nil)
        for (app, profile) in written where app != Apps.slack && app != Apps.mail { #expect(file[app] == profile, "\(app)") }
        after = synced(store.config)
        #expect(after[ICloudSync.appPrefix + Apps.mail] == nil)
    }

    @Test func thePreviousSettingsShowOnlyWhenAnAppHasOne() {
        var config = Config.default
        config.appProfiles = [Self.bank: AppProfile(noAI: true), Apps.mail: AppProfile(suggestionsInsert: .title)]
        #expect(config.previousAppSettings(appName: Apps.name).isEmpty)
        config.changeProfile(for: Apps.mail) { $0.typeOut = true }
        let rows = config.previousAppSettings(appName: Apps.name)
        #expect(rows.map(\.app) == [Apps.mail] && rows.first?.fields == [.typeOut], "\(rows)")
    }

    @Test func eachPreviousFieldMakesARow() {
        var code = AppProfile()
        code.startingInput = .code
        var all = AppProfile(inputLanguage: .english, typeOut: true, noAI: true, translateAlways: true,
                             autocomplete: false, suggestions: false, suggestionsInsert: .title)
        all.startingInput = .language(.french)
        let cases: [(String, AppProfile, [AppProfile.PreviousField])] = [
            ("com.example.language", AppProfile(inputLanguage: .english), [.startingInput]),
            ("com.example.code", code, [.startingInput]),
            ("com.example.translate", AppProfile(translateAlways: true), [.translateAlways]),
            ("com.example.always", AppProfile(autocomplete: true), [.autocomplete]),
            ("com.example.never", AppProfile(autocomplete: false), [.autocomplete]),
            ("com.example.typed", AppProfile(typeOut: true), [.typeOut]),
            ("com.example.nottyped", AppProfile(typeOut: false), [.typeOut]),
            ("com.example.all", all, AppProfile.PreviousField.allCases),
        ]
        var config = Config.default
        for (app, profile, _) in cases { config.appProfiles[app] = profile }
        config.appProfiles[Self.bank] = AppProfile(noAI: true, suggestionsInsert: .titleAndLink)
        config.appProfiles["com.example.nosuggestions"] = AppProfile(suggestions: false)
        let rows = config.previousAppSettings(appName: { _ in nil })
        #expect(Set(rows.map(\.app)) == Set(cases.map(\.0)), "\(rows.map(\.app))")
        for (app, _, fields) in cases {
            #expect(rows.first { $0.app == app }?.fields == fields, "\(app)")
        }
    }

    @Test func aRowSaysWhatIsSet() {
        var config = Config.default
        config.appProfiles = [Apps.slack: AppProfile(inputLanguage: .english, noAI: true, translateAlways: true)]
        UIText.$scopedLanguage.withValue("en") {
            let row = config.previousAppSettings(appName: Apps.name).first
            #expect(row?.fields == [.startingInput, .translateAlways])
            let text = row?.text ?? ""
            #expect(text.hasPrefix("Slack") && text.contains("English") && text.contains("Translate as You Type"), "\(text)")
        }
        UIText.$scopedLanguage.withValue("zh-Hans") {
            let text = config.previousAppSettings(appName: Apps.name).first?.text ?? ""
            #expect(text.contains("Slack") && text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }, "\(text)")
        }
    }

    @Test func removeClearsThoseFieldsOfThatAppAlone() {
        var config = Config.default
        config.appProfiles = [
            Apps.slack: AppProfile(inputLanguage: .english, typeOut: true, noAI: true, translateAlways: true,
                                   autocomplete: true, suggestions: false, suggestionsInsert: .title),
            "com.apple.Mail": AppProfile(typeOut: false),
            Self.bank: AppProfile(noAI: true),
        ]
        config.removePreviousAppSettings(for: Apps.slack)
        #expect(config.profile(for: Apps.slack) == AppProfile(noAI: true, suggestions: false, suggestionsInsert: .title))
        #expect(config.profile(for: Apps.mail) == AppProfile(typeOut: false) && config.profile(for: Self.bank) == AppProfile(noAI: true))
        #expect(config.previousAppSettings(appName: Apps.name).map(\.app) == ["com.apple.Mail"])
        config.removePreviousAppSettings(for: Apps.mail)
        #expect(config.profile(for: Apps.mail) == nil && config.appProfiles.count == 2)
        #expect(config.previousAppSettings(appName: Apps.name).isEmpty)
    }

    @Test func anOldAlwaysAutocompleteIsListedNeverLearned() {
        var config = Config.default
        config.autocomplete = false
        config.appProfiles = [Apps.notes: AppProfile(autocomplete: true)]
        let autocomplete = AutocompleteStore()
        let learned = LearnedStore(file: nil, autocomplete: autocomplete, temperature: TemperatureSupport(file: nil))
        #expect(Autocomplete.isOn(in: Apps.notes, config: config, stopped: autocomplete.stopped(in: Apps.notes)))
        UIText.$scopedLanguage.withValue("en") {
            let row = config.previousAppSettings(appName: Apps.name).first
            #expect(row?.app == Apps.notes && row?.fields == [.autocomplete])
            #expect(row?.text.contains("Notes") == true && row?.text.contains("Autocomplete") == true, "\(row?.text ?? "")")
        }
        #expect(learned.items(appName: Apps.name).isEmpty)
        config.removePreviousAppSettings(for: Apps.notes)
        #expect(!Autocomplete.isOn(in: Apps.notes, config: config, stopped: autocomplete.stopped(in: Apps.notes)))
        #expect(learned.items(appName: Apps.name).isEmpty)
        #expect(config.previousAppSettings(appName: Apps.name).isEmpty)
    }

    @Test func thePreviousFieldsAreHonoredUntilRemoved() {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        config.setOrder([OutputLanguage.english, .chinese])
        config.typeOut = false
        config.autocomplete = false
        var xcode = AppProfile(autocomplete: true, suggestions: false)
        xcode.startingInput = .code
        config.appProfiles = [Apps.slack: AppProfile(inputLanguage: .english, translateAlways: true),
                              Apps.mail: AppProfile(typeOut: true), Apps.xcode: xcode]
        func translatesAlways(_ app: String) -> Bool {
            var mode = TranslateMode.State()
            if case .entered = mode.activated(app: app, last: nil, config: config) { return true }
            return false
        }
        #expect(config.startingInput(in: Apps.slack, among: [.chinese, .english], code: true) == .language(.english))
        #expect(config.startingInput(in: Apps.xcode, among: [.chinese, .english], code: true) == .code)
        #expect(translatesAlways(Apps.slack) && !translatesAlways(Apps.mail))
        #expect(config.applying(app: Apps.mail).typeOut)
        #expect(Autocomplete.isOn(in: Apps.xcode, config: config, stopped: false), "always, even in a code editor with the switch off")
        #expect(config.suggestionsSettings().apps.first { $0.key.caseInsensitiveCompare(Apps.xcode) == .orderedSame }?.value == false)
        for app in [Apps.slack, Apps.mail, Apps.xcode] { config.removePreviousAppSettings(for: app) }
        #expect(config.startingInput(in: Apps.slack, among: [.chinese, .english], code: true) == .language(.chinese))
        #expect(config.startingInput(in: Apps.xcode, among: [.chinese, .english], code: true) == .language(.chinese))
        #expect(!translatesAlways(Apps.slack))
        #expect(!config.applying(app: Apps.mail).typeOut)
        #expect(!Autocomplete.isOn(in: Apps.xcode, config: config, stopped: false))
        #expect(config.suggestionsSettings().apps.first { $0.key.caseInsensitiveCompare(Apps.xcode) == .orderedSame }?.value == false)
    }
}
