import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct CommandNamesWithACombinationAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests

    static let characters = ["@", "~", "#"]
    static let stored = ["~", "@"]
    static let catalogLanguages = ["en", "zh-Hans"] + Cleanup079FalseTextAcceptanceTests.others

    static func scoped<T>(_ language: String, trigger: String = "@", chord: KeyShortcut? = nil, _ body: () throws -> T) rethrows -> T {
        let interface = UIText.ScopedInterface(choice: language, commandTrigger: trigger)
        interface.magicChord = chord
        return try UIText.$scopedInterface.withValue(interface) { try UIText.$scopedLanguage.withValue(language, operation: body) }
    }

    static func shown(_ language: String) -> String { MagicChord.name(Chord.chord, language: language) }

    static func noticesOfAnAgentStarted(trigger: String, chord: KeyShortcut?) -> [String] {
        let host = Chord.host(trigger: trigger, chord: chord) {
            $0.agent = .claude
            $0.claudeInBackground = true
        }
        host.session.services.startAgent = { _ in "agent" }
        host.press(chord == nil ? TriggerPunctuationAcceptanceTests.key(trigger) : Chord.chordKey)
        host.type("agent")
        host.press(FakeHost.space)
        host.type("fix")
        host.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r"))
        return host.outputs.compactMap { output -> String? in
            switch output {
            case let .notice(text), let .noticeElsewhere(text, _, _): text
            default: nil
            }
        }
    }

    @Test(arguments: stored)
    func theNoticeOfAnAgentInTheBackgroundNamesTasksAlone(_ trigger: String) async {
        await Chord.inEnglish {
            let notices = Self.noticesOfAnAgentStarted(trigger: trigger, chord: Chord.chord)
            #expect(notices.contains("Started in the background; you'll be notified when it's done (tasks)"), "\(notices)")
        }
    }

    @Test(arguments: characters)
    func withACharacterTheNoticeOfAnAgentNamesTasksWithIt(_ trigger: String) async {
        await Chord.inEnglish {
            let notices = Self.noticesOfAnAgentStarted(trigger: trigger, chord: nil)
            #expect(notices.contains("Started in the background; you'll be notified when it's done (\(trigger)tasks)"), "\(notices)")
        }
    }

    @Test func aNameGluedToALetterOfAnotherLanguageIsNamedAlone() {
        for language in ["ja", "en", "zh-Hans"] {
            Self.scoped(language, chord: Chord.chord) {
                #expect(UIText.triggered("agentと@reply") == "agentとreply")
                #expect(UIText.triggered("用@reply或@improve") == "用reply或improve")
                #expect(UIText.triggered("最初に@を入力") == "最初に\(Self.shown(language))を入力")
            }
        }
        for trigger in Self.characters {
            Self.scoped("ja", trigger: trigger) {
                #expect(UIText.triggered("agentと@reply") == "agentと\(trigger)reply")
                #expect(PanelPresenter.withTrigger("agentと@reply", trigger) == "agentと\(trigger)reply")
            }
        }
    }
}

