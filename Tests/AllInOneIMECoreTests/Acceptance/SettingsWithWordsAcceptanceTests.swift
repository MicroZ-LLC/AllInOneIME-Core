import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct SettingsWithWordsAcceptanceTests {
    typealias Rows = SystemSettingsRowAcceptanceTests

    static let systemPath = "/System/Applications/System Settings.app"

    enum MagicKey: CaseIterable, Sendable {
        case at, tilde, optionSpace

        var symbol: String { self == .at ? "@" : "~" }
        var chord: KeyShortcut? {
            self == .optionSpace ? KeyShortcut(keyCode: VirtualKey.space, modifiers: .option, name: "⌥Space") : nil
        }
    }

    enum Words: CaseIterable, Sendable {
        case nothing, english, oneLetter, number, pinyinPicked, pinyinComposing, lettersComposing

        var typed: String {
            switch self {
            case .nothing: ""
            case .english: "we meet at noon"
            case .oneLetter: "x"
            case .number: "12"
            case .pinyinPicked: "nihao jintian "
            case .pinyinComposing: "nihao jintian"
            case .lettersComposing: "noon"
            }
        }

        var chinese: Bool { [.pinyinPicked, .pinyinComposing, .lettersComposing].contains(self) }
        var composing: Bool { self == .pinyinComposing || self == .lettersComposing }
        var namesInPinyin: [Bool] { chinese || self == .nothing ? [false, true] : [false] }
    }

    func host(_ key: MagicKey, chinese: Bool = false) -> FakeHost {
        let engine = FakeEngine()
        var config = Config.default
        config.uiLanguage = "en"
        config.inputLanguages = [.chinese, .english]
        config.commandTrigger = key.symbol
        config.magicChord = key.chord
        let settings = config
        var services = SessionServices(loadSettings: { settings })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        let host = FakeHost(services: services)
        host.document = "hello\n"
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    func open(_ key: MagicKey, in host: FakeHost) {
        guard let chord = key.chord else { return host.type(key.symbol) }
        host.press(KeyEvent(keyCode: chord.keyCode, characters: "\u{A0}", charactersIgnoringModifiers: " ", modifiers: chord.modifiers))
    }

    func tapShift(_ host: FakeHost) {
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
    }

    func hostWith(_ name: String, _ words: Words, _ key: MagicKey, nameInPinyin: Bool = false) throws -> FakeHost {
        let host = host(key, chinese: nameInPinyin)
        open(key, in: host)
        host.type(name)
        try #require(host.composer.engineState.isComposing == nameInPinyin, "\(key) \(words)")
        host.press(FakeHost.space)
        if words.chinese, !nameInPinyin { tapShift(host) }
        host.type(words.typed)
        try #require(host.composer.draftCommand?.name == name && host.panel != nil, "\(key) \(words): \(host.composer.draft)")
        try #require(host.composer.engineState.isComposing == words.composing, "\(key) \(words)")
        if words == .pinyinPicked { try #require(host.composer.draft.hasSuffix(" 你好今天"), "\(key): \(host.composer.draft)") }
        return host
    }

    func run(_ host: FakeHost, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        if host.composer.engineState.isComposing {
            host.press(FakeHost.enter)
            #expect(!host.composer.engineState.isComposing && host.opened.isEmpty && host.settingsOpened.isEmpty,
                    "\(note), the letters go in: \(host.composer.draft)", sourceLocation: sourceLocation)
        }
        host.press(FakeHost.enter)
    }

    func expectOpened(_ host: FakeHost, system: [String] = [], ours: [SettingsPlace?] = [], _ note: String,
                      sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.opened == system, "\(note): \(host.opened)", sourceLocation: sourceLocation)
        #expect(host.settingsOpened == ours, "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        Rows().expectNothingLeft(host, document: "hello\n", note, sourceLocation: sourceLocation)
    }

    @Test(arguments: MagicKey.allCases, Words.allCases)
    func settingsWithWordsBehindItOpensSystemSettings(key: MagicKey, words: Words) async throws {
        try await withInterfaceLanguage("en") {
            for nameInPinyin in words.namesInPinyin {
                let note = "\(key) \(words), name in pinyin mode \(nameInPinyin)"
                let host = try hostWith("settings", words, key, nameInPinyin: nameInPinyin)
                #expect(host.document == "hello\n" && host.opened.isEmpty && host.settingsOpened.isEmpty, "\(note): \(host.document)")
                run(host, note)
                expectOpened(host, system: [Self.systemPath], note)
            }
        }
    }

    @Test(arguments: MagicKey.allCases, Words.allCases)
    func statsWithWordsBehindItOpensTheWeeksNumbers(key: MagicKey, words: Words) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostWith("stats", words, key)
            run(host, "\(key) \(words)")
            expectOpened(host, ours: [.weekStats], "\(key) \(words)")
        }
    }

    @Test(arguments: MagicKey.allCases, [Words.pinyinComposing, .lettersComposing])
    func commandReturnOpensThemWithThePinyinStillComposed(key: MagicKey, words: Words) async throws {
        try await withInterfaceLanguage("en") {
            let settings = try hostWith("settings", words, key), stats = try hostWith("stats", words, key)
            for host in [settings, stats] { host.press(SelectionReadRig.commandReturn) }
            expectOpened(settings, system: [Self.systemPath], "\(key) \(words)")
            expectOpened(stats, ours: [.weekStats], "\(key) \(words)")
        }
    }

    @Test(arguments: MagicKey.allCases, [false, true])
    func theSecondRowAndTheGearOpenOurSettings(key: MagicKey, chinese: Bool) async throws {
        try await withInterfaceLanguage("en") {
            let note = "\(key), chinese \(chinese)"
            func listed() -> FakeHost {
                let host = host(key, chinese: chinese)
                open(key, in: host)
                host.type("settings")
                return host
            }
            let first = listed()
            first.press(FakeHost.enter)
            expectOpened(first, system: [Self.systemPath], note)

            let second = listed()
            try #require(second.panel?.rows.dropFirst().first?.text == "AllInOneIME Settings", "\(note)")
            second.press(FakeHost.down)
            second.press(FakeHost.enter)
            expectOpened(second, ours: [nil], note)

            let gear = listed()
            try #require(gear.panel?.showsSettings == true, "\(note)")
            gear.send(.openSettings)
            expectOpened(gear, ours: [nil], note)
        }
    }

    @Test(arguments: MagicKey.allCases, Words.allCases)
    func onAPCItOpensTheSystemsSettingsAndStatsTheWeeksNumbers(key: MagicKey, words: Words) async throws {
        try await withInterfaceLanguage("en") {
            try Rows.onPC {
                for nameInPinyin in words.namesInPinyin {
                    let settings = try hostWith("settings", words, key, nameInPinyin: nameInPinyin)
                    run(settings, "\(key) \(words)")
                    expectOpened(settings, system: ["ms-settings:"], "\(key) \(words), name in pinyin mode \(nameInPinyin)")
                }

                let stats = try hostWith("stats", words, key)
                run(stats, "\(key) \(words)")
                expectOpened(stats, ours: [.weekStats], "\(key) \(words)")
            }
        }
    }

    @Test(arguments: MagicKey.allCases)
    func inPinyinModeTheSpaceBehindSettingsWaitsForWords(key: MagicKey) async throws {
        try await withInterfaceLanguage("en") {
            let host = try hostWith("settings", .nothing, key, nameInPinyin: true)
            #expect(host.composer.draft == key.symbol + "settings ", "\(key): \(host.composer.draft)")
            #expect(host.opened.isEmpty && host.settingsOpened.isEmpty, "\(key): \(host.opened) \(host.settingsOpened)")
            host.type("nihao ")
            #expect(host.composer.draft == key.symbol + "settings 你好", "\(key): \(host.composer.draft)")
            #expect(host.document == "hello\n", "\(key): \(host.document)")
        }
    }

    @Test(arguments: MagicKey.allCases)
    func inPinyinModeTheSpaceBehindStatsOpensTheWeeksNumbers(key: MagicKey) async {
        await withInterfaceLanguage("en") {
            let host = host(key, chinese: true)
            open(key, in: host)
            host.type("stats ")
            expectOpened(host, ours: [.weekStats], "\(key)")
        }
    }

    enum Leaving: CaseIterable, Sendable {
        case escape, escapeTwice, blur, blurAndBack
    }

    struct Left: Equatable {
        var document: String
        var draft: String
        var preedit: String
        var composing: Bool
        var panel: Bool
        var kept: Bool
    }

    func leave(_ host: FakeHost, _ leaving: Leaving, name: String) -> Left {
        switch leaving {
        case .escape: host.press(FakeHost.escape)
        case .escapeTwice: for _ in 0..<2 where host.composer.isComposing { host.press(FakeHost.escape) }
        case .blur: host.send(.blur)
        case .blurAndBack:
            host.send(.blur)
            host.focus()
        }
        func plain(_ text: String) -> String { text.replacingOccurrences(of: name, with: "NAME") }
        return Left(document: plain(host.document), draft: plain(host.composer.draft), preedit: plain(host.preedit),
                    composing: host.composer.isComposing, panel: host.panel != nil, kept: host.session.keepsDraft)
    }

    @Test(arguments: [Words.nothing, .pinyinPicked, .pinyinComposing], Leaving.allCases)
    func itIsLeftAsAnyOtherHalfTypedCommand(words: Words, leaving: Leaving) async throws {
        try await withInterfaceLanguage("en") {
            for key in MagicKey.allCases {
                let note = "\(key) \(words) \(leaving)"
                let other = try hostWith("translate", words, key, nameInPinyin: true)
                let host = try hostWith("settings", words, key, nameInPinyin: true)
                let wanted = leave(other, leaving, name: "translate"), left = leave(host, leaving, name: "settings")
                #expect(left == wanted, "\(note): \(left), wanted \(wanted)")
                #expect(host.document == "hello\n", "\(note): \(host.document)")
                #expect(host.opened.isEmpty && host.settingsOpened.isEmpty, "\(note): \(host.opened) \(host.settingsOpened)")
                guard leaving == .blurAndBack else { continue }
                #expect(host.composer.draftCommand == .settings, "\(note): \(host.composer.draft)")
                run(host, note)
                expectOpened(host, system: [Self.systemPath], note)
            }
        }
    }
}
