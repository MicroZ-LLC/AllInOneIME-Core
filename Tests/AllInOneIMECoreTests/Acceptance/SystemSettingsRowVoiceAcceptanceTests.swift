import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SystemSettingsRowVoiceAcceptanceTests {
    typealias Rows = SystemSettingsRowAcceptanceTests

    final class World: @unchecked Sendable {
        var now: TimeInterval = 100
        var held: Modifiers = []
        var saved: [CommandUsage] = []
    }

    enum VoiceStart: CaseIterable {
        case held, handsFree
    }

    struct Rig {
        let world = World()
        let host: FakeHost
        let rows = Rows()

        init(usage: CommandUsage = CommandUsage(), chinese: Bool = false) {
            let engine = FakeEngine(), world = world
            var config = Config.default
            config.uiLanguage = "en"
            config.voiceInput = true
            let settings = config
            var services = SessionServices(loadSettings: { settings })
            services.levelOne = { .engine(engine) }
            services.programInstalled = { _ in true }
            services.voiceSupported = { true }
            services.fnKeyAction = { .nothing }
            services.instantResults = { _, _ in [] }
            services.loadCommandUsage = { world.saved.last ?? usage }
            services.saveCommandUsage = { world.saved.append($0) }
            services.isVoiceKeyHeld = { !world.held.isEmpty }
            services.uptime = { world.now }
            host = FakeHost(services: services)
            host.app = Rows.editor
            host.document = "hello\n"
            host.focus()
            host.composer.setInputMode(chinese ? .chinese : .english)
        }

        var starts: Int { host.platformActions.filter { if case .startVoice = $0 { true } else { false } }.count }

        func change(_ key: Key, _ modifiers: Modifiers) {
            world.held = modifiers
            host.modifiers(ModifierChange(key: key, modifiers: modifiers, timestamp: world.now))
        }

        func wait(_ seconds: TimeInterval) {
            world.now += seconds
            host.fireTimers { (host.timerDelays[$0] ?? 0) <= seconds }
        }

        func startVoice(_ start: VoiceStart) {
            change(.function, .function)
            switch start {
            case .held:
                wait(1)
            case .handsFree:
                wait(0.02)
                change(.modifier(.control, .left), [.function, .control, .leftControl])
                wait(0.15)
                change(.function, [.control, .leftControl])
                wait(0.02)
                change(.modifier(.control, .left), [])
            }
        }

        func releaseVoiceKey() {
            guard !world.held.isEmpty else { return }
            change(.function, [])
        }

        func highlightSystemSettings(sourceLocation: SourceLocation = #_sourceLocation) throws {
            let row = try #require(host.composer.oneAtRows.firstIndex(where: rows.isSystemSettings), sourceLocation: sourceLocation)
            highlight(row)
            #expect(host.composer.oneAtHighlighted == row, sourceLocation: sourceLocation)
        }

        func highlight(_ row: Int) {
            while host.composer.oneAtHighlighted < row { host.press(FakeHost.down) }
        }

        func expectOnlySystemSettingsOpened(_ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            rows.expectOnlySystemSettingsOpened(host, note, sourceLocation: sourceLocation)
            #expect(host.platformActions.isEmpty, "\(note): \(host.platformActions)", sourceLocation: sourceLocation)
            #expect(host.composer.voice == .off && !host.composer.listensHandsFree, "\(note): \(host.composer.voice)",
                    sourceLocation: sourceLocation)
        }
    }

    static func usedCommands(_ effects: [Composer.Effect]) -> [String] {
        effects.compactMap { if case let .commandUsed(name) = $0 { name } else { nil } }
    }

    @Test(arguments: VoiceStart.allCases)
    func theVoiceKeyOnTheBareListsRowOpensSystemSettings(_ start: VoiceStart) async throws {
        try await withInterfaceLanguage("en") {
            for chinese in [false, true] {
                for usage in [CommandUsage(), Rows.usage("settings"), Rows.usage("note", "stats")] {
                    let rig = Rig(usage: usage, chinese: chinese)
                    rig.host.type("@")
                    try rig.highlightSystemSettings()
                    rig.startVoice(start)
                    rig.expectOnlySystemSettingsOpened("\(start), chinese \(chinese)")
                    rig.wait(1)
                    rig.releaseVoiceKey()
                    rig.expectOnlySystemSettingsOpened("\(start), chinese \(chinese), released")
                }
            }
        }
    }

    @Test(arguments: VoiceStart.allCases, ["set", "sett", "SET"])
    func theVoiceKeyAfterTheTypedWordOpensSystemSettings(_ start: VoiceStart, _ typed: String) async {
        await withInterfaceLanguage("en") {
            for chinese in [false, true] {
                let rig = Rig(chinese: chinese)
                rig.host.type("@" + typed)
                #expect(rig.rows.isSystemSettings(rig.host.composer.oneAtRows.first))
                rig.startVoice(start)
                rig.expectOnlySystemSettingsOpened("\(typed), \(start), chinese \(chinese)")
                rig.releaseVoiceKey()
                rig.expectOnlySystemSettingsOpened("\(typed), \(start), chinese \(chinese), released")
            }
        }
    }

    @Test func theVoiceKeysEffectsAreThoseOfEnter() async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["", "set"] {
                let entered = Rig(), spoken = Rig()
                for rig in [entered, spoken] {
                    rig.host.type("@" + typed)
                    try rig.highlightSystemSettings()
                }
                let expected = entered.host.composer.handleKeyDown(FakeHost.enter).effects
                let effects = spoken.host.composer.startVoice()
                #expect(effects == expected, "\(typed): \(effects)")
                #expect(effects.contains(.hidePanel), "\(typed): \(effects)")
                #expect(Self.usedCommands(effects) == [typed.isEmpty ? "settings" : "open"], "\(typed): \(effects)")
            }
        }
    }

    @Test(arguments: VoiceStart.allCases)
    func voiceInputStillStartsAfterTheRowWasTaken(_ start: VoiceStart) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@")
            try rig.highlightSystemSettings()
            rig.startVoice(start)
            rig.releaseVoiceKey()
            #expect(rig.starts == 0)
            rig.wait(1)
            rig.startVoice(.held)
            #expect(rig.starts == 1 && rig.host.composer.voice.isListening, "\(rig.host.platformActions)")
            rig.wait(1)
            rig.releaseVoiceKey()
            #expect(!rig.host.composer.voice.isListening, "\(rig.host.composer.voice)")
        }
    }

    @Test(arguments: VoiceStart.allCases, ["improve", "translate", "question", "note", "reminder"])
    func theVoiceKeyOnAnotherCommandDictatesIntoIt(_ start: VoiceStart, _ name: String) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@")
            let command = try #require(rig.host.composer.commands.first { $0.name == name })
            rig.highlight(try #require(rig.host.composer.oneAtRows.firstIndex(of: .command(command))))
            rig.startVoice(start)
            #expect(rig.starts == 1 && rig.host.composer.voice.isListening, "\(name): \(rig.host.platformActions)")
            #expect(rig.host.composer.draft == "@\(name) " && rig.host.panel != nil, "\(name): \(rig.host.composer.draft)")
            #expect(rig.host.opened.isEmpty && rig.host.settingsOpened.isEmpty, "\(name): \(rig.host.opened)")
        }
    }

    @Test(arguments: VoiceStart.allCases)
    func theVoiceKeyOnOurSettingsBelowTheRowStillOpensOursAndListens(_ start: VoiceStart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@set")
            rig.highlight(1)
            #expect(rig.host.composer.oneAtRows[1] == .command(.settings))
            rig.startVoice(start)
            #expect(rig.host.settingsOpened == [nil] && rig.host.opened.isEmpty, "\(rig.host.opened)")
            #expect(rig.starts == 1 && rig.host.composer.voice.isListening, "\(rig.host.platformActions)")
        }
    }

    @Test(arguments: Rows.Way.allCases)
    func takingTheBareListsRowCountsAsSettingsAndRaisesIt(_ way: Rows.Way) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@")
            let row = try #require(rig.host.composer.oneAtRows.firstIndex(where: rig.rows.isSystemSettings))
            #expect(row > 0)
            rig.rows.take(row, way, in: rig.host)
            try expectSettingsCountedAndFirst(rig, "\(way)")
        }
    }

    @Test(arguments: VoiceStart.allCases)
    func takingTheBareListsRowWithTheVoiceKeyCountsAsSettingsToo(_ start: VoiceStart) async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@")
            try rig.highlightSystemSettings()
            rig.startVoice(start)
            rig.releaseVoiceKey()
            try expectSettingsCountedAndFirst(rig, "\(start)")
        }
    }

    func expectSettingsCountedAndFirst(_ rig: Rig, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(rig.world.saved.count == 1, "\(note)", sourceLocation: sourceLocation)
        let saved = try #require(rig.world.saved.last, sourceLocation: sourceLocation)
        #expect(Set(saved.entries.keys) == ["settings"], "\(note): \(saved.entries.keys)", sourceLocation: sourceLocation)
        #expect(saved.score("settings", in: Rows.editor) > 0, "\(note)", sourceLocation: sourceLocation)
        rig.host.type("@")
        #expect(rig.rows.isSystemSettings(rig.host.composer.oneAtRows.first), "\(note): \(rig.host.composer.oneAtRows.map(\.id))",
                sourceLocation: sourceLocation)
    }

    @Test func theRowRisesOnlyAsFarAsItsUseGoes() async throws {
        try await withInterfaceLanguage("en") {
            let rig = Rig(usage: Rows.usage("note"))
            rig.host.type("@")
            try rig.highlightSystemSettings()
            rig.host.press(FakeHost.enter)
            rig.host.type("@")
            let rows = rig.host.composer.oneAtRows
            #expect(rows.first == .command(.note) && rig.rows.isSystemSettings(rows.dropFirst().first), "\(rows.map(\.id))")
        }
    }

    @Test(arguments: Rows.Way.allCases)
    func takingTheRowAfterTypedTextCountsAsOpen(_ way: Rows.Way) async {
        await withInterfaceLanguage("en") {
            let rig = Rig()
            rig.host.type("@set")
            rig.rows.take(0, way, in: rig.host)
            #expect(rig.world.saved.map { Set($0.entries.keys) } == [["open"]], "\(way): \(rig.world.saved)")
        }
    }
}
