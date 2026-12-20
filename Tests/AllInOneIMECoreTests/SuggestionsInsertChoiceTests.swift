import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, SuggestionsOneAtATime())
struct SuggestionsInsertChoiceTests {
    func inEnglish(_ body: () throws -> Void) async rethrows { try await withInterfaceLanguage("en", body) }

    enum Place: String, CaseIterable, Sendable {
        case ordinary, chat, terminal

        var app: String {
            switch self {
            case .ordinary: return SuggestionsApps.editor
            case .chat: return SuggestionsApps.slack
            case .terminal: return "com.apple.Terminal"
            }
        }
    }

    static let choices: [SuggestionsInsert?] = [nil] + SuggestionsInsert.allCases.map(Optional.some)

    static let githubInsert = #"{ "default": ["{arg} {title}", "{arg}"], "chat": ["{arg} {title} {url}", "{arg} {url}", "{arg}"], "terminal": "{match}" }"#

    static func issue(_ number: Int, _ title: String) -> CompletionItem {
        CompletionItem(match: "#\(number)", title: "#\(number) \(title)", arg: "#\(number)",
                       variables: ["url": "https://github.com/octo-org/octo-repo/issues/\(number)", "title": title])
    }

    static let link = "https://github.com/octo-org/octo-repo/issues/1234"

    static func githubWorld() throws -> SuggestionsWorld {
        let world = SuggestionsWorld()
        try world.github(items: [issue(1234, "Fix login"), issue(1299, "Dark mode")],
                         manifest: SuggestionsPlugins.githubManifest(query: false, insert: githubInsert))
        return world
    }

    static func github(_ choice: SuggestionsInsert?, _ place: Place) -> String {
        switch (choice ?? .source, place) {
        case (.source, .ordinary): return "#1234 Fix login"
        case (.source, .chat): return "#1234 Fix login " + link
        case (.source, .terminal): return "#1234"
        case (.id, _): return "#1234"
        case (.title, _): return "#1234 Fix login"
        case (.titleAndLink, _): return "#1234 Fix login " + link
        case (.markdownLink, .terminal): return "#1234"
        case (.markdownLink, _): return "[Fix login](\(link))"
        }
    }

    @Test(arguments: choices, Place.allCases)
    func eachChoiceForAPluginsSource(_ choice: SuggestionsInsert?, _ place: Place) async throws {
        try await inEnglish {
            let world = try Self.githubWorld()
            world.switches.insert = choice
            let field = world.field(app: place.app, terminal: place == .terminal)
            field.type("#12")
            #expect(field.settle { field.issuesShown == ["#1234", "#1299"] }, "\(field.rows.map(\.text))")
            let before = field.host.outputs.count
            field.host.send(.pick(0))
            #expect(field.document == Self.github(choice, place), "\(choice?.rawValue ?? "none") in \(place)")
            let inserted = field.host.outputs.dropFirst(before).compactMap { output -> String? in
                if case let .commit(text) = output { return text } else { return nil }
            }
            let replaced = field.host.outputs.dropFirst(before).compactMap { output -> String? in
                if case let .replace(text, range) = output { return "\(range.map { "\($0)" } ?? "selection") \(text)" } else { return nil }
            }
            if choice == .markdownLink, place != .terminal {
                #expect(inserted.isEmpty && replaced == ["0..<3 " + Self.github(choice, place)], "\(inserted) \(replaced)")
            } else {
                #expect(inserted == [String(Self.github(choice, place).dropFirst(3))], "only what wasn't typed: \(inserted)")
                #expect(replaced.isEmpty)
            }
        }
    }

    final class Tickets: CommandCompletionRuntime, @unchecked Sendable {
        func list(_ command: CustomCommand) async throws -> Data {
            Data("JIRA-12\tFix login\thttps://jira.example.com/browse/JIRA-12\nJIRA-17\tDark mode\n".utf8)
        }

        func query(_ text: String, _ command: CustomCommand) async throws -> Data { Data() }
    }

    static let jira = CustomCommand(name: "jira", type: .suggestions, summary: "Jira issues", argv: ["/Users/me/bin/jira-list"],
                                    prefix: "JIRA-")

