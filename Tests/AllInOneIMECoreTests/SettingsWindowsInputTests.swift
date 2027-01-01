import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsMagicChordTests {
    func chord(_ rig: SettingsRig, _ id: String) throws -> KeyShortcut? {
        #expect(rig.set("magicChord", .string(id)) == nil, "\(id)")
        #expect(rig.field("magicChord")?.value == .string(id))
        return try rig.config().magicChord
    }

    @Test func theCombinationIsChosenFromAListOnWindows() throws {
        let rig = try SettingsRig()
        let offered = rig.offered("magicChord")
        #expect(offered.first == "off" && offered.count > 1 && Set(offered).count == offered.count)
        #expect(rig.field("magicChord")?.kind == .choice && rig.field("magicChord")?.value == .string("off"))
        let chords = try offered.dropFirst().map { try #require(try chord(rig, $0), "\($0)") }
        #expect(Set(chords).count == chords.count && chords.contains { MagicChord.isRecommended($0) })
        #expect(try chord(rig, "off") == nil)
        #expect(rig.set("magicChord", .string("no such keys"))?.code == .badValue)
    }

    @Test func theMacsDocumentHasNoCombination() throws {
        let rig = try SettingsRig(platform: .mac)
        #expect(!rig.ids.contains("magicChord"))
        #expect(rig.set("magicChord", .string("off"))?.code == .unknownField)
    }

    @Test func anotherCombinationInUseStaysInTheList() throws {
        let own = KeyShortcut(usage: 0x3F, modifiers: .control, name: "⌃F6")
        let rig = try SettingsRig(#""magicChord": "# + String(decoding: JSONEncoder().encode(own), as: UTF8.self))
        let before = rig.offered("magicChord")
        let id = try #require(rig.field("magicChord")?.value?.string)
        #expect(id != "off" && before.contains(id))
        #expect(try chord(rig, id) == own)
        #expect(try chord(rig, "off") == nil)
        #expect(rig.offered("magicChord") == before.filter { $0 != id })
    }

    @Test func aCombinationThatIsTheActionKeyIsRefused() throws {
        let free = try SettingsRig(), taken = try SettingsRig(#""actionKey": "optionSpace""#)
        var refused: [KeyShortcut] = []
        for id in free.offered("magicChord").dropFirst() {
            let wanted = try #require(try chord(free, id))
            guard let problem = taken.set("magicChord", .string(id)) else { continue }
            #expect(problem.code == .badValue && problem.field == "magicChord" && !problem.message.isEmpty)
            refused.append(wanted)
        }
        #expect(refused.count == 1 && refused.allSatisfy { MagicChord.isRecommended($0) })
        #expect(try !MagicChord.isRecommended(taken.config().magicChord))
    }
}

@Suite(MemorySecrets())
struct SettingsNotesFolderTests {
    static let kept = TestScratch.temporary("settings-notes-kept", isDirectory: true)
    static let notion = NotionTarget(id: "01234567-89ab-cdef-0123-456789abcdef", kind: .page, title: "Journal")

    static let replaced = [NoteSettings(), NoteSettings(destination: .folder), NoteSettings(destination: .folder, folder: " ")]
    static let untouched = [NoteSettings(destination: .folder, folder: "D:/Vault"), NoteSettings(destination: .notion, notion: notion),
                            NoteSettings(destination: .notion, folder: "D:/Vault", notion: notion)]

    func rig(_ notes: NoteSettings, platform: SettingsPlatform = .windows) throws -> SettingsRig {
        let rig = try SettingsRig(#""notes": "# + String(decoding: JSONEncoder().encode(notes), as: UTF8.self), platform: platform)
        if platform == .windows { rig.service.notesFolder = Self.kept }
        return rig
    }

    @Test(arguments: replaced)
    func withoutNotesTheEnginesFolderIsShown(notes: NoteSettings) throws {
        let shown = notes.withoutNotesApp(keptIn: Self.kept)
        #expect(shown.destination == .folder && shown.folder == Self.kept.path && shown.notion == notes.notion)
        let rig = try rig(notes)
        #expect(rig.field("notes.destination")?.value == .string("folder"))
        #expect(rig.field("notes.folder")?.value == .string(CorePaths.windowsWritten(Self.kept.path)))
        #expect(rig.offered("notes.destination") == ["notion", "folder"])
    }

    @Test(arguments: untouched)
    func anotherFolderOrNotionStays(notes: NoteSettings) throws {
        #expect(notes.withoutNotesApp(keptIn: Self.kept) == notes)
        let rig = try rig(notes)
        #expect(rig.field("notes.destination")?.value == .string(notes.destination.rawValue))
        #expect(rig.field("notes.folder")?.value == notes.folder.map { .string(CorePaths.windowsWritten($0)) })
        #expect(try rig.config().notes == notes)
    }

    @Test func theFolderNeedsNoChoosingWhenTheEngineHasOne() throws {
        let rig = try rig(NoteSettings(destination: .notion, notion: Self.notion))
        #expect(rig.set("notes.destination", .string("folder")) == nil)
        #expect(try rig.config().notes == NoteSettings(destination: .folder, folder: Self.kept.path, notion: Self.notion))
        #expect(rig.set("notes.folder", .string(#"E:\Notes"#)) == nil)
        #expect(try rig.config().notes.folder == #"E:\Notes"# && rig.field("notes.destination")?.value == .string("folder"))
    }

    @Test(arguments: [SettingsPlatform.mac, .windows])
    func withoutAnEnginesFolderTheDocumentSaysNotes(platform: SettingsPlatform) throws {
        let rig = try SettingsRig(platform: platform)
        #expect(rig.field("notes.destination")?.value == .string("notes"))
        #expect(rig.offered("notes.destination").contains("notes") == (platform == .mac))
        #expect(rig.ids.contains("notes.folder") == (platform == .windows))
        #expect(rig.set("notes.destination", .string("folder"))?.code == .badValue)
        #expect(try rig.config().notes == NoteSettings())
    }
}

@Suite(MemorySecrets())
struct SettingsWindowsInputTests {
    typealias Pack = LanguagePackSettings.State

    func rig(_ languages: String, _ state: Pack, install: @escaping @Sendable () async -> String? = { nil }) throws -> SettingsRig {
        let rig = try SettingsRig(#""inputLanguages": "# + languages)
        rig.service.chinesePack = LanguagePackSettings(state: { state }, install: install)
        return rig
    }

    @Test(arguments: [(Pack.missing, ""), (.downloading(0.42), "42%"), (.failed("No connection"), "No connection")])
    func chineseWithoutItsDictionaryOffersIt(state: Pack, status: String) throws {
        let button = try #require(try rig(#"["en", "zh"]"#, state).field("chinesePack"))
        #expect(button.kind == .button && button.actions == ["install"])
        #expect(status.isEmpty || button.status?.contains(status) == true, "\(button.status ?? "none")")
    }

    @Test func noDictionaryIsOfferedOnceInstalledOrWithoutChinese() throws {
        #expect(try !rig(#"["en", "zh"]"#, .installed).ids.contains("chinesePack"))
        #expect(try !rig(#"["en"]"#, .missing).ids.contains("chinesePack"))
        #expect(try !SettingsRig(#""inputLanguages": ["en", "zh"]"#).ids.contains("chinesePack"))
    }

    @Test(arguments: [nil, "The server is busy"])
    func installingTheDictionaryIsTheEngines(failure: String?) async throws {
        let asked = Locked(initialState: 0)
        let rig = try rig(#"["zh"]"#, .missing) {
            asked.withLock { $0 += 1 }
            return failure
        }
        let problem = await rig.perform("chinesePack", "install")
        #expect(problem == failure.map { SettingsProblem(.failed, field: "chinesePack", message: $0) })
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func theLettersRememberedAreForgottenAtOnce() async throws {
        let store = LettersAsTypedTests.store()
        let rig = try SettingsRig(#""inputLanguages": ["en", "zh"], "uiLanguage": "en""#)
        rig.service.lettersAsTyped = LettersAsTypedSettings(store)
        #expect(!rig.ids.contains("lettersAsTyped"))
        store.typedAsLetters("xswl")
        store.typedAsLetters("wsm")
        let row = try #require(rig.field("lettersAsTyped"))
        #expect(row.kind == .button && row.actions == ["remove"] && row.label.contains("2"), "\(row.label)")
        #expect(await rig.perform("lettersAsTyped", "remove") == nil)
        #expect(store.lettersAsTypedCount == 0 && !rig.ids.contains("lettersAsTyped"))
    }

    @Test func theWeekCountedIsForgottenWhereWhatIsLearnedIs() async throws {
        let rig = try SettingsRig(), counted = Locked(initialState: true)
        var letters = LettersAsTypedSettings(LettersAsTypedTests.store())
        letters.countsWeek = { counted.withLock { $0 } }
        letters.forgetWeek = { counted.withLock { $0 = false } }
        rig.service.lettersAsTyped = letters
        #expect(rig.field("learnedHabit.week")?.actions == ["remove"])
        #expect(await rig.perform("learnedHabit.week", "remove") == nil)
        #expect(!rig.ids.contains("learnedHabit.week"))
    }

    @Test(arguments: [SettingsPlatform.windows, .mac])
    func windowsHasThePinyinSchemesOnly(platform: SettingsPlatform) throws {
        let rig = try SettingsRig(#""inputLanguages": ["zh"]"#, platform: platform)
        let schemes = PinyinScheme.allCases.filter { platform == .mac || $0.isPinyin }
        #expect(rig.offered("pinyinScheme") == schemes.map(\.rawValue))
        #expect(rig.set("pinyinScheme", .string(PinyinScheme.xiaohe.rawValue)) == nil)
        #expect(try rig.config().typedPinyin == .xiaohe)
        for scheme in PinyinScheme.allCases where !schemes.contains(scheme) {
            #expect(rig.set("pinyinScheme", .string(scheme.rawValue))?.code == .badValue, "\(scheme)")
        }
        #expect(try rig.config().typedPinyin == .xiaohe)
    }

    @Test(arguments: [("  Alex Chen, alexc \t", "Alex Chen, alexc"), ("张伟\n", "张伟"), ("   ", "")])
    func yourNameIsTrimmed(typed: String, saved: String) throws {
        let rig = try SettingsRig()
        #expect(rig.set("yourName", .string(typed)) == nil)
        #expect(try rig.config().yourName == saved)
        #expect(rig.field("yourName")?.value?.string ?? "" == saved)
    }

    @Test func theWindowInFrontOnEachPlatform() throws {
        let windows = try SettingsRig(), mac = try SettingsRig(platform: .mac)
        for rig in [windows, mac] {
            #expect(rig.field("agentPageContext")?.value == .bool(true))
            #expect(rig.set("agentPageContext", .bool(false)) == nil)
            #expect(try !rig.config().agentPageContext && rig.field("agentPageContext")?.value == .bool(false))
        }
        #expect(windows.ids.contains("yourName") && !mac.ids.contains("yourName"))
        #expect(mac.set("yourName", .string("Alex"))?.code == .unknownField)
    }
}
