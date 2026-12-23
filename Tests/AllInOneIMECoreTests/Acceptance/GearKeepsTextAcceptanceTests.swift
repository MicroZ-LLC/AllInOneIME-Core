import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct GearKeepsTextAcceptanceTests {
    static let editor = "com.example.editor"
    static let before = "Dear all,\n"
    static let after = "\nBest regards"
    static let sentences = [
        "write a polite answer to the landlord", "帮我写一封给房东的回信", "tr hello", "a b", "settingsx", "一二三四五六七八九",
    ]
    static let shortWords = ["", "tr", "settings", "zzzz", "系统设置", "一二三四五六七八"]
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    private func host(chinese: Bool = false) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        let settled = config
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.app = Self.editor
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    private func hostBetweenText(chinese: Bool = false) -> FakeHost {
        let host = host(chinese: chinese)
        host.document = Self.before + Self.after
        host.caretOffset = (Self.before as NSString).length
        return host
    }

    private func expectSettingsOpenedOnce(_ host: FakeHost, document: String, _ note: String,
                                          sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.settingsOpened == [nil], "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        #expect(host.opened.isEmpty, "\(note): \(host.opened)", sourceLocation: sourceLocation)
        #expect(host.panel == nil, "\(note)", sourceLocation: sourceLocation)
        #expect(host.composer.draft == "" && host.marked == "", "\(note): \(host.composer.draft)", sourceLocation: sourceLocation)
        #expect(!host.composer.isComposing && !host.composer.engineState.isComposing, "\(note)", sourceLocation: sourceLocation)
        let usage = host.composer.commandUsage
        #expect(abs(usage.score("settings") - 1) < 0.01, "\(note): \(usage.score("settings"))", sourceLocation: sourceLocation)
        #expect(abs(usage.score("settings", in: Self.editor) - 1) < 0.01, "\(note)", sourceLocation: sourceLocation)
    }

    @Test(arguments: sentences)
    func theGearLeavesATypedSentenceAsEscDoes(_ sentence: String) async throws {
        try await withInterfaceLanguage("en") {
            let escaped = hostBetweenText()
            escaped.type("@" + sentence)
            escaped.press(FakeHost.escape)
            #expect(escaped.document == Self.before + "@" + sentence + Self.after, "\(escaped.document)")

            let geared = hostBetweenText()
            geared.type("@" + sentence)
            try #require(geared.panel?.showsSettings == true)
            geared.send(.openSettings)
            expectSettingsOpenedOnce(geared, document: Self.before + "@" + sentence + Self.after, sentence)
            #expect(geared.document == escaped.document)
        }
    }

    @Test func theGearLeavesASentenceWithPinyinBeingComposedAtItsEnd() async throws {
        try await withInterfaceLanguage("en") {
            let typed = "@帮我写一封给房东的回信nihao"
            let escaped = hostBetweenText(chinese: true)
            escaped.type(typed)
            escaped.press(FakeHost.escape)
            #expect(escaped.document == Self.before + typed + Self.after, "\(escaped.document)")

            let geared = hostBetweenText(chinese: true)
            geared.type(typed)
            try #require(geared.composer.engineState.isComposing && geared.panel?.showsSettings == true)
            geared.send(.openSettings)
            expectSettingsOpenedOnce(geared, document: Self.before + typed + Self.after, "pinyin")
            #expect(geared.document == escaped.document)
        }
    }

    @Test(arguments: shortWords)
    func theGearLeavesNothingOfAShortWord(_ word: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = hostBetweenText()
            host.type("@" + word)
            try #require(host.panel?.showsSettings == true)
            host.send(.openSettings)
            expectSettingsOpenedOnce(host, document: Self.before + Self.after, word)
        }
    }

    @Test(arguments: ["wo", "nihao"])
    func theGearLeavesNothingOfAShortWordBeingComposed(_ pinyin: String) async throws {
        try await expectNothingLeftOfPinyin(pinyin)
    }

    @Test(arguments: ["jintian", "zhongguo"])
    func theGearLeavesNothingOfSevenOrEightLettersBeingComposed(_ pinyin: String) async throws {
        try await expectNothingLeftOfPinyin(pinyin)
    }

    private func expectNothingLeftOfPinyin(_ pinyin: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = hostBetweenText(chinese: true)
            host.type("@" + pinyin)
            try #require(host.composer.engineState.isComposing && host.panel?.showsSettings == true)
            host.send(.openSettings)
            expectSettingsOpenedOnce(host, document: Self.before + Self.after, pinyin)
        }
    }

    @Test(arguments: ["", "tr"] + sentences)
    func theGearLeavesASelectionAsItIsAndPutsNothingIn(_ typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.document = "hello there"
            host.selection = 0..<5
            host.press(FakeHost.at)
            try #require(host.composer.selection?.text == "hello")
            host.type(typed)
            try #require(host.panel?.showsSettings == true)
            host.send(.openSettings)
            expectSettingsOpenedOnce(host, document: "hello there", typed)
        }
    }

    static let selected = "hello there"
    static let letter = KeyEvent(keyCode: 0, characters: "x")
    static let sentencesWithoutASpace = sentences.filter { !$0.contains(" ") }
    static let sentencesWithASpace = sentences.filter { $0.contains(" ") }
    static let interruptions: [Interruption] = [.key(letter), .key(FakeHost.escape), .key(backspaceKey), .focusLost]

    enum Interruption: CustomStringConvertible {
        case key(KeyEvent)
        case focusLost

        var description: String {
            switch self {
            case let .key(event): "key \(event.keyCode)"
            case .focusLost: "focus lost"
            }
        }
    }

    private func hostReadingSelection(selected: Bool, typed: String) throws -> FakeHost {
        let host = host()
        let start = (Self.before as NSString).length
        host.document = Self.before + (selected ? Self.selected : "") + Self.after
        host.caretOffset = start
        host.selection = selected ? start..<start + (Self.selected as NSString).length : nil
        host.selectionReadsWait = true
        var told = host.context
        told.selection = nil
        told.selectionFollows = true
        told.beforeCaret = .unknown
        host.press(FakeHost.at, with: told)
        try #require(host.selectionReads.count == 1 && host.composer.selectionPending)
        host.type(typed)
        try #require(host.panel?.showsSettings == true)
        return host
    }

    private func expectTheGearWaitsAndKeepsTheSelection(_ sentence: String,
                                                        sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: true, typed: sentence)
            let (document, selection) = (host.document, host.selection)
            host.send(.openSettings)
            #expect(host.document == document, "before the read lands: \(host.document)", sourceLocation: sourceLocation)
            host.answerFieldReads()
            expectSettingsOpenedOnce(host, document: document, sentence, sourceLocation: sourceLocation)
            #expect(host.selection == selection, "\(sentence)", sourceLocation: sourceLocation)
        }
    }

    private func expectTheGearWaitsAndLeavesTheSentence(_ sentence: String,
                                                       sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: false, typed: sentence)
            host.send(.openSettings)
            #expect(host.document == Self.before + Self.after, "before the read lands: \(host.document)", sourceLocation: sourceLocation)
            host.answerFieldReads()
            expectSettingsOpenedOnce(host, document: Self.before + "@" + sentence + Self.after, sentence, sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: sentencesWithoutASpace)
    func theGearClickedBeforeTheSelectionIsReadKeepsTheSelection(_ sentence: String) async throws {
        try await expectTheGearWaitsAndKeepsTheSelection(sentence)
    }

    @Test(arguments: sentencesWithASpace)
    func theGearClickedBeforeTheSelectionIsReadKeepsTheSelectionAfterASentenceWithASpace(_ sentence: String) async throws {
        try await expectTheGearWaitsAndKeepsTheSelection(sentence)
    }

    @Test(arguments: sentencesWithoutASpace)
    func theGearClickedBeforeTheReadFindsNothingSelectedLeavesTheSentence(_ sentence: String) async throws {
        try await expectTheGearWaitsAndLeavesTheSentence(sentence)
    }

    @Test(arguments: sentencesWithASpace)
    func theGearClickedBeforeTheReadFindsNothingSelectedLeavesASentenceWithASpace(_ sentence: String) async throws {
        try await expectTheGearWaitsAndLeavesTheSentence(sentence)
    }

    @Test(arguments: shortWords, [true, false])
    func theGearOpensAtOnceForAShortWordWhateverTheReadSays(_ word: String, _ selected: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: selected, typed: word)
            let (document, selection) = (host.document, host.selection)
            host.send(.openSettings)
            expectSettingsOpenedOnce(host, document: document, "\(word), at once")
            host.answerFieldReads()
            expectSettingsOpenedOnce(host, document: document, "\(word), once read")
            #expect(host.selection == selection, "\(word)")
        }
    }

    private func expectTheSelectionIsNeverReplaced(_ sentence: String, _ interruption: Interruption,
                                                   sourceLocation: SourceLocation = #_sourceLocation) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: true, typed: sentence)
            var replaced: [String] = []
            host.inserted = { if !$0.replaced.isEmpty { replaced.append("\($0.replaced) by \($0.text)") } }
            host.send(.openSettings)
            switch interruption {
            case let .key(event): host.press(event)
            case .focusLost: host.send(.blur)
            }
            #expect(replaced.isEmpty, "\(sentence), \(interruption), before the read lands: \(replaced)", sourceLocation: sourceLocation)
            host.answerFieldReads()
            #expect(replaced.isEmpty, "\(sentence), \(interruption): \(replaced)", sourceLocation: sourceLocation)
            #expect(host.document.contains(Self.selected), "\(sentence), \(interruption): \(host.document)", sourceLocation: sourceLocation)
            #expect(host.settingsOpened.count <= 1, "\(sentence), \(interruption): \(host.settingsOpened)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: sentencesWithoutASpace, [letter, FakeHost.escape, backspaceKey])
    func aKeyAfterTheGearNeverReplacesTheSelectionBeingRead(_ sentence: String, _ key: KeyEvent) async throws {
        try await expectTheSelectionIsNeverReplaced(sentence, .key(key))
    }

    @Test(arguments: sentencesWithoutASpace)
    func focusLostAfterTheGearNeverReplacesTheSelectionBeingRead(_ sentence: String) async throws {
        try await expectTheSelectionIsNeverReplaced(sentence, .focusLost)
    }

    @Test(arguments: sentencesWithASpace, interruptions)
    func nothingAfterTheGearReplacesTheSelectionBeingReadAfterASentenceWithASpace(_ sentence: String,
                                                                                _ interruption: Interruption) async throws {
        try await expectTheSelectionIsNeverReplaced(sentence, interruption)
    }

    private static func help(language: String, trigger: String, chord: KeyShortcut?) throws -> String {
        let folder = TestScratch.temporary("gear-keeps-text-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        var config = Config.default
        config.uiLanguage = language
        config.commandTrigger = trigger
        config.magicChord = chord
        try JSONEncoder().encode(config).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        let service = SettingsService(store: SettingsStore(configURL: url), platform: .mac, library: library, secrets: .inMemory())
        return try #require(service.document().field("ai.commands")?.help)
    }

    @Test(arguments: ["@", "~"])
    func withoutAKeyCombinationTheHelpSaysToTypeTheCharacter(_ trigger: String) throws {
        let english = try Self.help(language: "en", trigger: trigger, chord: nil)
        #expect(english.contains("Type \(trigger) "), "\(english)")
        let chinese = try Self.help(language: "zh-Hans", trigger: trigger, chord: nil)
        #expect(chinese.contains("打 \(trigger) "), "\(chinese)")
        for help in [english, chinese] {
            #expect(!help.contains(MagicChord.name(Self.chord, language: "en")), "\(help)")
            #expect(trigger == "@" || !help.contains("@"), "\(help)")
        }
    }

    @Test(arguments: ["en", "zh-Hans"], ["@", "~"])
    func withAKeyCombinationTheHelpNamesItInsteadOfTheCharacter(_ language: String, _ trigger: String) throws {
        let help = try Self.help(language: language, trigger: trigger, chord: Self.chord)
        #expect(help.contains(MagicChord.name(Self.chord, language: language)), "\(help)")
        #expect(!help.contains("@") && !help.contains("~"), "\(help)")
        #expect(!help.contains("Type ") && !help.contains("打 "), "\(help)")
    }

    @Test func theHelpIsTranslatedInEveryOtherLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let shown = MagicChord.name(Self.chord, language: "en")
        let english = try Self.help(language: "en", trigger: "@", chord: Self.chord)
        #expect(english.contains(shown), "\(english)")
        let key = english.replacingOccurrences(of: shown, with: "%@")
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(key, in: strings), "no live catalog entry \"\(key)\"")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        for language in Cleanup079FalseTextAcceptanceTests.others {
            let text = Cleanup079FalseTextAcceptanceTests.plain(translated[language] ?? "")
            #expect(!text.isEmpty && text != key, "\(language): \(text)")
            #expect(text.contains("%@"), "\(language) doesn't name the key combination: \(text)")
            #expect(!text.replacingOccurrences(of: "%@", with: "").contains("@"), "\(language) names the character: \(text)")
        }
    }
}
