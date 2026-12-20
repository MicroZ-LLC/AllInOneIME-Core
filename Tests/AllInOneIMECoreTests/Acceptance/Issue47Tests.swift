import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, MemorySecrets(), SuggestionsOneAtATime())
struct Issue47Tests {
    typealias Apps = SettingsV2Apps

    static func traditional(_ language: String) -> String { language == "zh" ? "繁體" : "Traditional" }

    func learnChinese(_ world: SettingsV2World) -> [String] {
        world.corrected(Apps.slack)
        world.corrected(Apps.slack)
        world.field(Apps.slack)
        return world.said.filter { $0.contains("Slack") }
    }

    @Test(arguments: ["en", "zh"])
    func theNoticeOfALearnedChineseSaysTraditional(_ language: String) async throws {
        await withInterfaceLanguage(language) {
            let world = SettingsV2World([.english, .chinese])
            world.config.uiLanguage = language
            world.config.chineseCharacters = .taiwan
            let said = learnChinese(world)
            #expect(world.learnedInput(Apps.slack) == .language(.chinese), "\(world.items())")
            #expect(said.count == 1, "\(world.said)")
            #expect(said.first?.contains(Self.traditional(language)) == true, "\(said)")
            if language == "en" {
                #expect(said.first == "Slack starts in Chinese (Traditional) from now on", "\(said)")
            } else {
                #expect(said.first?.contains("中文（繁體）") == true, "\(said)")
            }
        }
    }

    @Test func hongKongsNoticeSaysTraditional() async throws {
        await withInterfaceLanguage("en") {
            let world = SettingsV2World([.english, .chinese])
            world.config.chineseCharacters = .hongkong
            let said = learnChinese(world)
            #expect(said.count == 1 && said.first?.contains("Traditional") == true, "\(world.said)")
        }
    }

    @Test func unsetOnATraditionalChineseMacTheNoticeSaysTraditional() async throws {
        await withInterfaceLanguage("en") {
            TCA.onMac(preferring: ["zh-Hant-TW", "en-US"]) {
                let world = SettingsV2World([.english, .chinese])
                world.config.chineseCharacters = nil
                #expect(world.config.typedChinese.isTraditional)
                let said = learnChinese(world)
                #expect(said.count == 1 && said.first?.contains("Traditional") == true, "\(world.said)")
            }
        }
    }

    @Test func simplifiedsNoticeIsAsBefore() async throws {
        await withInterfaceLanguage("en") {
            let world = SettingsV2World([.english, .chinese])
            world.config.chineseCharacters = .simplified
            let said = learnChinese(world)
            #expect(said == ["Slack starts in Chinese from now on"], "\(world.said)")
        }
    }

    func service(_ text: String) throws -> (service: SettingsService, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("issue47-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: library), folder)
    }

    @Test(arguments: ["en", "zh"])
    func theAppsSettingsNameChineseTraditional(_ language: String) throws {
        let (service, folder) = try service("""
            {"provider": "anthropic", "uiLanguage": "\(language)", "inputLanguages": ["en", "zh"], "chineseCharacters": "taiwan",
             "appProfiles": {"\(Apps.slack)": {"inputLanguage": "zh"}}}
            """)
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = service.document()
        let slack = try #require(document.field("apps.profiles")?.items?.first { $0.id == Apps.slack })
        let detail = slack.detail ?? ""
        #expect(detail.contains(Self.traditional(language)), "the summary: \(detail)")
        if language == "en" { #expect(detail.contains("Starts in Chinese (Traditional)"), "\(detail)") }
        let starts = try #require(document.field("apps.\(Apps.slack).inputLanguage"))
        let zh = starts.choices?.first { $0.value == .string("zh") }
        #expect(zh?.label.contains(Self.traditional(language)) == true, "Starts in: \(starts.choices ?? [])")
    }

    @Test func sameAsEverywhereNamesChineseTraditional() throws {
        let (service, folder) = try service("""
            {"provider": "anthropic", "uiLanguage": "en", "inputLanguages": ["zh", "en"], "chineseCharacters": "taiwan",
             "appProfiles": {"\(Apps.slack)": {"noAI": true}}}
            """)
        defer { try? FileManager.default.removeItem(at: folder) }
        let starts = try #require(service.document().field("apps.\(Apps.slack).inputLanguage"))
        let same = starts.choices?.first { $0.value == .null }
        #expect(same?.label == "Same as everywhere (Chinese (Traditional))", "\(starts.choices ?? [])")
    }

    @Test func simplifiedsAppsSettingsAreAsBefore() throws {
        let (service, folder) = try service("""
            {"provider": "anthropic", "uiLanguage": "en", "inputLanguages": ["en", "zh"], "chineseCharacters": "simplified",
             "appProfiles": {"\(Apps.slack)": {"inputLanguage": "zh"}}}
            """)
        defer { try? FileManager.default.removeItem(at: folder) }
        let slack = service.document().field("apps.profiles")?.items?.first { $0.id == Apps.slack }
        #expect(slack?.detail?.contains("Starts in Chinese") == true, "\(slack?.detail ?? "-")")
        #expect(slack?.detail?.contains("Traditional") == false, "\(slack?.detail ?? "-")")
    }

    @Test func previousPerAppSettingsNameChineseTraditional() async throws {
        await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            config.chineseCharacters = .taiwan
            config.changeProfile(for: Apps.slack) { $0.inputLanguage = .chinese }
            let rows = config.previousAppSettings(appName: Apps.name)
            let slack = rows.first { $0.app == Apps.slack }
            #expect(slack?.text == "Slack: starts in Chinese (Traditional)", "\(rows)")
        }
    }
}
