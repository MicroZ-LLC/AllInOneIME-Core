import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct OneMagicKeyAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Base = TriggerPunctuationAcceptanceTests

    final class Desk {
        let settings: Locked<Config>
        let host: FakeHost

        init(_ config: Config) {
            let settings = Locked<Config>(initialState: config)
            var services = SessionServices(loadSettings: { settings.withLock { $0 } })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            self.settings = settings
            host = FakeHost(services: services)
            host.appTypesKeys = true
            host.focus()
        }

        func change(_ edit: (inout Config) -> Void) {
            settings.withLock { edit(&$0) }
            host.document = ""
        }
    }

    static func config(trigger: String = "~", chord: KeyShortcut? = nil) -> Config {
        var config = Config.default
        config.uiLanguage = "en"
        config.autocomplete = false
        config.commandTrigger = trigger
        config.magicChord = chord
        config.setOrder([Language.chinese, .english])
        config.defaultInput = .english
        return config
    }

    static func expectOpens(_ key: KeyEvent, _ desk: Desk, draft: String, _ step: String) {
        desk.host.press(key)
        #expect(desk.host.document.isEmpty && desk.host.composer.draft == draft && desk.host.panel?.rows.isEmpty == false,
                "\(step): document \(desk.host.document.debugDescription), draft \(desk.host.composer.draft.debugDescription)")
        desk.host.press(FakeHost.escape)
        desk.host.document = ""
        #expect(desk.host.composer.draft.isEmpty && !desk.host.composer.isComposing, "\(step): Esc closes the list")
    }

    static func expectTypes(_ text: String, _ key: KeyEvent, _ desk: Desk, _ step: String) {
        desk.host.press(key)
        #expect(desk.host.document == text && desk.host.composer.draft.isEmpty && (desk.host.panel?.rows ?? []).isEmpty,
                "\(step): document \(desk.host.document.debugDescription), draft \(desk.host.composer.draft.debugDescription)")
        desk.host.document = ""
    }

    @Test func eachChangeOfTheMagicKeyLeavesExactlyOneThatOpens() async {
        await Chord.inEnglish {
            let desk = Desk(Self.config())
            Self.expectOpens(Base.key("~"), desk, draft: "~", "the character")
            Self.expectTypes("\u{00A0}", Chord.chordKey, desk, "no combination yet")

            desk.change { $0.magicChord = Chord.chord }
            Self.expectTypes("~", Base.key("~"), desk, "the combination replaced the character")
            Self.expectOpens(Chord.chordKey, desk, draft: "~", "the combination")

            desk.change { $0.chooseCommandTrigger("#") }
            Self.expectOpens(Base.key("#"), desk, draft: "#", "the chosen character")
            Self.expectTypes("\u{00A0}", Chord.chordKey, desk, "the combination is gone")
            Self.expectTypes("~", Base.key("~"), desk, "the character before is text")

            desk.change { $0.magicChord = Chord.chord }
            Self.expectTypes("#", Base.key("#"), desk, "a combination again")

            desk.change { $0.magicChord = nil }
            Self.expectOpens(Base.key("#"), desk, draft: "#", "the last character came back")
            Self.expectTypes("\u{00A0}", Chord.chordKey, desk, "no combination again")
        }
    }

    @Test func withACombinationACommandWrittenWithTheCharacterIsPlainText() async {
        await Chord.inEnglish {
            let desk = Desk(Self.config(trigger: "@", chord: Chord.chord))
            desk.host.type("@improve rough words")
            #expect(desk.host.document == "@improve rough words" && desk.host.composer.draft.isEmpty,
                    "document \(desk.host.document.debugDescription), draft \(desk.host.composer.draft.debugDescription)")
            desk.host.press(FakeHost.enter)
            #expect(desk.host.composer.phase == .idle && desk.host.composer.draft.isEmpty, "\(desk.host.composer.phase)")
        }
    }

    @Test func withACombinationACommandOpenedByItStillRuns() async {
        await Chord.inEnglish {
            let desk = Desk(Self.config(trigger: "@", chord: Chord.chord))
            desk.host.press(Chord.chordKey)
            desk.host.type("improve rough words")
            #expect(desk.host.composer.isCommandDraft && desk.host.composer.phase == .drafting, "\(desk.host.composer.phase)")
            desk.host.press(FakeHost.enter)
            #expect(desk.host.composer.phase != .drafting && desk.host.composer.phase != .idle, "\(desk.host.composer.phase)")
        }
    }

    @Test func inCodeInputTheCharacterIsTextWithACombination() async throws {
        try await Chord.inEnglish {
            for chord in [Chord.chord, nil] {
                let world = SuggestionsWorld(input: .chinese)
                world.addCode("python", packs: [try CodeInputTests.shipped("python")])
                world.config.commandTrigger = "~"
                world.config.magicChord = chord
                let field = world.codeField()
                #expect(field.host.composer.input == .code)
                field.press(Base.key("~"))
                if chord == nil {
                    #expect(field.document.isEmpty && field.host.composer.draft == "~", "\(field.document.debugDescription)")
                } else {
                    #expect(field.document == "~" && field.host.composer.draft.isEmpty,
                            "document \(field.document.debugDescription), draft \(field.host.composer.draft.debugDescription)")
                }
            }
        }
    }

    @Test func undoingAnAppliedSymbolRestoresTheCombinationInTheFile() throws {
        let folder = TestScratch.temporary("one-magic-key-undo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        for symbol in ["#", "~"] {
            try Self.config(chord: Chord.chord).write(to: url)
            let applied = try AIConfig.applying([.commandTrigger(symbol)], at: url)
            let changed = try Config.load(from: url)
            #expect(changed.commandTrigger == symbol && changed.magicChord == nil && changed.commandTriggerOn, "\(symbol)")
            let report = try #require(try AIConfig.undoing(applied, at: url))
            let restored = try Config.load(from: url)
            #expect(report.undone == 1 && report.skipped.isEmpty, "\(symbol): \(report)")
            #expect(restored.magicChord == Chord.chord && restored.commandTrigger == "~" && !restored.commandTriggerOn, "\(symbol)")
        }
    }

    static func saveHashSource(chord: KeyShortcut?) throws -> (result: Result<SettingsActionOutcome, SettingsProblem>, saved: [String]) {
        let folder = TestScratch.temporary("one-magic-key-source-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        try config(trigger: "#", chord: chord).write(to: url)
        let store = SettingsStore(configURL: url)
        let service = SettingsService(store: store, platform: .mac, library: PluginLibrary(directory: folder.appendingPathComponent("plugins")),
                                      secrets: .inMemory())
        let source = CustomCommand(name: "jira", type: .suggestions, argv: ["/bin/echo"], prefix: "#J")
        let value = try JSONDecoder().decode(AIConfig.JSONValue.self, from: JSONEncoder().encode(source))
        let result = service.performNow(SettingsAction(field: "commands.custom", name: SettingsAction.save, value: value))
        return (result, store.config.customCommands.map(\.name))
    }

    @Test func aSuggestionSourceStartingWithTheCharacterCanBeSavedWithACombination() async throws {
        try await Chord.inEnglish {
            let character = try Self.saveHashSource(chord: nil)
            #expect(character.saved.isEmpty, "the premise: while the character is the magic key it's refused")
            let combination = try Self.saveHashSource(chord: Chord.chord)
            #expect(combination.saved == ["jira"], "\(combination.result)")
        }
    }
}