extension CommandNamesWithACombinationAcceptanceTests {
    static func catalogTexts(_ language: String) throws -> [String] {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings().filter { $0.value["extractionState"] as? String != "stale" }
        let texts = strings.compactMap { key, entry -> String? in
            switch language {
            case "en": key
            case "zh-Hans": entry["comment"] as? String
            default: Cleanup079FalseTextAcceptanceTests.translations(entry)[language]
            }
        }
        return texts.map { $0.replacingOccurrences(of: #"%(?:\d+\$)?@"#, with: "demo", options: .regularExpression) }.filter { $0.contains("@") }
    }

    @Test func theSweepReadsEveryLanguage() {
        #expect(Self.catalogLanguages.count == 9 && Self.catalogLanguages.contains("ja"), "\(Self.catalogLanguages)")
    }

    @Test(arguments: catalogLanguages)
    func noTextOfTheCatalogGluesTheCombinationToAName(_ language: String) throws {
        let texts = try Self.catalogTexts(language)
        #expect(texts.count > 20, "\(texts.count)")
        let shown = Self.shown(language)
        let glued = NSRegularExpression.escapedPattern(for: shown) + "[A-Za-z0-9]"
        let wrong = Self.scoped(language, chord: Chord.chord) {
            texts.map { (text: $0, named: UIText.triggered($0)) }.filter { text, named in
                let alone = text.range(of: "@(?![A-Za-z])", options: .regularExpression) != nil
                return named.contains("@") || alone && !named.contains(shown)
                    || named.range(of: glued, options: .regularExpression) != nil
            }
        }
        #expect(wrong.isEmpty, "\(wrong)")
    }

    @Test(arguments: catalogLanguages, characters)
    func everyTextOfTheCatalogNamesCommandsWithTheCharacter(_ language: String, _ trigger: String) throws {
        for text in try Self.catalogTexts(language) {
            let named = Self.scoped(language, trigger: trigger) { UIText.triggered(text) }
            #expect(named == text.replacingOccurrences(of: "@", with: trigger))
            guard trigger != "@" else { continue }
            let panel = PanelPresenter.withTrigger(text, trigger)
            #expect(panel.range(of: "@[A-Za-z]", options: .regularExpression) == nil, "\(panel)")
        }
    }
}

extension CommandNamesWithACombinationAcceptanceTests {
    static func document(_ language: String, trigger: String, chord: KeyShortcut?) throws -> SettingsDocument {
        let folder = TestScratch.temporary("names-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        var config = Config.default
        config.uiLanguage = language
        config.commandTrigger = trigger
        config.magicChord = chord
        config.appProfiles = ["com.apple.mail": AppProfile(noAI: true)]
        try JSONEncoder().encode(config).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: library, secrets: .inMemory())
        return scoped(language, trigger: trigger) { service.document() }
    }

    static func noAIHelp(_ document: SettingsDocument) throws -> String? {
        let item = try #require(document.field("apps.profiles")?.items?.first)
        return try #require(item.fields?.first { $0.id.hasSuffix(".noAI") }).help
    }

    static func actionKeyHelp(_ language: String, _ name: String) -> String {
        language == "en"
            ? "Return runs a command typed with \(name); while pinyin isn't picked yet, it puts in the letters as typed. "
                + "Without \(name), Return is a normal Return."
            : "\(name) 命令写完按 ⏎ 执行。拼音没选完时，⏎ 把字母原样放进去，和平时打字一样。没有 \(name) 时 ⏎ 就是普通回车。"
    }

    static func noAI(_ language: String, _ trigger: String) -> String {
        let text = language == "en"
            ? "@improve, @translate, @question, @agent and the like send nothing to the AI; typing and the other commands work."
            : "@improve、@translate、@question、@agent 等不会发给 AI，打字和别的命令照常。"
        return text.replacingOccurrences(of: "@", with: trigger)
    }

    @Test(arguments: ["en", "zh-Hans"], stored)
    func theSettingsNameTheCombinationWithNoSessionRunning(_ language: String, _ trigger: String) throws {
        let document = try Self.document(language, trigger: trigger, chord: Chord.chord)
        #expect(document.field("actionKey")?.help == Self.actionKeyHelp(language, Self.shown(language)))
        #expect(try Self.noAIHelp(document) == Self.noAI(language, ""))
    }

    @Test(arguments: ["en", "zh-Hans"], characters)
    func withACharacterTheSettingsAreWhatTheyWere(_ language: String, _ trigger: String) throws {
        let document = try Self.document(language, trigger: trigger, chord: nil)
        #expect(document.field("actionKey")?.help == Self.actionKeyHelp(language, trigger))
        #expect(try Self.noAIHelp(document) == Self.noAI(language, trigger))
    }

    static func listTexts(_ name: String) -> [String] {
        ["Show in the \(name) list",
         "Off: it isn't in the \(name) command list, and \(name) with its name is just text; its suggestions still show."]
    }

    @Test func theCommandListSwitchNamesTheLiveCombination() {
        for trigger in Self.stored {
            Self.scoped("en", trigger: trigger, chord: Chord.chord) {
                #expect([UIText.showInCommandList(), UIText.showInCommandListHelp()] == Self.listTexts(Self.shown("en")))
            }
        }
        for trigger in Self.characters {
            Self.scoped("en", trigger: trigger) {
                #expect([UIText.showInCommandList(), UIText.showInCommandListHelp()] == Self.listTexts(trigger))
            }
        }
    }
}

extension CommandNamesWithACombinationAcceptanceTests {
    static func refusal(_ language: String, trigger: String, chord: KeyShortcut?) async -> String? {
        let folder = TestScratch.temporary("names-plugin-\(UUID().uuidString)", isDirectory: true)
        let library = PluginLibrary(directory: folder)
        let entry = PluginIndex.Entry(name: "stock", version: "1.0.0", base: "stock/", files: [:])
        let interface = UIText.ScopedInterface(choice: language, commandTrigger: trigger)
        interface.magicChord = chord
        return await UIText.$scopedInterface.withValue(interface) {
            await UIText.$scopedLanguage.withValue(language) { await SettingsStore.install(entry, from: library) }
        }
    }

    @Test(arguments: characters)
    func aPluginThatIsNotInstalledIsNamedWithTheCharacter(_ trigger: String) async throws {
        let english = try #require(await Self.refusal("en", trigger: trigger, chord: nil))
        #expect(english.hasPrefix("Couldn't install \(trigger)stock: ") && english.contains("plugin.json"), "\(english)")
        let chinese = try #require(await Self.refusal("zh-Hans", trigger: trigger, chord: nil))
        #expect(chinese.hasPrefix("无法安装 \(trigger)stock："), "\(chinese)")
    }

    @Test(arguments: stored)
    func aPluginThatIsNotInstalledIsNamedAloneWithACombination(_ trigger: String) async throws {
        let english = try #require(await Self.refusal("en", trigger: trigger, chord: Chord.chord))
        #expect(english.hasPrefix("Couldn't install stock: ") && english.contains("plugin.json"), "\(english)")
        let chinese = try #require(await Self.refusal("zh-Hans", trigger: trigger, chord: Chord.chord))
        #expect(chinese.hasPrefix("无法安装 stock："), "\(chinese)")
    }

    static func expectRenamed(trigger: String, chord: KeyShortcut?, name: String) {
        scoped("en", trigger: trigger, chord: chord) {
            let english = Composer.ReplyMessages.make(language: "en"), chinese = Composer.ReplyMessages.make(language: "zh-Hans")
            #expect(english.renamed(old: "Reply", new: "myreply") == "Your own \(name)reply is now \(name)myreply: \(name)reply is built in")
            #expect(chinese.renamed(old: "note", new: "mynote") == "你自己的 \(name)note 改名为 \(name)mynote：\(name)note 现在是内置命令")
            for off in Command.off.prefix(1) {
                #expect(english.renamed(old: off.name, new: "mine") == "Your own \(name)\(off.name) is now \(name)mine")
            }
        }
    }

    @Test func aRenamedCommandIsNamedWithTheCharacterAndAloneWithACombination() {
        for trigger in Self.characters { Self.expectRenamed(trigger: trigger, chord: nil, name: trigger) }
        for trigger in Self.stored { Self.expectRenamed(trigger: trigger, chord: Chord.chord, name: "") }
    }
}
