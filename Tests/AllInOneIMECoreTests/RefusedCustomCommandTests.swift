import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets())
struct RefusedCustomCommandTests {
    typealias Reason = CustomCommand.Refused.Reason

    static func file(_ commands: [String]) throws -> URL {
        let folder = TestScratch.temporary("refused-commands-\(UUID().uuidString)",
                                                                                 isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        let text = #"{ "uiLanguage": "en", "maxTokens": 1234, "customCommands": [ "# + commands.joined(separator: ", ") + " ] }"
        try Data(text.utf8).write(to: url)
        return url
    }

    static func json(_ text: String) throws -> AIConfig.JSONValue {
        try JSONDecoder().decode(AIConfig.JSONValue.self, from: Data(text.utf8))
    }

    static func entries(_ url: URL) throws -> [AIConfig.JSONValue] {
        guard case let .object(file) = try JSONDecoder().decode(AIConfig.JSONValue.self, from: Data(contentsOf: url)),
              case let .array(commands)? = file["customCommands"] else { return [] }
        return commands
    }

    static let good = [
        #"{"name": "polite", "type": "prompt", "prompt": "Make it polite"}"#,
        #"{"name": "py", "type": "run", "argv": ["python3", "-c", "{input}"], "timeoutSeconds": 5}"#,
        #"{"name": "top", "type": "terminal", "argv": ["top"]}"#,
        #"{"name": "google", "type": "link", "url": "https://www.google.com/search?q={input}"}"#,
        #"{"name": "sig", "type": "snippet", "text": "Best,\nWei"}"#,
        #"{"name": "jira", "type": "suggestions", "prefix": "JIRA-", "argv": ["/bin/echo"], "minChars": 1}"#,
    ]
    static let goodNames = ["polite", "py", "top", "google", "sig", "jira"]

    @Test(arguments: [
        (#"{"name": "bad", "type": "prompt", "prompt": 5}"#, Reason.wrongKind(field: "prompt", .text)),
        (#"{"name": "bad", "type": "prompt", "prompt": "x", "ascii": "yes"}"#, .wrongKind(field: "ascii", .trueOrFalse)),
        (#"{"name": "bad", "type": "run", "argv": "ls"}"#, .wrongKind(field: "argv", .list)),
        (#"{"name": "bad", "type": "run", "argv": ["ls", 5]}"#, .wrongKind(field: "argv[1]", .text)),
        (#"{"name": "bad", "type": "run", "argv": ["cat"], "stdin": ["x"]}"#, .wrongKind(field: "stdin", .text)),
        (#"{"name": "bad", "type": "run", "argv": ["ls"], "timeoutSeconds": "10"}"#, .wrongKind(field: "timeoutSeconds", .number)),
        (#"{"name": "bad", "type": "terminal", "argv": [1]}"#, .wrongKind(field: "argv[0]", .text)),
        (#"{"name": "bad", "type": "terminal", "argv": ["top"], "icon": 3, "color": "blue"}"#, .wrongKind(field: "icon", .text)),
        (#"{"name": "bad", "type": "link", "url": {"href": "https://example.com"}}"#, .wrongKind(field: "url", .text)),
        (#"{"name": "bad", "type": "link", "url": "https://example.com/?q={input}", "color": false}"#, .wrongKind(field: "color", .text)),
        (#"{"name": "bad", "type": "snippet", "text": true}"#, .wrongKind(field: "text", .text)),
        (#"{"name": "bad", "type": "snippet", "text": "x", "summary": ["a"]}"#, .wrongKind(field: "summary", .text)),
        (#"{"name": "bad", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two"}"#,
         .wrongKind(field: "minChars", .wholeNumber)),
        (#"{"name": "bad", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "queryMinChars": 2.5}"#,
         .wrongKind(field: "queryMinChars", .wholeNumber)),
        (#"{"name": "bad", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "query": "yes"}"#,
         .wrongKind(field: "query", .trueOrFalse)),
        (#"{"name": "bad", "type": "suggestions", "prefix": 5, "argv": ["/bin/echo"]}"#, .wrongKind(field: "prefix", .text)),
        (#"{"name": "bad", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "compare": "prefix", "refresh": 60}"#,
         .wrongKind(field: "refresh", .text)),
    ])
    func aValueOfTheWrongKindIsRefusedAlone(entry: String, reason: Reason) throws {
        let config = try Config.load(from: Self.file(Self.good + [entry]))
        #expect(config.uiLanguage == "en" && config.maxTokens == 1234)
        #expect(config.customCommands.map(\.name) == Self.goodNames && config.customCommands.allSatisfy(\.isValid))
        let refused = try #require(config.refusedCustomCommands.first)
        #expect(config.refusedCustomCommands.count == 1 && refused.name == "bad" && refused.reason == reason, "\(refused.reason)")
        #expect(refused.json == (try Self.json(entry)))
        #expect(config.unreadCustomCommands.isEmpty)
        #expect(!Command.catalog(config.customCommands).contains { $0.name == "bad" })
        #expect(!config.customCommands.contains { $0.name == "bad" })
    }

    @Test func withoutANameOrATypeOrNotAnObject() throws {
        let cases: [(String, Reason)] = [
            (#"{"type": "run", "argv": ["ls"]}"#, .missing(field: "name")),
            (#"{"name": null, "type": "prompt", "prompt": "x"}"#, .missing(field: "name")),
            (#"{"name": "x", "prompt": "x"}"#, .missing(field: "type")),
            (#"{"name": "x", "type": 7}"#, .wrongKind(field: "type", .text)),
            (#"{"name": 5, "type": "hologram"}"#, .wrongKind(field: "name", .text)),
            (#"{"type": "hologram"}"#, .missing(field: "name")),
            (#""just text""#, .unreadable),
            ("[1, 2]", .unreadable),
        ]
        for (entry, reason) in cases {
            let config = try Config.load(from: Self.file(Self.good + [entry]))
            #expect(config.customCommands.map(\.name) == Self.goodNames, "\(entry)")
            #expect(config.refusedCustomCommands.map(\.reason) == [reason], "\(entry)")
            #expect(config.refusedCustomCommands.map(\.json) == [try Self.json(entry)], "\(entry)")
        }
        let later = try Config.load(from: Self.file([#"{"name": "beam", "type": "hologram", "power": "max"}"#]))
        #expect(later.refusedCustomCommands.isEmpty && later.unreadCustomCommandNames == ["beam"])
    }

    @Test func everyFieldOfACommandHasItsKind() throws {
        let full = CustomCommand(name: "a", type: .suggestions, summary: "", prompt: "", argv: [""], stdin: "", ascii: true,
                                 timeoutSeconds: 1.5, icon: "", color: "", url: "", text: "", prefix: "", minChars: 1, compare: "",
                                 refresh: "", query: true, queryMinChars: 1, insert: .object([:]))
        guard case let .object(fields) = try JSONDecoder().decode(AIConfig.JSONValue.self, from: JSONEncoder().encode(full)) else {
            Issue.record("a command isn't written as an object")
            return
        }
        #expect(Set(fields.keys) == Set(CustomCommand.Refused.fields.map(\.name) + ["insert"]))
        for (name, kind) in CustomCommand.Refused.fields {
            #expect(fields[name].map(kind.fits) == true, "\(name)")
        }
    }

    @Test func itsJSONIsWrittenBackAsItWas() throws {
        let entry = #"{"name": "wrong", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two", "later": {"x": [1, true]}}"#
        let json = try Self.json(entry)
        let url = try Self.file([Self.good[0], entry, Self.good[1]])
        let store = SettingsStore(configURL: url)
        #expect(store.saveCommand(CustomCommand(name: "terse", type: .prompt, prompt: "Shorter"), editing: nil))
        #expect(try Self.entries(url).last == json)
        let saved = try Config.load(from: url)
        #expect(saved.customCommands.map(\.name) == ["polite", "py", "terse"])
        #expect(saved.refusedCustomCommands.map(\.json) == [json] && saved.maxTokens == 1234)

        let later = #"{"name": "beam", "type": "hologram"}"#
        try Data(#"{"customCommands": [\#(later), \#(entry), \#(Self.good[4])]}"#.utf8).write(to: url)
        let config = try Config.load(from: url)
        try config.write(to: url)
        #expect(try Self.entries(url) == [Self.json(Self.good[4]), json, Self.json(later)])
        let read = try Config.load(from: url)
        #expect(read.customCommands == config.customCommands && read.refusedCustomCommands == config.refusedCustomCommands)
        #expect(read.unreadCustomCommands == config.unreadCustomCommands)
    }

    @Test func itsNameIsTaken() throws {
        let config = try Config.load(from: Self.file([#"{"name": "jira", "type": "suggestions", "prefix": "J-", "argv": ["x"], "minChars": "two"}"#]))
        #expect(config.unreadCustomCommandNames == ["jira"])
        let mine = CustomCommand(name: "Jira", type: .prompt, prompt: "Hi")
        #expect(mine.problem(among: config.customCommands, unread: config.unreadCustomCommandNames) == .nameTaken)

        var renaming = try Config.load(from: Self.file([#"{"name": "reply", "type": "prompt", "prompt": "x"}"#,
                                                         #"{"name": "myreply", "type": "prompt", "prompt": 5}"#]))
        #expect(renaming.freeBuiltinNames(taken: []).map(\.new) == ["myownreply"])
    }

    @Test func settingsSayWhyAndDeleteIt() async throws {
        let url = try Self.file([Self.good[0], #"{"name": "wrong", "type": "suggestions", "prefix": "W-", "argv": ["/bin/echo"], "minChars": "two"}"#,
                                 #""just text""#])
        let library = PluginLibrary(directory: url.deletingLastPathComponent().appendingPathComponent("plugins", isDirectory: true))
        for platform in [SettingsPlatform.windows, .mac] {
            let service = SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library)
            let items = try await withInterfaceLanguage("en") { try #require(service.document().field("commands.custom")?.items) }
            #expect(items.map(\.id) == ["refused:0", "refused:1"])
            #expect(items.map(\.title) == ["@wrong", "@?"])
            #expect(items.allSatisfy { $0.actions == ["delete"] && $0.value == nil })
            #expect(items.first?.detail == "This command isn't used: “minChars” should be a whole number")
            #expect(items.last?.detail == "This command isn't used: it can't be read as a command")
            let ai = try await withInterfaceLanguage("en") { try #require(service.document().field("ai.commands")?.items) }
            #expect(ai.contains { $0.id == "polite" })
        }

        let service = SettingsService(store: SettingsStore(configURL: url), platform: .windows, library: library)
        let deleted = await service.perform(SettingsAction(field: "commands.custom", name: "delete", item: "refused:0"))
        #expect((try? deleted.get()) != nil)
        var config = try Config.load(from: url)
        #expect(config.customCommands.map(\.name) == ["polite"] && config.refusedCustomCommands.map(\.reason) == [.unreadable])
        #expect(config.maxTokens == 1234)
        let again = await service.perform(SettingsAction(field: "commands.custom", name: "delete", item: "refused:1"))
        #expect((try? again.get()) == nil)
        config = try Config.load(from: url)
        #expect(config.customCommands.map(\.name) == ["polite"] && config.refusedCustomCommands.count == 1)
    }

    @Test func theReasonsAsSettingsSaysThem() async {
        func said(_ entry: String) -> String { UIText.describe(CustomCommand.Refused(try! Self.json(entry))) }
        await withInterfaceLanguage("en") {
            #expect(said(#"{"name": "a", "type": "run", "argv": "ls"}"#) == "This command isn't used: “argv” should be a list, [ … ]")
            #expect(said(#"{"name": "a", "type": "run", "argv": ["ls"], "timeoutSeconds": "9"}"#)
                    == "This command isn't used: “timeoutSeconds” should be a number")
            #expect(said(#"{"name": "a", "type": "run", "argv": ["ls"], "ascii": 1}"#)
                    == "This command isn't used: “ascii” should be true or false")
            #expect(said(#"{"name": "a", "type": "prompt", "prompt": 1}"#) == "This command isn't used: “prompt” should be text")
            #expect(said(#"{"type": "prompt", "prompt": "x"}"#) == "This command isn't used: “name” is missing")
            #expect(said("3") == "This command isn't used: it can't be read as a command")
        }
        await withInterfaceLanguage("zh") {
            #expect(said(#"{"name": "a", "type": "suggestions", "prefix": "W-", "argv": ["x"], "minChars": "two"}"#)
                    == "这个命令没有用上：「minChars」应该是整数")
            #expect(said(#"{"name": "a"}"#) == "这个命令没有用上：缺少「type」")
        }
    }
}