    static func jira(_ choice: SuggestionsInsert?, _ place: Place) -> String {
        switch choice ?? .source {
        case .source, .id: return "JIRA-12"
        case .title: return "JIRA-12 Fix login"
        case .titleAndLink: return "JIRA-12 Fix login https://jira.example.com/browse/JIRA-12"
        case .markdownLink: return place == .terminal ? "JIRA-12" : "[Fix login](https://jira.example.com/browse/JIRA-12)"
        }
    }

    @Test(arguments: choices, Place.allCases)
    func eachChoiceForACustomCommand(_ choice: SuggestionsInsert?, _ place: Place) async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.switches.commands = [Self.jira]
            world.switches.insert = choice
            let field = world.field(app: place.app, terminal: place == .terminal) { $0.suggestions.commandRuntime = Tickets() }
            field.type("JIRA-1")
            #expect(field.settle { field.rows.map(\.text) == ["JIRA-12", "JIRA-17"] }, "\(field.rows.map(\.text))")
            field.host.send(.pick(0))
            #expect(field.document == Self.jira(choice, place), "\(choice?.rawValue ?? "none") in \(place)")
        }
    }

    @Test func anAppsOwnChoiceWinsOverTheOneEverywhere() async throws {
        try await inEnglish {
            var config = Config.default
            config.suggestionsInsert = .titleAndLink
            config.appProfiles = ["com.apple.Mail": AppProfile(suggestionsInsert: .title),
                                  "com.apple.Terminal": AppProfile(suggestionsInsert: .source),
                                  SuggestionsApps.slack: AppProfile(suggestionsInsert: .id)]
            let settings = config.suggestionsSettings()
            #expect(settings.insert == .titleAndLink)
            #expect(settings.insert(for: "com.apple.mail") == .title && settings.insert(for: "COM.APPLE.TERMINAL") == .source)
            #expect(settings.insert(for: SuggestionsApps.editor) == .titleAndLink && settings.insert(for: nil) == .titleAndLink)
            #expect(SuggestionsSettings().insert(for: "com.apple.mail") == .source, "nothing chosen: the source's own")

            let world = try Self.githubWorld()
            (world.switches.insert, world.switches.appInserts) = (settings.insert, settings.appInserts)
            for (app, terminal, expected) in [("com.apple.mail", false, "#1234 Fix login"), ("com.apple.Terminal", true, "#1234"),
                                              (SuggestionsApps.slack, false, "#1234"), (SuggestionsApps.editor, false, "#1234 Fix login " + Self.link),
                                              (SuggestionsApps.chrome, false, "#1234 Fix login " + Self.link)] {
                let field = world.field(app: app, terminal: terminal)
                field.type("#1234")
                #expect(field.settle { field.issuesShown == ["#1234"] }, "\(app): \(field.rows.map(\.text))")
                field.host.send(.pick(0))
                #expect(field.document == expected, "\(app)")
            }
        }
    }

    @Test func anItemWithoutTitleOrLinkFallsBack() throws {
        let items = [CompletionItem(match: "#1201", arg: "#1201"),
                     CompletionItem(match: "#1202", title: "#1202 Only a title", variables: ["title": "Only a title"]),
                     CompletionItem(match: "#1203", variables: ["url": "https://example.com/1203"]),
                     Self.issue(1204, "Both")]
        let source = try #require(try Self.githubSource())
        func inserted(_ choice: SuggestionsInsert, _ appClass: SuggestionsAppClass = .ordinary, replacing: Bool = false) -> [String] {
            PluginRows.rows("#120", key: CompletionSourceKey(plugin: "github", source: "issues"), source: source,
                            lists: [CompletionItems(items)], madeAt: nil, appClass: appClass, insert: choice, replacing: replacing,
                            in: InterfaceWords(language: "en")).map(\.insertion)
        }
        let both = "#1204 Both https://github.com/octo-org/octo-repo/issues/1204"
        for appClass in [SuggestionsAppClass.ordinary, .chat, .codeEditor] {
            #expect(inserted(.titleAndLink, appClass) == ["#1201", "#1202 Only a title", "#1203", both], "\(appClass)")
            #expect(inserted(.title, appClass) == ["#1201", "#1202 Only a title", "#1203", "#1204 Both"], "\(appClass)")
            #expect(inserted(.id, appClass) == ["#1201", "#1202", "#1203", "#1204"], "\(appClass)")
            #expect(inserted(.markdownLink, appClass) == ["#1201", "#1202", "#1203", "#1204"], "\(appClass)")
            #expect(inserted(.markdownLink, appClass, replacing: true)
                        == ["#1201", "#1202", "#1203", "[Both](https://github.com/octo-org/octo-repo/issues/1204)"], "\(appClass)")
        }
    }

    static func githubSource() throws -> CompletionSource? {
        let folder = TestScratch.temporary("insert-choice-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try SuggestionsPlugins.install(SuggestionsPlugins.githubManifest(query: false, insert: githubInsert), in: folder)?
            .manifest.completions.first
    }

    @Test func theTemplatesAreTheSourcesOrTheChoicesButNeverRowsWhereTheSourceHasNone() throws {
        let source = try #require(try Self.githubSource())
        #expect(PluginRows.templates(source, .ordinary) == ["{arg} {title}", "{arg}"])
        #expect(PluginRows.templates(source, .chat, insert: .source) == ["{arg} {title} {url}", "{arg} {url}", "{arg}"])
        #expect(PluginRows.templates(source, .codeEditor, insert: .source) == ["{match}"])
        for appClass in [SuggestionsAppClass.ordinary, .chat, .codeEditor] {
            #expect(PluginRows.templates(source, appClass, insert: .id) == ["{arg}"])
            #expect(PluginRows.templates(source, appClass, insert: .title) == ["{arg} {title}", "{arg}"])
            #expect(PluginRows.templates(source, appClass, insert: .titleAndLink) == ["{arg} {title} {url}", "{arg} {title}", "{arg}"])
            #expect(PluginRows.templates(source, appClass, insert: .markdownLink) == ["[{title}]({url})", "{arg}"])
        }
        var quiet = source
        quiet.insert = CompletionInsert(default: .templates(["{arg}"]), chat: .off, terminal: .off)
        for choice in SuggestionsInsert.allCases {
            #expect(PluginRows.templates(quiet, .chat, insert: choice) == nil, "\(choice)")
            #expect(PluginRows.templates(quiet, .codeEditor, insert: choice) == nil, "\(choice)")
            #expect(PluginRows.templates(quiet, .ordinary, insert: choice) != nil, "\(choice)")
        }
    }

    @Test func codesRowsAreNeverAffected() async throws {
        try await inEnglish {
            let world = SuggestionsWorld()
            world.addCode("python", packs: [CodingLanguagePack(language: "python", title: "Python", version: "1.0.0",
                                                               keywords: ["define"], snippets: [])])
            world.switches.insert = .titleAndLink
            world.switches.appInserts = [SuggestionsApps.editor: .id]
            let code = world.codeField()
            code.type("def")
            #expect(code.settle { code.rows.map(\.text) == ["define"] }, "\(code.rows.map(\.text))")
            code.host.send(.pick(0))
            #expect(code.document == "define", "\(code.document)")
        }
    }

    @Test func theConfigRoundTrips() throws {
        for choice in SuggestionsInsert.allCases {
            var config = Config.default
            config.suggestionsInsert = choice
            config.appProfiles = ["com.apple.Terminal": AppProfile(suggestionsInsert: choice)]
            let decoded = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
            #expect(decoded.suggestionsInsert == choice && decoded.profile(for: "com.apple.terminal")?.suggestionsInsert == choice)
            #expect(decoded.suggestionsSettings().insert == choice && decoded.suggestionsSettings().appInserts == ["com.apple.Terminal": choice])
        }
        let none = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.default)) as? [String: Any])
        #expect(none["suggestionsInsert"] == nil, "a file from before doesn't gain the key")
        #expect(Config.allKeys.contains("suggestionsInsert"))

        let folder = TestScratch.temporary("insert-config-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data((#"{"suggestionsInsert": "titleAndLink", "appProfiles": {"com.apple.Terminal": {"suggestionsInsert": "id"}, "#
            + #""com.apple.mail": {"suggestionsInsert": "source", "noAI": true}}}"#).utf8).write(to: url)
        let read = try Config.load(from: url)
        #expect(read.suggestionsInsert == .titleAndLink)
        #expect(read.profile(for: "com.apple.Terminal") == AppProfile(suggestionsInsert: .id))
        #expect(read.profile(for: "com.apple.mail") == AppProfile(noAI: true, suggestionsInsert: .source))
        #expect(AppProfile(suggestionsInsert: .source).isEmpty == false, "its own choice: kept")
        try read.write(to: url)
        let again = try Config.load(from: url)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(again.suggestionsInsert == .titleAndLink && again.appProfiles == read.appProfiles, "\(text)")

        try Data(#"{"suggestionsInsert": "everything", "typeOut": true, "appProfiles": {"com.apple.Terminal": {"suggestionsInsert": 3, "noAI": true}}}"#
            .utf8).write(to: url)
        let lenient = try Config.load(from: url)
        #expect(lenient.suggestionsInsert == nil && lenient.typeOut == true)
        #expect(lenient.profile(for: "com.apple.Terminal") == AppProfile(noAI: true))
    }

    let t0 = SyncRig.t0
    func t(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    @Test func theChoiceEverywhereSyncs() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        try a.edit(at: t(2)) { $0.suggestionsInsert = .title }
        #expect(a.sync(at: t(3)).uploaded == ["suggestionsInsert"])
        let entry = try #require(try rig.settingsJSON()["suggestionsInsert"] as? [String: Any])
        #expect(entry["value"] as? String == "title", "\(entry)")
        #expect(b.sync(at: t(4)).applied == ["suggestionsInsert"])
        #expect(try b.config().suggestionsInsert == .title)
        try b.edit(at: t(5)) { $0.suggestionsInsert = nil }
        #expect(b.sync(at: t(6)).uploaded == ["suggestionsInsert"])
        #expect(a.sync(at: t(7)).applied == ["suggestionsInsert"])
        #expect(try a.config().suggestionsInsert == nil)
        #expect(a.sync(at: t(8)).applied.isEmpty && b.sync(at: t(9)).uploaded.isEmpty)
    }

    @Test func anAppsChoiceSyncsAsItsOtherFieldsDo() throws {
        let terminal = "com.apple.Terminal"
        #expect(ICloudSync.knownFields(of: ICloudSync.appPrefix + terminal)?.contains("suggestionsInsert") == true)
        #expect(!ICloudSync.thisMacsOwnAppFields.contains("suggestionsInsert"))
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: t(0))
        b.sync(at: t(1))
        try b.edit(at: t(2)) { $0.changeProfile(for: terminal) { $0.suggestions = false } }
        try a.edit(at: t(3)) { $0.changeProfile(for: terminal) { $0.suggestionsInsert = .id } }
        #expect(a.sync(at: t(4)).uploaded == ["appProfiles.\(terminal)"])
        let entry = try #require(try rig.settingsJSON()["appProfiles.\(terminal)"] as? [String: Any])
        #expect(entry["value"] as? [String: String] == ["suggestionsInsert": "id"], "\(entry)")
        #expect(b.sync(at: t(5)).applied == ["appProfiles.\(terminal)"])
        #expect(try b.config().profile(for: terminal) == AppProfile(suggestions: false, suggestionsInsert: .id))
        try b.edit(at: t(6)) { $0.changeProfile(for: terminal) { $0.suggestionsInsert = .titleAndLink } }
        #expect(b.sync(at: t(7)).uploaded == ["appProfiles.\(terminal)"])
        #expect(a.sync(at: t(8)).applied == ["appProfiles.\(terminal)"])
        #expect(try a.config().profile(for: terminal) == AppProfile(suggestionsInsert: .titleAndLink))
        #expect(a.sync(at: t(9)).applied.isEmpty && b.sync(at: t(10)).uploaded.isEmpty)
    }

    @Test func iCloudKnowsBothKeysAndRefusesWhatItCantRead() throws {
        let every = AppProfile(inputLanguage: .english, rewriteStyles: [], typeOut: true, noAI: true, translateAlways: true,
                               autocomplete: true, suggestions: false, suggestionsInsert: .title)
        let fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(every)) as? [String: Any])
        #expect(Set(fields.keys) == ICloudSync.knownFields(of: ICloudSync.appPrefix + "com.apple.mail"))
        #expect(ICloudSync.category(of: "suggestionsInsert") == .settings && !ICloudSync.neverSynced.contains("suggestionsInsert"))

        let env = ICloudSync.Environment()
        for choice in SuggestionsInsert.allCases {
            #expect(ICloudSync.problem("suggestionsInsert", .string(choice.rawValue), environment: env) == nil, "\(choice)")
            #expect(ICloudSync.problem("appProfiles.com.apple.mail", .object(["suggestionsInsert": .string(choice.rawValue)]),
                                       environment: env) == nil, "\(choice)")
        }
        #expect(ICloudSync.problem("suggestionsInsert", nil, environment: env) == nil)
        #expect(ICloudSync.problem("suggestionsInsert", .string("everything"), environment: env) == .unknownValue)
        #expect(ICloudSync.problem("suggestionsInsert", .bool(true), environment: env) == .wrongType)
        #expect(ICloudSync.problem("appProfiles.com.apple.mail", .object(["suggestionsInsert": .string("everything")]),
                                   environment: env) == .unknownValue)
        #expect(ICloudSync.problem("appProfiles.com.apple.mail", .object(["suggestionsInsert": .number(1)]), environment: env) == .wrongType)

        var config = Config.default
        config.suggestionsInsert = .id
        let refused = ICloudSync.applying(["suggestionsInsert": .string("everything")], to: config, environment: env)
        #expect(refused.config.suggestionsInsert == .id && refused.applied.isEmpty)
        let none: [String: AIConfig.JSONValue?] = ["suggestionsInsert": nil]
        let taken = ICloudSync.applying(none, to: config, environment: env)
        #expect(taken.config.suggestionsInsert == nil && taken.applied == ["suggestionsInsert"])
    }

    @Test(arguments: [SettingsPlatform.windows, .mac])
    func theSettingsDocumentHasBothFields(_ platform: SettingsPlatform) async throws {
        let folder = TestScratch.temporary("insert-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data(#"{"appProfiles": {"com.apple.Terminal": {"noAI": true}, "com.apple.mail": {"suggestionsInsert": "id"}}}"#.utf8).write(to: url)
        let service = SettingsService(store: SettingsStore(configURL: url), platform: platform,
                                      library: PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true)),
                                      secrets: .inMemory())
        try await withInterfaceLanguage("en") {
            func section(_ id: String) -> [String] { service.document().sections.first { $0.id == id }?.fields.map(\.id) ?? [] }
            let general = section("general")
            #expect(general.firstIndex(of: "suggestions").flatMap { general.dropFirst($0 + 1).first } == "suggestionsInsert",
                    "\(general)")
            #expect(!section("plugins").contains("suggestionsInsert"), "\(section("plugins"))")
            let everywhere = try #require(service.document().field("suggestionsInsert"))
            #expect(everywhere.kind == .choice && everywhere.label == "Insert" && everywhere.value == nil, "\(everywhere)")
            #expect(everywhere.choices?.map(\.value) == [.null, .string("title"), .string("titleAndLink"), .string("markdownLink")])
            #expect(everywhere.choices?.map(\.label) == ["Default (each source's own)", "With title", "With title and link", "Markdown link"])
            let help = try #require(everywhere.help)
            #expect(help.contains("#1234 Fix login") && help.contains("link") && !help.contains("Settings →"), "\(help)")

            #expect((try? service.set("suggestionsInsert", to: .string("title")).get()) != nil)
            #expect(try Config.load(from: url).suggestionsInsert == .title)
            #expect(service.document().field("suggestionsInsert")?.value == .string("title"))

            let own = try #require(service.document().field("apps.com.apple.Terminal.suggestionsInsert"))
            #expect(own.kind == .choice && own.label == "Insert" && own.value == nil, "\(own)")
            #expect(own.choices?.map(\.value) == [.null, .string("title"), .string("titleAndLink"), .string("markdownLink"), .string("off")])
            #expect(own.choices?.map(\.label) == ["Same as everywhere (With title)", "With title", "With title and link", "Markdown link", "Off"])
            #expect((try? service.set("apps.com.apple.Terminal.suggestionsInsert", to: .string("titleAndLink")).get()) != nil)
            #expect(try Config.load(from: url).profile(for: "com.apple.Terminal") == AppProfile(noAI: true, suggestionsInsert: .titleAndLink))
            let item = service.document().field("apps.profiles")?.items?.first { $0.id == "com.apple.Terminal" }
            #expect(item?.detail?.contains("Insert: With title and link") == true, "\(item?.detail ?? "-")")
            #expect((try? service.set("apps.com.apple.Terminal.suggestionsInsert", to: .string("id")).get()) == nil, "ID only isn't offered")
            #expect((try? service.set("apps.com.apple.Terminal.suggestionsInsert", to: .null).get()) != nil)
            #expect(try Config.load(from: url).profile(for: "com.apple.Terminal") == AppProfile(noAI: true))

            let old = try #require(service.document().field("apps.com.apple.mail.suggestionsInsert"))
            #expect(old.value == .string("id") && old.choices?.last == SettingsDocument.Choice(value: .string("id"), label: "ID only", disabled: true),
                    "\(old.choices ?? [])")
            let mail = service.document().field("apps.profiles")?.items?.first { $0.id == "com.apple.mail" }
            #expect(mail?.detail?.contains("Insert: ID only") == true, "\(mail?.detail ?? "-")")
            #expect(try Config.load(from: url).profile(for: "com.apple.mail")?.suggestionsInsert == .id)

            #expect((try? service.set("suggestionsInsert", to: .null).get()) != nil)
            #expect(try Config.load(from: url).suggestionsInsert == nil)
        }
    }

    @Test(arguments: [SettingsPlatform.windows, .mac])
    func theSettingsDocumentHasAnAppsOff(_ platform: SettingsPlatform) async throws {
        let folder = TestScratch.temporary("insert-off-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try Data((#"{"appProfiles": {"com.apple.Terminal": {"noAI": true, "suggestionsInsert": "titleAndLink"}, "#
            + #""com.apple.mail": {"suggestions": false, "suggestionsInsert": "id"}}}"#).utf8).write(to: url)
        let service = SettingsService(store: SettingsStore(configURL: url), platform: platform,
                                      library: PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true)),
                                      secrets: .inMemory())
        let terminal = "apps.com.apple.Terminal."
        try await withInterfaceLanguage("en") {
            #expect(service.document().field("suggestionsInsert")?.choices?.contains { $0.value == .string("off") } == false)
            let mail = try #require(service.document().field("apps.com.apple.mail.suggestionsInsert"))
            #expect(mail.value == .string("off") && mail.choices?.contains { $0.value == .string("id") } == false, "\(mail.choices ?? [])")

            #expect((try? service.set(terminal + "suggestionsInsert", to: .string("off")).get()) != nil)
            #expect(try Config.load(from: url).profile(for: "com.apple.Terminal")
                    == AppProfile(noAI: true, suggestions: false, suggestionsInsert: .titleAndLink))
            #expect(service.document().field(terminal + "suggestionsInsert")?.value == .string("off"))
            #expect(service.document().field(terminal + "suggestions")?.value == .bool(false))
            let item = service.document().field("apps.profiles")?.items?.first { $0.id == "com.apple.Terminal" }
            #expect(item?.detail == "No AI · No suggestions", "\(item?.detail ?? "-")")

            #expect((try? service.set(terminal + "suggestionsInsert", to: .string("title")).get()) != nil)
            #expect(try Config.load(from: url).profile(for: "com.apple.Terminal") == AppProfile(noAI: true, suggestionsInsert: .title))
            #expect(service.document().field(terminal + "suggestions")?.value == nil)
            #expect((try? service.set(terminal + "suggestionsInsert", to: .string("off")).get()) != nil)
            #expect((try? service.set(terminal + "suggestionsInsert", to: .null).get()) != nil)
            #expect(try Config.load(from: url).profile(for: "com.apple.Terminal") == AppProfile(noAI: true))
        }
    }
}
