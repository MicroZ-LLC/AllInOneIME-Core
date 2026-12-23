import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets())
struct SettingsNameTheCombinationAcceptanceTests {
    typealias Names = MagicChordNamesAcceptanceTests
    typealias Texts = MagicChordNamesSettingsAcceptanceTests

    static let chord = MagicChordInputLineAcceptanceTests.commandSpace
    static let characters = ["~", "@", "#"]
    static let languages = CommandNamesWithACombinationAcceptanceTests.catalogLanguages
    static let plain = ["en": helpKey,
                        "zh-Hans": "输入一个符号，例如 @ 或 ~。打在行首打开命令列表。"]
    static let helpKey = "Type one symbol, such as @ or ~, to open commands at the start of a line."
    static let sentenceKey = "Press %@ anywhere to open the command panel."
    static let sentence = ["en": "Press ⌘␣ anywhere to open the command panel.", "zh-Hans": "在任意位置按 ⌘␣，打开命令面板。"]

    struct Live {
        var trigger: String
        var chord: KeyShortcut?
    }

    static func withService<Result>(_ language: String, file: Live, live: Live, _ body: (SettingsService, SettingsStore) throws -> Result) throws -> Result {
        let folder = TestScratch.temporary("names-combination-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        var config = Config.default
        config.uiLanguage = language
        (config.commandTrigger, config.magicChord) = (file.trigger, file.chord)
        config.customCommands = Names.own
        config.appProfiles = ["com.apple.mail": AppProfile(noAI: true)]
        try JSONEncoder().encode(config).write(to: url)
        let store = SettingsStore(configURL: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: store, platform: .mac, library: library, secrets: .inMemory())
        return try Names.withKey(live.trigger, live.chord, language: language) { try body(service, store) }
    }

    static func magicKey(_ language: String, _ trigger: String, _ chord: KeyShortcut?) throws -> (value: AIConfig.JSONValue?, help: String) {
        let live = Live(trigger: trigger, chord: chord)
        return try withService(language, file: live, live: live) { service, _ in
            service.interfaceLanguage = { _ in language }
            let field = try #require(service.document().field("commandTrigger"))
            return (field.value, field.help ?? "")
        }
    }

    static func texts(_ language: String, file: Live, live: Live) throws -> [String] {
        try withService(language, file: file, live: live) { service, _ in try Texts.texts(service.document()).sorted() }
    }

    static func agentEntry(_ language: String, _ trigger: String, _ chord: KeyShortcut?, _ picked: AgentKind, _ custom: [String]) -> String {
        Names.withKey(trigger, chord, language: language) {
            SessionText.shortName(.atAgent, picked: picked, custom: custom, language: language)
        }
    }

    @Test(arguments: languages, characters)
    func theFieldIsEmptyAndItsHelpNamesTheCombinationFirst(_ language: String, _ trigger: String) throws {
        CatalogLookupForTests.serve([Self.helpKey, Self.sentenceKey], in: Set(Self.languages).subtracting(["en", "zh-Hans"]))
        let combination = try Self.magicKey(language, trigger, Self.chord), character = try Self.magicKey(language, trigger, nil)
        #expect(combination.value == .string(""), "\(String(describing: combination.value))")
        #expect(character.value == .string(trigger), "\(String(describing: character.value))")
        #expect(!character.help.contains("⌘") && character.help.contains("@") && character.help.contains("~"), "\(character.help)")
        #expect(combination.help.hasSuffix(character.help) && combination.help != character.help, "\(combination.help)")
        let first = combination.help.dropLast(character.help.count).trimmingCharacters(in: .whitespaces)
        #expect(first == MagicKeyText.cardLine(chord: Self.chord, trigger: "", language: language), "\(first)")
        #expect(first.contains("⌘␣") && Names.leaks([first], trigger).isEmpty, "\(first)")
        if let plain = Self.plain[language], let sentence = Self.sentence[language] {
            #expect(character.help == plain && first == sentence)
            #expect(combination.help == sentence + (language == "en" ? " " : "") + plain)
        } else {
            let table = try #require(CatalogLookupForTests.tables[language])
            let help = try #require(table[Self.helpKey]), sentence = try #require(table[Self.sentenceKey])
            #expect(help != Self.helpKey && sentence != Self.sentenceKey)
            #expect(character.help == help && first == sentence.replacingOccurrences(of: "%@", with: "⌘␣"), "\(combination.help)")
        }
    }

    @Test(arguments: characters)
    func choosingASymbolReplacesTheCombination(_ symbol: String) throws {
        let live = Live(trigger: "~", chord: Self.chord)
        try Self.withService("en", file: live, live: live) { service, store in
            #expect((try? service.set("commandTrigger", to: .string(symbol)).get()) != nil)
            #expect(store.config.commandTrigger == symbol && store.config.magicChord == nil)
            let field = service.document().field("commandTrigger")
            #expect(field?.value == .string(symbol) && field?.help == Self.plain["en"], "\(String(describing: field))")
        }
    }

    @Test func theAgentsEntryReadsAsWords() {
        for trigger in Self.characters {
            #expect(Self.agentEntry("en", trigger, Self.chord, .claude, []) == "The agent command's agent (Claude Code)")
            #expect(Self.agentEntry("zh-Hans", trigger, Self.chord, .claude, []) == "agent 命令用的 agent（Claude Code）")
            #expect(Self.agentEntry("en", trigger, nil, .claude, []) == "\(trigger)agent's agent (Claude Code)")
            #expect(Self.agentEntry("zh-Hans", trigger, nil, .claude, []) == "\(trigger)agent 的 agent（Claude Code）")
        }
    }

    @Test(arguments: languages, characters)
    func theAgentsEntryNamesNoKeyAndAlwaysTheAgent(_ language: String, _ trigger: String) {
        for (picked, custom, name) in [(AgentKind.claude, [String](), "Claude Code"), (.custom, ["/opt/tools/team@agent", "--run"], "team@agent"),
                                       (.custom, ["/opt/tools/~agent"], "~agent")] {
            let entry = Self.agentEntry(language, trigger, Self.chord, picked, custom)
            #expect(Days.times(name, in: entry) == 1, "\(entry)")
            let rest = entry.replacingOccurrences(of: name, with: "")
            #expect(!rest.contains("@") && !rest.contains("~") && !rest.contains("#") && !rest.contains("⌘") && !rest.contains("␣"), "\(entry)")
            #expect(!entry.unicodeScalars.contains { $0.properties.isNoncharacterCodePoint }, "\(entry)")
        }
    }

    @Test(arguments: languages.filter { !["en", "zh-Hans"].contains($0) })
    func theAgentsEntryIsTranslatedWithoutAKey(_ language: String) throws {
        let translation = try #require(CatalogLookupForTests.tables[language]?["The agent command's agent (%@)"])
        #expect(translation != "The agent command's agent (%@)" && Days.times("%@", in: translation) == 1, "\(translation)")
        let rest = translation.replacingOccurrences(of: "%@", with: "")
        #expect(!rest.contains("@") && !rest.contains("~") && !rest.contains("⌘"), "\(translation)")
    }

    private typealias Days = MessageDaysAcceptanceTests

    @Test(arguments: characters, ["en", "zh-Hans"])
    func theFilesCombinationIsNamedBeforeASessionToldIt(_ trigger: String, _ language: String) throws {
        let combination = Live(trigger: trigger, chord: Self.chord), character = Live(trigger: trigger, chord: nil)
        let told = try Self.texts(language, file: combination, live: combination)
        #expect(told.contains { $0.contains("⌘␣") }, "the premise: \(told)")
        for live in [character, Live(trigger: "@", chord: nil)] {
            let early = try Self.texts(language, file: combination, live: live)
            #expect(early == told, "\(Set(early).symmetricDifference(told))")
        }
    }

    @Test(arguments: characters, ["en", "zh-Hans"])
    func withNoneInTheFileTheCharacterIsNamedWhateverTheLiveValueIs(_ trigger: String, _ language: String) throws {
        let combination = Live(trigger: trigger, chord: Self.chord), character = Live(trigger: trigger, chord: nil)
        let told = try Self.texts(language, file: character, live: character)
        #expect(told.contains(trigger + "improve") && !told.contains { $0.contains("⌘␣") }, "the premise: \(told.filter { $0.contains("improve") })")
        let stale = try Self.texts(language, file: character, live: combination)
        #expect(stale == told, "\(Set(stale).symmetricDifference(told))")
    }
}
