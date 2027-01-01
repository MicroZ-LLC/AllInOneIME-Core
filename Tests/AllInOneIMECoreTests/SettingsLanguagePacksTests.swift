import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsLanguagePacksTests {
    typealias Installed = LanguagePackSettings.Installed
    static let fields: [(String, Language)] = [("chinesePack", .chinese), ("koreanPack", .korean), ("hindiPack", .hindi)]

    func rig(_ state: LanguagePackSettings.State, installed: Installed? = nil, remove: (@Sendable () -> String?)? = nil) throws -> SettingsRig {
        let rig = try SettingsRig(#""inputLanguages": ["en", "zh", "ko", "hi"], "uiLanguage": "en""#)
        for (_, language) in Self.fields {
            var settings = LanguagePackSettings(state: { state }, install: { nil })
            settings.installed = { installed }
            settings.remove = remove
            rig.service.languagePacks[language] = settings
        }
        return rig
    }

    @Test(arguments: fields)
    func eachLanguageHasItsPack(id: String, language: Language) throws {
        #expect(try rig(.missing).field(id)?.actions == ["install"])
        let there = try #require(try rig(.installed, installed: Installed(version: "1.2.0", bytes: 34_000_000), remove: { nil }).field(id))
        #expect(there.actions == ["removePack"] && there.status?.hasPrefix("1.2.0 · 34") == true, "\(there.status ?? "")")
        let old = try #require(try rig(.installed, installed: Installed(version: "1", bytes: nil, needsUpdate: true), remove: { nil }).field(id))
        #expect(old.actions == ["update", "removePack"] && old.status == "The language pack needs an update")
        let off = try #require(try rig(.off("Off for now")).field(id))
        #expect(off.actions == ["retry"] && off.status == "Off for now")
    }

    @Test(arguments: fields)
    func aPackRemovedTakesItsLanguageWithIt(id: String, language: Language) async throws {
        let removed = Locked(initialState: 0)
        let rig = try rig(.installed, installed: Installed(version: "1", bytes: nil)) {
            removed.withLock { $0 += 1 }
            return nil
        }
        #expect(await rig.perform(id, "removePack") == nil)
        #expect(try removed.withLock { $0 } == 1 && !rig.config().inputLanguages.contains(language) && !rig.ids.contains(id))
    }

    @Test func aPackThatCannotBeRemovedKeepsItsLanguage() async throws {
        let rig = try rig(.installed, installed: Installed(version: "1", bytes: nil)) { "The disk is read-only" }
        #expect(await rig.perform("koreanPack", "removePack")?.message == "The disk is read-only")
        #expect(try rig.config().inputLanguages.contains(.korean))
    }

    @Test func aDownloadOfAPackThatCanBeRemovedIsCancelled() async throws {
        let rig = try rig(.missing, remove: { nil })
        var slow = LanguagePackSettings(state: { .missing }, install: { try? await Task.sleep(for: .seconds(60)); return nil })
        slow.remove = { nil }
        rig.service.languagePacks[.korean] = slow
        let service = rig.service
        let install = Task { await service.perform(SettingsAction(field: "koreanPack", name: "install")) }
        for _ in 0..<500 where rig.field("koreanPack")?.actions?.contains("cancel") != true { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await rig.perform("koreanPack", "cancel") == nil)
        #expect(SettingsRig.problem(await install.value)?.code == .cancelled)
        #expect(rig.field("koreanPack")?.running != true)
    }

    #if !os(Windows)
    @Test func aPackStaysWhenItsLanguageCannotBeTakenOut() async throws {
        let removed = Locked(initialState: 0)
        let rig = try rig(.installed, installed: Installed(version: "1", bytes: nil)) {
            removed.withLock { $0 += 1 }
            return nil
        }
        let folder = rig.url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
        #expect(await rig.perform("koreanPack", "removePack")?.message.hasPrefix("Couldn't save") == true)
        #expect(removed.withLock { $0 } == 0 && rig.ids.contains("koreanPack"))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        #expect(await rig.perform("koreanPack", "removePack") == nil)
        #expect(try removed.withLock { $0 } == 1 && !rig.config().inputLanguages.contains(.korean))
    }
    #endif

    @Test func aPackOfALanguageNotTypedInIsNotShown() throws {
        let rig = try SettingsRig(#""inputLanguages": ["en"]"#)
        rig.service.languagePacks[.korean] = LanguagePackSettings(state: { .missing }, install: { nil })
        #expect(!rig.ids.contains("koreanPack"))
    }
}

@Suite(MemorySecrets())
struct SettingsVoiceOnWindowsTests {
    private func rig(_ on: Bool = true, _ state: LanguagePackSettings.State = .missing, hook: Bool = true) throws -> SettingsRig {
        let rig = try SettingsRig(#""voiceInputOn": \#(on), "uiLanguage": "en""#)
        guard hook else { return rig }
        var model = LanguagePackSettings(state: { state }, install: { "No network" })
        model.installed = { .init(version: "2026-06-05", bytes: 134_000_000) }
        model.remove = { nil }
        rig.service.voiceInput = VoiceInputSettings(model: model, problem: { "Windows keeps the microphone from apps" })
        return rig
    }

    @Test func voiceInputIsOfferedWhereItCanListen() throws {
        #expect(try !rig(hook: false).ids.contains("voiceInput"))
        let off = try rig(false)
        #expect(off.field("voiceInput")?.label == "Hold right Ctrl to talk, release to stop" && off.field("voiceInput")?.status == nil)
        #expect(!off.ids.contains("voiceModel") && !off.ids.contains("voiceLimitMinutes"))
        let on = try rig()
        #expect(on.field("voiceInput")?.status == "Windows keeps the microphone from apps")
        #expect(on.field("voiceModel")?.actions == ["install"] && on.ids.contains("voiceLimitMinutes"))
        #expect(try rig(true, .downloading(0.42)).field("voiceModel")?.status == "Downloading 42%")
        #expect(try rig(true, .installed).field("voiceModel")?.actions == ["removePack"])
    }

    @Test func itsModelIsDownloadedAndRemovedThere() async throws {
        #expect(try await rig().perform("voiceModel", "install")?.message == "No network")
        #expect(try await rig(true, .installed).perform("voiceModel", "removePack") == nil)
    }
}

@Suite(MemorySecrets())
struct SettingsPersonalDictionariesTests {
    private final class Dictionaries: Sendable {
        let shown = Locked(initialState: PersonalDictionarySettings.Shown())
        let asked = Locked(initialState: [String]())
        var settings: PersonalDictionarySettings {
            PersonalDictionarySettings(shown: { self.shown.withLock { $0 } },
                                       importing: { url in self.asked.withLock { $0.append("add \(url.lastPathComponent)") } },
                                       remove: { name in self.asked.withLock { $0.append("remove \(name)") } })
        }
    }

    private func rig(_ dictionaries: Dictionaries, languages: String = #"["en", "zh"]"#) throws -> SettingsRig {
        let rig = try SettingsRig(#""uiLanguage": "en", "inputLanguages": "# + languages)
        rig.service.personalDictionaries = dictionaries.settings
        return rig
    }

    private func perform(_ rig: SettingsRig, _ name: String, item: String? = nil, value: AIConfig.JSONValue? = nil) async -> SettingsProblem? {
        SettingsRig.problem(await rig.service.perform(SettingsAction(field: "personalDictionaries", name: name, item: item, value: value)))
    }

    @Test func theDictionariesAreListedAndAFileIsPicked() async throws {
        let dictionaries = Dictionaries()
        dictionaries.shown.withLock { $0.dictionaries = [PersonalDictionary(name: "work", fileName: "work.dict.yaml", entryCount: 1200)] }
        let rig = try rig(dictionaries)
        let list = try #require(rig.field("personalDictionaries"))
        #expect(list.picker == .file && list.actions == ["add"] && list.items?.map(\.title) == ["work"])
        #expect(list.items?.first?.detail == "work.dict.yaml · 1200 entries")
        #expect(await perform(rig, "add", value: .string(#""/tmp/my words.dict.yaml" "#)) == nil)
        #expect(await perform(rig, "remove", item: "work") == nil)
        #expect(await perform(rig, "add", value: .string("  "))?.code == .badValue)
        #expect(dictionaries.asked.withLock { $0 } == ["add my words.dict.yaml", "remove work"])
    }

    @Test func nothingIsChangedWhileOneIsCompiled() throws {
        let dictionaries = Dictionaries()
        dictionaries.shown.withLock {
            ($0.isWorking, $0.status) = (true, "Redeploying")
            $0.dictionaries = [PersonalDictionary(name: "work", fileName: "work.dict.yaml", entryCount: 1)]
        }
        let list = try #require(try rig(dictionaries).field("personalDictionaries"))
        #expect(list.actions == nil && list.items?.allSatisfy { $0.actions == nil } == true && list.status == "Redeploying")
    }

    @Test func theyAreChineses() throws {
        #expect(try !rig(Dictionaries(), languages: #"["en"]"#).ids.contains("personalDictionaries"))
    }
}

@Suite(MemorySecrets())
struct SettingsFrenchLayoutTests {
    static let layouts = [KeyboardLayoutChoice(id: "00001009", name: "Canadian French"), KeyboardLayoutChoice(id: "0000040c", name: "French")]

    func rig(_ languages: String, _ more: String = "") throws -> SettingsRig {
        let rig = try SettingsRig(#""inputLanguages": "# + languages + more)
        rig.service.keyboardLayouts = { Self.layouts }
        return rig
    }

    @Test func frenchHasALayoutToPick() throws {
        let rig = try rig(#"["en", "fr"]"#)
        #expect(rig.field("keyboardLayout.fr")?.value == .string("0000040c") && rig.offered("keyboardLayout.fr") == Self.layouts.map(\.id))
        #expect(rig.set("keyboardLayout.fr", .string("00001009")) == nil)
        #expect(try rig.config().keyboardLayouts == ["fr": "00001009"] && rig.field("keyboardLayout.fr")?.value == .string("00001009"))
        #expect(rig.set("keyboardLayout.fr", .string("elsewhere"))?.code == .badValue)
    }

    @Test func aMacsLayoutIsFrenchs() throws {
        let rig = try rig(#"["fr"]"#, #", "keyboardLayouts": {"fr": "com.apple.keylayout.French-PC"}"#)
        #expect(rig.field("keyboardLayout.fr")?.value == .string("0000040c"))
    }

    @Test func withoutFrenchOrLayoutsThereIsNone() throws {
        #expect(try !rig(#"["en"]"#).ids.contains("keyboardLayout.fr"))
        #expect(try !SettingsRig(#""inputLanguages": ["fr"]"#).ids.contains("keyboardLayout.fr"))
    }
}
