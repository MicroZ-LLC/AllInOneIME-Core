import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct SuggestionsManifestAcceptanceTests {
    static func manifest(completions: String, preferences: String? = nil, type: String = "script", extra: String = "") -> String {
        """
        { "name": "example", "version": "1.0.0", "type": "\(type)", "script": "main.js", "prompt": "Rewrite it",
          "url": "https://www.example.com/search?q={input}", "hosts": ["api.github.com"]\(extra)\(preferences.map { ", \"preferences\": " + $0 } ?? ""),
          "completions": \(completions) }
        """
    }

    static func refusal(_ json: String) -> String? {
        do {
            let manifest = try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
            return manifest.problem(appVersion: AppVersion.string)
        } catch {
            return "unreadable: \(error)"
        }
    }

    static func read(_ json: String) throws -> PluginManifest {
        try JSONDecoder().decode(PluginManifest.self, from: Data(json.utf8))
    }

    static let issues = ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true }"##
    static let pulls = ##"{ "name": "pulls", "title": "Pull requests", "prefix": "PR-", "list": true }"##

    @Test func theSpecsExampleIsRead() throws {
        let data = try SuggestionsFixtures.data("plugin", in: "plugins/github")
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.api == 1)
        #expect(manifest.completions == [
            CompletionSource(name: "issues", title: LocalizedText(en: "GitHub issues", zh: "GitHub issue"), prefix: "#",
                             minChars: 1, compare: .prefix, list: true, refresh: 15 * 60, query: true, queryMinChars: 2,
                             insert: CompletionInsert(default: .templates(["{arg}"]), chat: .templates(["{arg} {url}"]),
                                                      terminal: .templates(["{match}"]))),
        ], "\(manifest.completions)")
        #expect(manifest.preferences == [
            PluginPreference(name: "repos", kind: .text, title: LocalizedText(en: "Repositories", zh: "仓库"),
                             placeholder: "owner/repo, owner/other", defaultValue: "octo-org/octo-repo"),
            PluginPreference(name: "token", kind: .password,
                             title: LocalizedText(en: "Token (optional, for private repos)", zh: "Token（可选，私有仓库用）")),
        ], "\(manifest.preferences)")
    }

    @Test func theDefaults() throws {
        let withPrefix = try Self.read(Self.manifest(completions: ##"[{ "name": "issues", "title": "Issues", "prefix": "#" }]"##))
        #expect(withPrefix.completions == [CompletionSource(name: "issues", title: LocalizedText(en: "Issues"), prefix: "#")])
        let source = try #require(withPrefix.completions.first)
        #expect(source.minChars == 1 && source.compare == .prefix && !source.list && !source.query)
        #expect(source.refresh == 3600 && source.queryMinChars == 3 && source.insert == CompletionInsert(default: .templates(["{arg}"])))

        let exact = try Self.read(Self.manifest(completions: ##"[{ "name": "accounts", "title": "Accounts", "compare": "exact", "list": true }]"##))
        #expect(exact.completions.first?.minChars == 3 && exact.completions.first?.prefix == nil, "\(exact.completions)")
        #expect(exact.problem(appVersion: AppVersion.string) == nil)
    }

    @Test func withoutAPrefixCompareIsExact() throws {
        let manifest = try Self.read(Self.manifest(completions: ##"[{ "name": "accounts", "title": "Accounts", "list": true }]"##))
        #expect(manifest.completions == [CompletionSource(name: "accounts", title: LocalizedText(en: "Accounts"), compare: .exact, list: true)],
                "\(manifest.completions)")
        #expect(manifest.completions.first?.compare == .exact)
        #expect(manifest.refusedCompletions.isEmpty, "\(manifest.refusedCompletions)")
        #expect(CompletionSource(name: "accounts", title: LocalizedText(en: "Accounts")).compare == .exact, "the declaration's default too")
    }

    @Test(arguments: [("5m", 300.0), ("15m", 900), ("90m", 5400), ("1h", 3600), ("12h", 43200), ("1d", 86400), ("7d", 604_800)])
    func refreshIsReadInMinutesHoursAndDays(_ value: String, _ seconds: TimeInterval) throws {
        let manifest = try Self.read(Self.manifest(completions: ##"[{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "refresh": "\##(value)" }]"##))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil, "\(value)")
        #expect(manifest.completions.first?.refresh == seconds, "\(value): \(manifest.completions)")
    }

    @Test func insertTakesATemplateAListOrNull() throws {
        let manifest = try Self.read(Self.manifest(completions: """
            [{ "name": "accounts", "title": "AWS accounts", "compare": "exact", "list": true,
               "insert": { "default": ["{match} ({alias})", "{match}"], "terminal": null } }]
            """))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.completions.first?.insert == CompletionInsert(default: .templates(["{match} ({alias})", "{match}"]),
                                                                        chat: nil, terminal: .off), "\(manifest.completions)")
    }

    @Test func severalSourcesInOnePlugin() throws {
        let manifest = try Self.read(Self.manifest(completions: """
            [{ "name": "issues", "title": "Issues", "prefix": "#", "list": true },
             { "name": "pr2", "title": "Pull requests", "prefix": "PR-", "query": true, "queryMinChars": 1 }]
            """))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.completions.map(\.name) == ["issues", "pr2"])
        #expect(manifest.completions.last?.queryMinChars == 1 && manifest.completions.last?.prefix == "PR-")
    }

    @Test func aPluginWithoutCompletionsIsAsBefore() throws {
        let url = try #require(Bundle.module.url(forResource: "plugin", withExtension: "json", subdirectory: "Fixtures/plugins/stock"))
        let data = try Data(contentsOf: url)
        let manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.completions.isEmpty && manifest.preferences.isEmpty)
    }

    @Test func thePluginsLoadFromTheirFolders() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("suggestions-manifest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["github", "aws"] {
            let source = try SuggestionsFixtures.url("plugin", in: "plugins/\(name)").deletingLastPathComponent()
            try FileManager.default.copyItem(at: source, to: folder.appendingPathComponent(name))
        }
        let (plugins, skipped) = PluginStore.load(from: folder)
        #expect(skipped.isEmpty, "\(skipped)")
        #expect(plugins.map(\.name) == ["aws", "github"])
        let aws = try #require(plugins.first { $0.name == "aws" })
        #expect(aws.manifest.completions.first?.compare == .exact && aws.manifest.completions.first?.refresh == 86400,
                "\(aws.manifest.completions)")
        #expect(aws.manifest.completions.first?.insert.terminal == .off)
        #expect(plugins.first { $0.name == "github" }?.manifest.completions.first?.query == true)
    }

    static func expectRefused(_ json: String, _ what: String, refused: String?, kept: [String] = ["pulls"]) throws {
        let manifest = try read(json)
        #expect(manifest.problem(appVersion: AppVersion.string) == nil, "\(what): the plugin still loads")
        #expect(manifest.completions.map(\.name) == kept, "\(what): \(manifest.completions.map(\.name))")
        #expect(manifest.refusedCompletions.count == 1, "\(what): \(manifest.refusedCompletions)")
        let refusal = try #require(manifest.refusedCompletions.first, "\(what)")
        #expect(refusal.name == refused, "\(what): \(refusal)")
        #expect(!refusal.reason.trimmingCharacters(in: .whitespaces).isEmpty, "\(what): Settings says why")
    }

    @Test(arguments: [
        ("a name with a capital", ##"{ "name": "Issues", "title": "Issues", "prefix": "#", "list": true }"##, "Issues"),
        ("a name with a dash", ##"{ "name": "my-issues", "title": "Issues", "prefix": "#", "list": true }"##, "my-issues"),
        ("a name of 25 characters", ##"{ "name": "abcdefghijklmnopqrstuvwxy", "title": "Issues", "prefix": "#", "list": true }"##,
         "abcdefghijklmnopqrstuvwxy"),
        ("an empty name", ##"{ "name": "", "title": "Issues", "prefix": "#", "list": true }"##, ""),
        ("no title", ##"{ "name": "issues", "prefix": "#", "list": true }"##, "issues"),
        ("another compare", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "compare": "fuzzy", "list": true }"##, "issues"),
        ("prefix compare without a prefix", ##"{ "name": "accounts", "title": "Accounts", "compare": "prefix", "list": true }"##, "accounts"),
        ("queryMinChars 0", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "query": true, "queryMinChars": 0 }"##, "issues"),
        ("a refresh under 5 minutes", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "refresh": "1m" }"##, "issues"),
        ("a refresh over 7 days", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "refresh": "8d" }"##, "issues"),
        ("a refresh that isn't a duration", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "refresh": "soon" }"##, "issues"),
        ("a template that isn't text", ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "insert": { "default": 42 } }"##, "issues"),
        ("a template list with one that isn't text",
         ##"{ "name": "issues", "title": "Issues", "prefix": "#", "list": true, "insert": { "default": ["{arg}", 7] } }"##, "issues"),
    ])
    func anEntryThatBreaksTheRulesIsRefusedOnItsOwn(_ what: String, _ entry: String, _ name: String) throws {
        try Self.expectRefused(Self.manifest(completions: "[\(entry), \(Self.pulls)]"), what, refused: name)
    }

    @Test func anEntryWithoutANameIsRefusedOnItsOwn() throws {
        try Self.expectRefused(Self.manifest(completions: ##"[{ "title": "Issues", "prefix": "#", "list": true }, \##(Self.pulls)]"##),
                               "no name", refused: nil)
    }

    @Test func aNameTwiceRefusesTheSecond() throws {
        try Self.expectRefused(Self.manifest(completions: "[\(Self.issues), \(Self.issues), \(Self.pulls)]"), "a name twice",
                               refused: "issues", kept: ["issues", "pulls"])
    }

    @Test func completionsThatArentAListAreRefused() throws {
        let manifest = try Self.read(Self.manifest(completions: Self.issues))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.completions.isEmpty)
        #expect(!manifest.refusedCompletions.isEmpty && manifest.refusedCompletions.allSatisfy { !$0.reason.isEmpty },
                "\(manifest.refusedCompletions)")
    }

    @Test func aTimeoutOverTwentySecondsRefusesTheEntries() throws {
        let manifest = try Self.read(Self.manifest(completions: "[\(Self.issues)]", extra: #", "timeoutSeconds": 30"#))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil)
        #expect(manifest.completions.isEmpty, "\(manifest.completions)")
        #expect(manifest.refusedCompletions.map(\.name) == ["issues"], "\(manifest.refusedCompletions)")
        #expect(manifest.timeout == 20)
        let within = try Self.read(Self.manifest(completions: "[\(Self.issues)]", extra: #", "timeoutSeconds": 20"#))
        #expect(within.completions.map(\.name) == ["issues"] && within.refusedCompletions.isEmpty, "20 s: \(within.refusedCompletions)")
    }

    @Test(arguments: [
        ("another type", ##"[{ "name": "repos", "type": "checkbox", "title": "Repositories" }]"##),
        ("no name", ##"[{ "type": "text", "title": "Repositories" }]"##),
    ])
    func aPreferenceThatBreaksTheRulesIsRefused(_ what: String, _ preferences: String) {
        #expect(Self.refusal(Self.manifest(completions: "[\(Self.issues)]", preferences: preferences)) != nil, "\(what)")
    }

    @Test(arguments: ["prompt", "link"])
    func completionsOnAPromptOrLinkPluginAreRefused(_ type: String) throws {
        let manifest = try Self.read(Self.manifest(completions: "[\(Self.issues), \(Self.pulls)]", type: type))
        #expect(manifest.problem(appVersion: AppVersion.string) == nil, "\(type): it loads")
        #expect(manifest.completions.isEmpty, "\(type): \(manifest.completions)")
        #expect(manifest.refusedCompletions.map(\.name) == ["issues", "pulls"], "\(type): \(manifest.refusedCompletions)")
        let empty = try Self.read(Self.manifest(completions: "[]", type: type))
        #expect(empty.problem(appVersion: AppVersion.string) == nil && empty.refusedCompletions.isEmpty, "\(type): an empty list is no declaration")
    }

    @Test func aPluginWithARefusedEntryStillLoads() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("suggestions-refused-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let directory = folder.appendingPathComponent("example")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(Self.manifest(completions: ##"[{ "name": "Issues!", "title": "Issues", "prefix": "#", "list": true }, \##(Self.pulls)]"##).utf8)
            .write(to: directory.appendingPathComponent("plugin.json"))
        try Data(SuggestionsPlugins.script.utf8).write(to: directory.appendingPathComponent("main.js"))
        let (plugins, skipped) = PluginStore.load(from: folder)
        #expect(skipped.isEmpty && plugins.map(\.name) == ["example"], "\(plugins.map(\.name)) \(skipped)")
        let plugin = try #require(plugins.first)
        #expect(plugin.manifest.completions.map(\.name) == ["pulls"], "\(plugin.manifest.completions)")
        #expect(plugin.manifest.refusedCompletions.map(\.name) == ["Issues!"], "\(plugin.manifest.refusedCompletions)")
        #expect(plugin.manifest.refusedCompletions.first?.reason.isEmpty == false)
    }

    @Test func theSpecsPackFormatIsRead() throws {
        let json = #"""
            { "language": "python", "title": "Python", "version": "1.0.0",
              "keywords": ["def", "class", "return"],
              "snippets": [ { "trigger": "def", "body": "def ${1:name}(${2}):\n    $0", "title": "function" } ] }
            """#
        let pack = try JSONDecoder().decode(CodingLanguagePack.self, from: Data(json.utf8))
        #expect(pack == CodingLanguagePack(language: "python", title: "Python", version: "1.0.0", keywords: ["def", "class", "return"],
                                           snippets: [.init(trigger: "def", body: "def ${1:name}(${2}):\n    $0", title: "function")]))
        let again = try JSONDecoder().decode(CodingLanguagePack.self, from: JSONEncoder().encode(pack))
        #expect(again == pack)
    }

    @Test func theFixturePacksAreRead() throws {
        let python = try JSONDecoder().decode(CodingLanguagePack.self, from: SuggestionsFixtures.data("python", in: "packs"))
        #expect(python.language == "python" && python.keywords.contains("lambda") && python.snippets.count == 4)
        let java = try JSONDecoder().decode(CodingLanguagePack.self, from: SuggestionsFixtures.data("java", in: "packs"))
        #expect(java.language == "java" && java.snippets.first?.trigger == "if")
        let javascript = try JSONDecoder().decode(CodingLanguagePack.self, from: SuggestionsFixtures.data("javascript", in: "packs"))
        #expect(javascript.snippets.last == .init(trigger: "console", body: "console.log($0);", title: nil))
    }

    @Test func aPackWithoutItsLanguageIsRefused() {
        let json = ##"{ "title": "Python", "version": "1.0.0", "keywords": [], "snippets": [] }"##
        #expect(throws: (any Error).self) { try JSONDecoder().decode(CodingLanguagePack.self, from: Data(json.utf8)) }
    }
}
