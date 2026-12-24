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
        let usage = Locked(initialState: CommandUsage())
        services.loadCommandUsage = { usage.withLock { $0 } }
        services.saveCommandUsage = { saved in usage.withLock { $0 = saved } }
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
    static let keysAfterTheGear = [letter, FakeHost.escape, backspaceKey]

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

    @Test(arguments: sentencesWithASpace, [true, false])
    func theGearAfterASentenceWithASpaceWaitsForTheRead(_ sentence: String, _ selected: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: selected, typed: sentence)
            try #require(host.composer.selectionPending)
        }
        if selected {
            try await expectTheGearWaitsAndKeepsTheSelection(sentence)
        } else {
            try await expectTheGearWaitsAndLeavesTheSentence(sentence)
        }
    }

    @Test(arguments: sentences)
    func theGearLeavesASentenceTypedAfterTheReadFoundNothingSelected(_ sentence: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: false, typed: "")
            host.answerFieldReads()
            try #require(!host.composer.selectionPending && host.composer.selection == nil)
            host.type(sentence)
            try #require(host.panel?.showsSettings == true)
            host.send(.openSettings)
            expectSettingsOpenedOnce(host, document: Self.before + "@" + sentence + Self.after, sentence)
        }
    }

    @Test(arguments: sentencesWithoutASpace)
    func theGearClickedBeforeTheReadFindsNothingSelectedLeavesTheSentence(_ sentence: String) async throws {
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

    @Test(arguments: sentencesWithoutASpace, keysAfterTheGear)
    func aKeyAfterTheGearNeverReplacesTheSelectionBeingRead(_ sentence: String, _ key: KeyEvent) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostReadingSelection(selected: true, typed: sentence)
            var replaced: [String] = []
            host.inserted = { if !$0.replaced.isEmpty { replaced.append("\($0.replaced) by \($0.text)") } }
            host.send(.openSettings)
            host.press(key)
            #expect(replaced.isEmpty, "\(sentence), key \(key.keyCode), before the read lands: \(replaced)")
            host.answerFieldReads()
            #expect(replaced.isEmpty, "\(sentence), key \(key.keyCode): \(replaced)")
            #expect(host.document.contains(Self.selected), "\(sentence), key \(key.keyCode): \(host.document)")
            #expect(host.settingsOpened.count <= 1, "\(sentence), key \(key.keyCode): \(host.settingsOpened)")
        }
    }

    @Test(arguments: sentencesWithASpace, keysAfterTheGear)
    func aKeyAfterTheGearAndASentenceWithASpaceTakesTheWaitingGearBack(_ sentence: String, _ key: KeyEvent) async throws {
        try await withInterfaceLanguage("en") {
            let kept = try hostReadingSelection(selected: true, typed: sentence)
            let (document, selection) = (kept.document, kept.selection)
            kept.send(.openSettings)
            kept.press(key)
            kept.answerFieldReads()
            expectSettingsOpenedOnce(kept, document: document, "\(sentence), key \(key.keyCode), selected")
            #expect(kept.selection == selection, "\(sentence), key \(key.keyCode)")

            let none = try hostReadingSelection(selected: false, typed: sentence)
            none.send(.openSettings)
            none.press(key)
            #expect(none.document == Self.before + Self.after, "\(sentence), key \(key.keyCode), before the read lands: \(none.document)")
            none.answerFieldReads()
            let ends = key == FakeHost.escape
            #expect(none.settingsOpened.isEmpty, "\(sentence), key \(key.keyCode): \(none.settingsOpened)")
            #expect(none.document == Self.before + (ends ? "@" + sentence : "") + Self.after, "\(sentence), key \(key.keyCode): \(none.document)")
            #expect(none.composer.isComposing != ends, "\(sentence), key \(key.keyCode): \(none.composer.draft)")
        }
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

extension GearKeepsTextAcceptanceTests {
    enum MagicKey: CaseIterable {
        case character
        case combination

        var event: KeyEvent { self == .character ? FakeHost.at : MagicChordAcceptanceTests.chordKey }

        func asTyped(_ sentence: String) -> String { self == .character ? "@" + sentence : sentence }
    }

    enum ToldRange {
        case untold
        case empty
        case notEmpty
    }

    enum ReadEnd: CaseIterable {
        case findsText
        case findsTextWhereNoneWasTold
        case findsNothing
        case givesUpOnASelection

        var selected: Bool { self != .findsNothing }
        var told: ToldRange { self == .findsText || self == .givesUpOnASelection ? .notEmpty : .empty }

        func land(_ host: FakeHost) {
            if self == .givesUpOnASelection { host.selectionReadsGiveUp() } else { host.answerFieldReads() }
        }
    }

    enum WaitingRow: CaseIterable {
        case returnKey
        case tab
        case click

        func start(_ host: FakeHost) {
            switch self {
            case .returnKey: host.press(FakeHost.enter)
            case .tab: host.press(FakeHost.tab)
            case .click: host.send(.pick(0))
            }
        }
    }

    enum SecureWay: CaseIterable {
        case sameField
        case anotherField
    }

    struct Scene {
        let host: FakeHost
        let model: OneAtKeyAloneTests.Model
        let engine: FakeEngine
        let told: FieldContext
        let magicKey: MagicKey
        let document: String
        let selection: Range<Int>?

        func type(_ text: String) {
            var later = told
            later.selectionFollows = false
            for character in text {
                let key = character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
                host.press(key, with: later)
            }
        }

        func documentHolding(_ sentence: String) -> String {
            GearKeepsTextAcceptanceTests.before + magicKey.asTyped(sentence) + GearKeepsTextAcceptanceTests.after
        }
    }

    private func scene(_ magicKey: MagicKey, told range: ToldRange, selected: Bool, reads: Bool = false, terminal: Bool = false,
                       chinese: Bool = false, adjust: (inout Config) -> Void = { _ in }) throws -> Scene {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.magicChord = magicKey == .combination ? Self.chord : nil
        adjust(&config)
        let settled = config, engine = FakeEngine(), model = OneAtKeyAloneTests.Model()
        var services = SessionServices(converter: Converter(loadConfig: { settled }, loadJargon: { _ in [] }, appleModel: model),
                                       loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let usage = Locked(initialState: CommandUsage())
        services.loadCommandUsage = { usage.withLock { $0 } }
        services.saveCommandUsage = { saved in usage.withLock { $0 = saved } }
        let host = FakeHost(services: services)
        host.app = Self.editor
        host.terminal = terminal
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        let start = (Self.before as NSString).length
        host.document = Self.before + (selected ? Self.selected : "") + Self.after
        host.caretOffset = start
        host.selection = selected ? start..<start + (Self.selected as NSString).length : nil
        host.selectionReadsWait = true
        var told = host.context
        told.selection = nil
        told.selectionFollows = reads
        switch range {
        case .untold: told.selectedRange = nil
        case .empty: told.selectedRange = start..<start
        case .notEmpty: try #require(told.selectedRange?.isEmpty == false)
        }
        let scene = Scene(host: host, model: model, engine: engine, told: told, magicKey: magicKey,
                          document: host.document, selection: host.selection)
        host.press(magicKey.event, with: told)
        try #require(host.composer.oneAt != nil && host.composer.selection == nil)
        try #require(host.composer.selectionPending == reads && host.selectionReads.count == (reads ? 1 : 0))
        return scene
    }

    private func clickGear(_ scene: Scene) throws {
        try #require(scene.host.panel?.showsSettings == true)
        scene.host.send(.openSettings)
    }

    private func expectNothingWentIn(_ scene: Scene, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        expectSettingsOpenedOnce(scene.host, document: scene.document, note, sourceLocation: sourceLocation)
        #expect(scene.host.selection == scene.selection, "\(note)", sourceLocation: sourceLocation)
    }

    private func expectTheSentenceWentIn(_ scene: Scene, _ sentence: String, sourceLocation: SourceLocation = #_sourceLocation) {
        expectSettingsOpenedOnce(scene.host, document: scene.documentHolding(sentence), sentence, sourceLocation: sourceLocation)
    }

    private func expectNoRowRan(_ scene: Scene, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        scene.host.settle(timeout: 0.2) { false }
        #expect(scene.model.requests.isEmpty, "\(note): \(scene.model.requests.count)", sourceLocation: sourceLocation)
        #expect(!scene.host.composer.isLevelTwo && scene.host.composer.draftCommand == nil, "\(note)", sourceLocation: sourceLocation)
        #expect(scene.host.platformActions.isEmpty && scene.host.openedAgents.isEmpty && scene.host.copied.isEmpty, "\(note)",
                sourceLocation: sourceLocation)
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func theGearPutsNothingInWhenARangeIsToldWithoutItsText(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .notEmpty, selected: true)
            scene.type(sentence)
            try clickGear(scene)
            expectNothingWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func theGearPutsNothingInWhenNoRangeIsTold(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            for selected in [true, false] {
                let scene = try scene(magicKey, told: .untold, selected: selected)
                scene.type(sentence)
                try clickGear(scene)
                expectNothingWentIn(scene, "\(sentence), selected: \(selected)")
            }
        }
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func theGearPutsNothingInWhenTheReadOfAToldRangeFoundNothing(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .notEmpty, selected: true, reads: true)
            scene.host.selectionReadsGiveUp()
            try #require(!scene.host.composer.selectionPending)
            scene.type(sentence)
            try clickGear(scene)
            expectNothingWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentencesWithoutASpace, MagicKey.allCases)
    func theWaitingGearPutsNothingInWhenTheReadOfAToldRangeFindsNothing(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .notEmpty, selected: true, reads: true)
            scene.type(sentence)
            try clickGear(scene)
            #expect(scene.host.document == scene.document, "\(sentence): before the read lands")
            scene.host.selectionReadsGiveUp()
            expectNothingWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func theGearLeavesTheSentenceWhenAnEmptyRangeIsTold(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .empty, selected: false)
            scene.type(sentence)
            try clickGear(scene)
            expectTheSentenceWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func withTheSelectedTextOffTheGearPutsNothingInWhenARangeIsTold(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .notEmpty, selected: true) { $0.useSelection = false }
            scene.type(sentence)
            try clickGear(scene)
            expectNothingWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentences)
    func withTheSelectedTextOffTheGearLeavesTheSentenceWhenAnEmptyRangeIsTold(_ sentence: String) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(.character, told: .empty, selected: false) { $0.useSelection = false }
            scene.type(sentence)
            try clickGear(scene)
            expectTheSentenceWentIn(scene, sentence)
        }
    }

    @Test(arguments: sentences, MagicKey.allCases)
    func inATerminalThatTellsNoRangeTheGearLeavesTheSentence(_ sentence: String, _ magicKey: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let scene = try scene(magicKey, told: .untold, selected: false, terminal: true)
            scene.type(sentence)
            try clickGear(scene)
            expectTheSentenceWentIn(scene, sentence)
        }
    }

    @Test(arguments: WaitingRow.allCases, ReadEnd.allCases)
    func theGearTakesTheWaitingRowsPlace(_ row: WaitingRow, _ end: ReadEnd) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                for sentence in Self.sentencesWithoutASpace {
                    let note = "\(sentence), \(magicKey)"
                    let scene = try scene(magicKey, told: end.told, selected: end.selected, reads: true)
                    scene.type(sentence)
                    row.start(scene.host)
                    try #require(scene.host.composer.selectionPending && scene.host.composer.parkedForSelection != nil, "\(note)")
                    try clickGear(scene)
                    #expect(scene.host.document == scene.document, "\(note): before the read lands")
                    #expect(end.told == .notEmpty || scene.host.settingsOpened.isEmpty, "\(note): the gear waits for the read")
                    end.land(scene.host)
                    expectNoRowRan(scene, note)
                    if end == .findsNothing { expectTheSentenceWentIn(scene, sentence) } else { expectNothingWentIn(scene, note) }
                }
            }
        }
    }

    @Test(arguments: WaitingRow.allCases, ReadEnd.allCases)
    func theGearDropsTheWaitingRowOfAShortWord(_ row: WaitingRow, _ end: ReadEnd) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                let scene = try scene(magicKey, told: end.told, selected: end.selected, reads: true)
                scene.type("hello")
                row.start(scene.host)
                try #require(scene.host.composer.selectionPending && scene.host.composer.parkedForSelection != nil, "\(magicKey)")
                try clickGear(scene)
                end.land(scene.host)
                expectNoRowRan(scene, "\(magicKey)")
                expectNothingWentIn(scene, "\(magicKey)")
            }
        }
    }

    private func sceneAfterAShapeCodeTap(_ typed: (before: String, after: String), _ magicKey: MagicKey, selected: Bool,
                                         _ note: String) throws -> Scene {
        let scene = try scene(magicKey, told: selected ? .notEmpty : .empty, selected: selected, reads: true, chinese: true) {
            $0.setOrder([Language.chinese, .english])
            $0.shapeCode = "moqi"
            $0.actionKey = .optionSpace
        }
        scene.type(typed.before)
        try #require(scene.host.composer.selectionPending && scene.host.composer.engineState.isComposing, "\(note)")
        scene.host.modifiers(ModifierChange(key: .modifier(.option, .right), modifiers: [.option, .rightOption], timestamp: 1))
        scene.host.modifiers(ModifierChange(key: .modifier(.option, .right), modifiers: [], timestamp: 1.1))
        try #require(scene.engine.keys.contains { $0.keycode == 0x60 }, "\(note): the tap typed no shape code")
        try #require(scene.host.composer.selectionPending, "\(note): the tap ended the read")
        scene.type(typed.after)
        try #require(scene.engine.rawInput.count > 8, "\(note): \(scene.engine.rawInput)")
        return scene
    }

    @Test(arguments: [("zhongguoren", ""), ("yu", "zhongguoren")], [true, false])
    func theGearAfterAShapeCodeTapKeepsToTheOpenRead(_ typed: (before: String, after: String), _ selected: Bool) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                let note = "\(typed), \(magicKey)"
                let scene = try sceneAfterAShapeCodeTap(typed, magicKey, selected: selected, note)
                try clickGear(scene)
                guard !selected else {
                    expectNothingWentIn(scene, "\(note), at once")
                    scene.host.answerFieldReads()
                    expectNothingWentIn(scene, "\(note), once read")
                    continue
                }
                #expect(scene.host.document == scene.document && scene.host.settingsOpened.isEmpty, "\(note): the gear waits for the read")
                let escaped = try sceneAfterAShapeCodeTap(typed, magicKey, selected: false, note)
                escaped.host.press(FakeHost.escape, with: escaped.told)
                for read in [scene, escaped] { read.host.answerFieldReads() }
                #expect(escaped.host.document != escaped.document, "\(note): Esc leaves what was typed")
                expectSettingsOpenedOnce(scene.host, document: escaped.host.document, "\(note), once read")
            }
        }
    }

    @Test(arguments: SecureWay.allCases, [letter, FakeHost.space, FakeHost.enter])
    func theWaitingGearPutsNothingInASecureField(_ way: SecureWay, _ key: KeyEvent) async throws {
        try await withInterfaceLanguage("en") {
            for magicKey in MagicKey.allCases {
                for (range, selected) in [(ToldRange.empty, false), (.empty, true), (.notEmpty, true)] {
                    for sentence in Self.sentencesWithoutASpace {
                        let note = "\(sentence), \(magicKey), told: \(range), selected: \(selected)"
                        let scene = try scene(magicKey, told: range, selected: selected, reads: true)
                        scene.type(sentence)
                        try clickGear(scene)
                        try #require(range == .notEmpty || scene.host.composer.selectionPending, "\(note)")
                        if way == .anotherField { scene.host.send(.focus(FieldInfo(app: Self.editor, secure: true))) }
                        var secure = scene.told
                        (secure.secure, secure.selectionFollows) = (true, false)
                        #expect(!scene.host.press(key, with: secure), "\(note): the key is the secure field's")
                        scene.host.answerFieldReads()
                        #expect(scene.host.document == scene.document, "\(note): \(scene.host.document)")
                        #expect(scene.host.selection == scene.selection, "\(note)")
                        #expect(scene.host.settingsOpened.count <= 1, "\(note): \(scene.host.settingsOpened)")
                        #expect(!scene.host.composer.isComposing && scene.host.composer.draft == "", "\(note)")
                    }
                }
            }
        }
    }
}
