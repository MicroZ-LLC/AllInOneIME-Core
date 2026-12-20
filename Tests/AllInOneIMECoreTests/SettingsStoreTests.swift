import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SettingsStoreTests {
    static let handWritten = """
        {
          "provider" : "anthropic",
          "maxTokens": 1000,
          "aLaterVersionsKey" : {"kept": [1, 2.50, "as is"]},
          "inputLanguages" : ["zh", "en"],
          "anthropic" : { "model" : "claude-haiku-5-5", "aFieldOfLater" : true }
        }

        """

    func folder() throws -> URL {
        let url = TestScratch.temporary("settings-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func file(_ text: String) throws -> URL {
        let url = try folder().appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        return url
    }

    func text(_ url: URL) throws -> String { String(decoding: try Data(contentsOf: url), as: UTF8.self) }

    func writeElsewhere(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
    }

    func withMemorySecrets<T>(_ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.secrets = .inMemory()
        return try Platform.$override.withValue(platform, operation: body)
    }

    @Test func aSaveWritesOnlyWhatChanged() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        #expect(store.canSave && store.config.provider == .anthropic && store.config.maxTokens == 2000)
        store.save()
        #expect(try text(url) == Self.handWritten)
        store.config.maxTokens = 1500
        store.save()
        #expect(try text(url) == Self.handWritten.replacingOccurrences(of: "\"maxTokens\": 1000", with: "\"maxTokens\": 1500"))
        #expect(store.saveError == nil)
        store.setProviderField(.anthropic, \.model, to: "  claude-sonnet-5-5 ")
        let written = try text(url)
        #expect(written.contains("\"claude-sonnet-5-5\"") && written.contains("\"aFieldOfLater\"")
                && written.contains("{\"kept\": [1, 2.50, \"as is\"]}"))
        #expect(try Config.load(from: url).anthropic.model == "claude-sonnet-5-5")
    }

    @Test func aProviderFieldAsTyped() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        store.setProviderField(.anthropic, \.model, to: "claude-haiku-5-5")
        #expect(try text(url) == Self.handWritten)
        store.setProviderField(.openai, \.baseURL, to: "   ")
        #expect(store.config.openai.baseURL == nil && store.config.settings(for: .openai).baseURL != nil)
        store.setProviderField(.openai, \.effort, to: "", empty: "")
        #expect(store.config.openai.effort == "")
    }

    @Test func aPastedProviderFieldIsSavedTrimmed() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        store.setBedrockRegion(" us-west-2 \n")
        store.setBedrockModelId("\tus.anthropic.claude-haiku-4-5-20251001-v1:0 \r\n")
        store.save()
        var saved = try Config.load(from: url)
        #expect(saved.region == "us-west-2", "\(saved.region ?? "nil")")
        #expect(saved.modelId == "us.anthropic.claude-haiku-4-5-20251001-v1:0", "\(saved.modelId)")
        store.setProviderField(.openai, \.baseURL, to: "https://api.deepseek.com/v1\n")
        store.setProviderField(.anthropic, \.model, to: " claude-sonnet-5-5\n")
        saved = try Config.load(from: url)
        #expect(saved.openai.baseURL == "https://api.deepseek.com/v1" && saved.anthropic.model == "claude-sonnet-5-5",
                "\(saved.openai.baseURL ?? "nil") \(saved.anthropic.model ?? "nil")")
        store.setBedrockRegion(" \n")
        store.save()
        #expect(try Config.load(from: url).region == nil)
    }

    @Test func noFileYet() throws {
        let url = try folder().appendingPathComponent("config.json")
        var fresh = Config.default
        fresh.inputLanguages = [.english, .chinese]
        let store = SettingsStore(configURL: url, fresh: { fresh })
        #expect(store.canSave && store.config == fresh)
        store.save()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        store.config.typeOut = true
        store.save()
        var expected = fresh
        expected.typeOut = true
        let whole = try folder().appendingPathComponent("config.json")
        try expected.write(to: whole)
        #expect(try Data(contentsOf: url) == Data(contentsOf: whole))
    }

    @Test func aBrokenFileIsLeftAlone() throws {
        let broken = "{ \"maxTokens\": 1000,, }"
        let url = try file(broken)
        let store = SettingsStore(configURL: url)
        #expect(!store.canSave && store.loadError != nil && store.config == .default)
        store.setStyle(RewriteStyle.catalog[0], on: !store.isStyleOn(RewriteStyle.catalog[0]))
        store.save()
        #expect(try text(url) == broken)
        try writeElsewhere("{\"maxTokens\": 900}", to: url)
        store.reloadIfChanged()
        #expect(store.canSave && store.loadError == nil && store.config.maxTokens == 900)
    }

    @Test func aPreviewWritesNothing() throws {
        let url = try file(Self.handWritten)
        try withMemorySecrets { () throws in
            let store = SettingsStore(configURL: url, persists: false)
            store.config.maxTokens = 3000
            store.save()
            #expect(store.saveKey("sk-test-preview-1234", for: .anthropic) == nil)
            #expect(!APIKeys.hasKeychainKey(account: "anthropic"))
            #expect(try text(url) == Self.handWritten)
        }
    }

    @Test func readAgainWhenChangedElsewhere() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        var heard: [SettingsStore.Change] = []
        let observation = store.observe { heard.append($0) }
        store.reloadIfChanged()
        #expect(heard.isEmpty)
        try writeElsewhere(Self.handWritten.replacingOccurrences(of: "\"maxTokens\": 1000", with: "\"maxTokens\": 700"), to: url)
        store.reloadIfChanged()
        #expect(store.config.maxTokens == 700 && heard == [.config])
        store.config.timeoutSeconds = 30
        store.save()
        #expect(try Config.load(from: url).maxTokens == 700)
        observation.cancel()
        store.config.timeoutSeconds = 45
        #expect(heard == [.config, .config])
    }

    @Test func aSaveKeepsWhatWasWrittenMeanwhile() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        try writeElsewhere(Self.handWritten.replacingOccurrences(of: "\"maxTokens\": 1000", with: "\"maxTokens\": 800"), to: url)
        store.config.typeOut = true
        store.save()
        let now = try Config.load(from: url)
        #expect(now.maxTokens == 800 && now.typeOut)
        #expect(store.config.maxTokens == 800)
    }

    @Test func aFailedSaveGoesBack() throws {
        let url = try file(Self.handWritten)
        let store = SettingsStore(configURL: url)
        var heard: [SettingsStore.Change] = []
        let observation = store.observe { heard.append($0) }
        defer { observation.cancel() }
        let failed = try whileReadOnly(url.deletingLastPathComponent()) {
            store.config.maxTokens = 1500
            store.save()
        }
        guard failed else { return }
        #expect(store.saveError != nil && store.failedSaves == 1)
        #expect(store.config.maxTokens == 2000 && heard == [.config, .status, .config])
        #expect(try text(url) == Self.handWritten)
        store.config.typeOut = true
        store.save()
        #expect(store.saveError == nil)
        let now = try Config.load(from: url)
        #expect(now.typeOut && now.maxTokens == 2000)
        _ = try whileReadOnly(url.deletingLastPathComponent()) {
            store.config.maxTokens = 3000
            store.save()
        }
        #expect(store.saveError != nil && store.failedSaves == 2)
        store.save()
        #expect(store.saveError == nil && store.config.maxTokens == 2000)
    }

    @Test func anInterfaceLanguageNotSaved() async throws {
        let url = try file(#"{"uiLanguage": "en"}"#)
        let store = SettingsStore(configURL: url)
        try await withInterfaceLanguage("en") { () throws in
            let failed = try whileReadOnly(url.deletingLastPathComponent()) { store.setUILanguage("fr") }
            guard failed else { return }
            #expect(store.saveError != nil && store.config.uiLanguage == "en" && UIText.choice == "en")
        }
    }

    @Test func aFileDeletedLater() throws {
        let url = try file(#"{"maxTokens": 1500}"#)
        var fresh = Config.default
        fresh.inputLanguages = [.english, .chinese]
        let store = SettingsStore(configURL: url, fresh: { fresh })
        #expect(store.config.maxTokens == 1500)
        try FileManager.default.removeItem(at: url)
        store.reloadIfChanged()
        #expect(store.config == fresh && store.loadError == nil)
        store.config.typeOut = true
        store.save()
        let written = try Config.load(from: url)
        #expect(written.inputLanguages == [.english, .chinese] && written.typeOut && written.maxTokens == fresh.maxTokens)
    }

    @Test func commandsByName() throws {
        let url = try file("{}")
        let store = SettingsStore(configURL: url)
        #expect(store.saveCommand(CustomCommand(name: "polite", type: .prompt, prompt: "Make it polite"), editing: nil))
        #expect(store.saveCommand(CustomCommand(name: "terse", type: .prompt, prompt: "Make it short"), editing: nil))
        var elsewhere = try Config.load(from: url)
        elsewhere.customCommands.insert(CustomCommand(name: "brief", type: .prompt, prompt: "Brief"), at: 0)
        try elsewhere.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: url.path)
        #expect(!store.saveCommand(CustomCommand(name: "brief", type: .prompt, prompt: "Short"), editing: "terse"))
        #expect(store.config.customCommands.map(\.name) == ["brief", "polite", "terse"])
        store.deleteCommand(named: "polite")
        #expect(try Config.load(from: url).customCommands.map(\.name) == ["brief", "terse"])
        #expect(store.otherCommands(than: "terse").map(\.name) == ["brief"])
    }

    @Test func hiddenWords() throws {
        let url = try file("{}")
        let store = SettingsStore(configURL: url)
        #expect(store.saveWords(field: "Acme, Project X", shown: []) == ["Acme", "Project X"])
        #expect(try Config.load(from: url).redaction.customWords == ["Acme", "Project X"])
    }

    @Test func inputLanguages() throws {
        let store = SettingsStore(configURL: try file("{\"inputLanguages\": [\"en\"]}"))
        store.addInputLanguage(.chinese)
        store.addInputLanguage(.french)
        #expect(store.config.inputLanguages == [.english, .chinese, .french] && store.config.defaultInput == .english)
        store.moveInputLanguage(.chinese, by: -1)
        #expect(store.config.inputLanguages == [.chinese, .english, .french] && store.config.defaultInput == .chinese)
        store.moveInputLanguage(.chinese, by: -1)
        #expect(store.config.inputLanguages.first == .chinese)
        store.makeDefaultInput(.french)
        #expect(store.config.inputLanguages == [.french, .chinese, .english] && store.config.defaultInput == .french)
        store.removeInputLanguage(.french)
        store.removePackLanguage(.chinese)
        #expect(store.config.inputLanguages == [.english])
        store.removeInputLanguage(.english)
        #expect(store.config.inputLanguages == [.english])
    }

    @Test func outputLanguages() throws {
        let store = SettingsStore(configURL: try file("{\"outputLanguages\": [\"en\"]}"))
        let french = try #require(OutputLanguage.catalog.first { $0.code == "fr" })
        store.addOutputLanguage(french)
        store.removeOutputLanguage(store.config.outputLanguages[0])
        #expect(store.config.outputLanguages == [french] && store.config.outputLanguage == french)
        store.removeOutputLanguage(french)
        #expect(store.config.outputLanguages == [french])
    }

    @Test func forgettingQuestions() throws {
        let store = SettingsStore(configURL: try file("{}"))
        var forgotten = 0
        store.questionsForgotten = { forgotten += 1 }
        store.setRememberQuestions(false)
        store.setRememberQuestions(true)
        #expect(forgotten == 1 && store.config.rememberQuestions)
    }

    @Test func interfaceLanguage() async throws {
        let url = try file("{}")
        let store = SettingsStore(configURL: url)
        try await withInterfaceLanguage("en") { () throws in
            store.setUILanguage("fr")
            #expect(UIText.choice == "fr")
            #expect(try Config.load(from: url).uiLanguage == "fr")
        }
    }

    @Test func notesDestination() throws {
        let url = try file("{}")
        let store = SettingsStore(configURL: url)
        #expect(!store.setNotesDestination(.folder) { nil })
        #expect(store.config.notes.destination == NoteSettings().destination)
        #expect(store.setNotesDestination(.folder) { "~/Notes" })
        #expect(try Config.load(from: url).notes.folder == "~/Notes")
        store.setNotesFolder("~/Vault")
        #expect(store.config.notes.folder == "~/Vault" && store.config.notes.destination == .folder)
    }

    @Test func extensions() throws {
        let url = try file("{}")
        let store = SettingsStore(configURL: url)
        store.setEnabled("units/convert", false)
        #expect(!store.isEnabled("units/convert"))
        store.setEnabled("units/convert", true)
        #expect(store.isEnabled("units/convert"))
        store.addExtensionFolder("~/Scripts")
        store.addExtensionFolder("~/Scripts")
        #expect(store.config.extensionFolders.filter { $0 == "~/Scripts" }.count == 1)
    }

    @Test func keysInTheSecretStore() throws {
        let url = try file(Self.handWritten)
        try withMemorySecrets { () throws in
            let store = SettingsStore(configURL: url)
            var heard: [SettingsStore.Change] = []
            let observation = store.observe { heard.append($0) }
            defer { observation.cancel() }
            #expect(store.saveKey("   ", for: .anthropic) == nil && heard.isEmpty)
            #expect(store.saveKey("sk-test-settings-a1b2", for: .anthropic) == nil)
            #expect(heard == [.keys] && APIKeys.keyEnding(account: "anthropic") == "a1b2")
            #expect(try text(url) == Self.handWritten)
            let states = SettingsStore.keyStates([.anthropic, .openai], lookup: { APIKeys.hasKeychainKey(account: $0.rawValue) ? .keychain : .none })
            #expect(KeyState(states.sources[.anthropic], ending: states.endings[.anthropic]) == .saved(ending: "a1b2"))
            #expect(KeyState(states.sources[.openai], ending: states.endings[.openai]) == .missing)
            #expect(store.removeKey(.anthropic) == nil && !APIKeys.hasKeychainKey(account: "anthropic"))
            #expect(store.saveNotionToken("ntn_test_token_0000") == nil && APIKeys.hasKeychainKey(account: NotionAPI.keyAccount))
            #expect(store.removeNotionToken() == nil && !APIKeys.hasKeychainKey(account: NotionAPI.keyAccount))
        }
    }

    @Test func keyStateText() {
        #expect(KeyState(.keychain, ending: "a1b2").text(missing: "none").hasPrefix("✓ "))
        #expect(KeyState(.environment("OPENAI_API_KEY"), ending: nil).isSet)
        #expect(KeyState(APIKeys.Source.none, ending: nil).text(missing: "none") == "none")
        #expect(KeyState(nil, ending: nil) == .loading)
    }
}

func whileReadOnly(_ folder: URL, _ body: () throws -> Void) throws -> Bool {
    #if os(Windows)
    guard let restore = denyWrites(in: folder) else {
        Issue.record("couldn't deny writes in \(folder.path)")
        return false
    }
    defer { restore() }
    let probe = folder.appendingPathComponent("probe.txt")
    if (try? Data().write(to: probe)) != nil {
        try? FileManager.default.removeItem(at: probe)
        Issue.record("\(folder.path) is still writable with writes denied")
        return false
    }
    #else
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path) }
    guard !FileManager.default.isWritableFile(atPath: folder.path) else { return false }
    #endif
    try body()
    return true
}
