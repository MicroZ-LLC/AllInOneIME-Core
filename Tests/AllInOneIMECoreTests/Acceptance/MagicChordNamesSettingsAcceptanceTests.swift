import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicChordNamesSettingsAcceptanceTests {
    typealias Names = MagicChordNamesAcceptanceTests

    static let chord = MagicChordAcceptanceTests.chord
    static let characters = MagicChordInputLineAcceptanceTests.characters
    static let languages = ["en", "zh-Hans", "zh-Hant"]
    static let notTheMagicKey = [
        "such as @ or ~", "#1234 Fix login", ". _ - #", "例如 @ 或 ~", "me@example.com", "git@",
        "~/.config/allinoneime", "not starting with @", "不能以 @ 开头", "不能以 @ 開頭",
    ]

    static let plugin = """
        { "name": "stock", "version": "1.0.0", "type": "script", "script": "main.js", "hosts": [],
          "summary": {"en": "Quotes, like @question", "zh": "查股价，像 @question"},
          "completions": [{ "name": "tickers", "title": "Tickers", "prefix": "PROJ-", "list": true, "insert": { "default": "{match}" } }] }
        """
    static var commands: [[String: Any]] { [
        ["name": "py", "type": "run", "argv": ["python3"], "summary": "Python"],
        ["name": "brief", "type": "prompt", "prompt": "Make it brief.", "summary": "Shorter"],
        ["name": "sig", "type": "snippet", "text": "Best"],
        ["name": "broken", "type": "run", "argv": 5],
    ] }

    static func document(_ trigger: String, chord: KeyShortcut?, language: String, sessionKnows: Bool = true,
                         platform: SettingsPlatform = .mac) throws -> SettingsDocument {
        let folder = TestScratch.temporary("chord-names-\(UUID().uuidString)", isDirectory: true)
        let scripts = folder.appendingPathComponent("scripts", isDirectory: true)
        try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let hello = scripts.appendingPathComponent("hello.sh")
        try Data(script(["title Say hi"]).utf8).write(to: hello)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hello.path)
        _ = try SuggestionsPlugins.install(plugin, in: folder)
        var json: [String: Any] = ["uiLanguage": language, "commandTrigger": trigger, "customCommands": commands,
                                   "extensionFolders": [scripts.path], "improveTranslates": true, "claudeInBackground": true]
        if let chord { json["magicChord"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(chord)) }
        let url = folder.appendingPathComponent("config.json")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let service = SettingsService(store: SettingsStore(configURL: url), platform: platform,
                                      library: PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true)),
                                      secrets: .inMemory())
        _ = service.performNow(SettingsAction(field: "apps.profiles", name: "add", value: .string("com.example.editor")))
        return Names.withKey(sessionKnows ? trigger : "@", sessionKnows ? chord : nil, language: language) { service.document() }
    }

    static func texts(_ document: SettingsDocument) throws -> [String] {
        var texts: [String] = []
        func collect(_ value: Any) {
            switch value {
            case let object as [String: Any]:
                for (key, value) in object where !["id", "value", "placeholder"].contains(key) { collect(value) }
            case let array as [Any]: array.forEach(collect)
            case let text as String: texts.append(text)
            default: break
            }
        }
        collect(try JSONSerialization.jsonObject(with: JSONEncoder().encode(document)))
        return texts
    }

    @Test(arguments: characters, languages)
    func noTextOfTheSettingsShowsTheCharacter(trigger: String, language: String) throws {
        for platform in [SettingsPlatform.mac, .windows] {
            let texts = try Self.texts(try Self.document(trigger, chord: Self.chord, language: language, platform: platform))
            #expect(["improve", "py", "sig", "broken", "hello", "stock"].allSatisfy(texts.contains), "the premise: every kind is listed: \(texts)")
            let leaks = Names.leaks(texts, trigger, except: Self.notTheMagicKey)
            #expect(leaks.isEmpty, "\(platform): \(leaks)")
        }
    }

    @Test(arguments: characters, languages)
    func theSettingsOpenedBeforeAnyKeyShowNoCharacterEither(trigger: String, language: String) throws {
        let texts = try Self.texts(try Self.document(trigger, chord: Self.chord, language: language, sessionKnows: false))
        let leaks = Names.leaks(texts, trigger, except: Self.notTheMagicKey)
        #expect(leaks.isEmpty, "the settings file has the combination, no session told it yet: \(leaks)")
    }

    @Test(arguments: characters)
    func theSettingsNameTheCombinationAndTheCommandsAlone(trigger: String) throws {
        let texts = try Self.texts(try Self.document(trigger, chord: Self.chord, language: "en"))
        let key = MagicChord.name(Self.chord, language: "en")
        for text in ["Notes (note)", "Custom \(key) Commands", "improve also translates", "agent hands it to", "Show in the \(key) list",
                     MagicKeyText.customCommandsFooter(chord: Self.chord, language: "en"), MagicKeyText.aiCommandsHelp(chord: Self.chord, language: "en"),
                     "Each script is an \(key) command named after its file (convert-timestamp.sh → converttimestamp); see docs/extensions.md."] {
            #expect(texts.contains(text), "not in the settings: \(text)\n\(texts.filter { $0.contains(key) })")
        }
        #expect(texts.contains { $0.hasPrefix("1.0.0 · Quotes, like question") }, "\(texts.filter { $0.contains("Quotes") })")
    }

    @Test(arguments: characters)
    func withTheCharacterTheSettingsReadAsBefore(trigger: String) throws {
        let texts = try Self.texts(try Self.document(trigger, chord: nil, language: "en"))
        for text in ["Notes (\(trigger)note)", "Custom \(trigger) Commands", "\(trigger)improve also translates", "\(trigger)agent hands it to",
                     "Show in the \(trigger) list", "\(trigger)py", "\(trigger)improve", "\(trigger)hello", "\(trigger)stock", "\(trigger)broken",
                     "Once saved, type \(trigger) and its name at the start of any text field, like \(trigger)improve.",
                     "Each script is an \(trigger) command named after its file (convert-timestamp.sh → \(trigger)converttimestamp); see docs/extensions.md."] {
            #expect(texts.contains(text), "not in the settings: \(text)")
        }
        #expect(!texts.contains { $0.contains(MagicChord.name(Self.chord, language: "en")) })
    }
}