@Suite(.serialized)
struct OneMagicKeyICloudAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func at(_ minutes: Double) -> Date { SyncRig.t0.addingTimeInterval(minutes * 60) }

    @Test func theCombinationStaysOnItsMacAndTheCharacterTravels() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        a.sync(at: Self.at(0))
        b.sync(at: Self.at(1))
        try a.edit(at: Self.at(2)) { $0.magicChord = Self.optionSpace }
        #expect(a.sync(at: Self.at(3)).uploaded.isEmpty, "a combination isn't uploaded")
        #expect(b.sync(at: Self.at(4)).applied.isEmpty)
        #expect(try b.config().magicChord == nil && b.config().commandTriggerOn)

        try b.edit(at: Self.at(5)) { $0.chooseCommandTrigger("#") }
        #expect(b.sync(at: Self.at(6)).uploaded == ["commandTrigger"])
        #expect(a.sync(at: Self.at(7)).applied == ["commandTrigger"])
        let kept = try a.config()
        #expect(kept.magicChord == Self.optionSpace && !kept.commandTriggerOn && kept.commandTrigger == "#",
                "another Mac's character doesn't remove this Mac's combination")
        try a.edit(at: Self.at(8)) { $0.magicChord = nil }
        #expect(try a.config().commandTrigger == "#" && a.config().commandTriggerOn)
        #expect(a.sync(at: Self.at(9)).uploaded.isEmpty)
        let remote = try rig.settingsJSON()
        #expect(remote["magicChord"] == nil && remote["commandTriggerOn"] == nil, "\(remote.keys.sorted())")
    }

    @Test func choosingACharacterOverACombinationIsUploadedAsTheCharacter() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        try a.edit(at: Self.at(0)) { $0.magicChord = Self.optionSpace }
        a.sync(at: Self.at(1))
        b.sync(at: Self.at(2))
        try a.edit(at: Self.at(3)) { $0.chooseCommandTrigger("~") }
        #expect(a.sync(at: Self.at(4)).uploaded == ["commandTrigger"])
        #expect(b.sync(at: Self.at(5)).applied == ["commandTrigger"])
        #expect(try b.config().commandTrigger == "~" && b.config().magicChord == nil)
    }

    @Test func aCombinationFoundInICloudIsNotTaken() throws {
        let rig = try SyncRig()
        let a = try rig.mac("A"), b = try rig.mac("B")
        try a.edit(at: Self.at(0)) { $0.commandTrigger = "~" }
        a.sync(at: Self.at(1))
        var remote = try rig.settingsJSON()
        var entry = try #require(remote["commandTrigger"] as? [String: Any])
        entry["value"] = ["keyCode": 49, "usage": 44, "modifiers": 4, "name": "⌥Space"] as [String: Any]
        remote["magicChord"] = entry
        entry["value"] = false
        remote["commandTriggerOn"] = entry
        try JSONSerialization.data(withJSONObject: remote).write(to: rig.folder.url.appendingPathComponent(ICloudSync.settingsFile))
        let report = b.sync(at: Self.at(2))
        #expect(!report.applied.contains("magicChord") && !report.applied.contains("commandTriggerOn"), "\(report.applied)")
        let config = try b.config()
        #expect(config.magicChord == nil && config.commandTriggerOn && config.commandTrigger == "~")
    }
}
