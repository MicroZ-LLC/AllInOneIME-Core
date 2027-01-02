import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MemorySecrets())
struct SettingsCombinationNamesTests {
    struct Named: Sendable, CustomTestStringConvertible {
        var chord: KeyShortcut
        var windows: String
        var mac: String
        var testDescription: String { windows }

        func name(_ platform: SettingsPlatform) -> String { platform == .mac ? mac : windows }
    }

    static let named = [
        Named(chord: MagicChord.recommended, windows: "Alt+Space", mac: "⌥␣"),
        Named(chord: KeyShortcut(usage: 0x35, modifiers: .command, name: "⌘`"), windows: "Ctrl+`", mac: "⌘`"),
        Named(chord: KeyShortcut(usage: 0x3E, modifiers: .shift, name: "⇧F5"), windows: "Shift+F5", mac: "⇧F5"),
    ]
    static let platforms = [SettingsPlatform.windows, .mac]
    static let systems = [PlatformTerms.windows, .mac]

    static func running<T>(_ terms: PlatformTerms, _ chord: KeyShortcut? = nil, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.terms = terms
        let interface = UIText.ScopedInterface(choice: "en", commandTrigger: "@")
        interface.magicChord = chord
        return try Platform.$override.withValue(platform) { try UIText.$scopedInterface.withValue(interface, operation: body) }
    }

    func rig(_ chord: KeyShortcut?, _ platform: SettingsPlatform) throws -> SettingsRig {
        let json = try chord.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) } ?? "null"
        let rig = try SettingsRig(#""magicChord": \#(json), "inputLanguages": ["en", "zh"], "provider": "anthropic""#, platform: platform)
        let plugin = rig.url.deletingLastPathComponent().appendingPathComponent("plugins/stock", isDirectory: true)
        try FileManager.default.createDirectory(at: plugin, withIntermediateDirectories: true)
        try Data(#"""
            {"name": "stock", "version": "1.0.0", "type": "script", "script": "main.js", "hosts": [], "summary": "Quotes",
             "completions": [{"name": "tickers", "title": "Tickers", "prefix": "PROJ-", "list": true, "insert": {"default": "{match}"}}]}
            """#.utf8).write(to: plugin.appendingPathComponent("plugin.json"))
        try Data("function load(ctx) { return { items: [] }; }".utf8).write(to: plugin.appendingPathComponent("main.js"))
        return rig
    }

    static func placesThatNameIt(_ document: SettingsDocument) -> [String: String?] {
        let commands = document.sections.first { $0.id == "commands" }
        func field(_ id: String) -> SettingsDocument.Field? { document.field(id) }
        return [
            "commandTrigger": field("commandTrigger")?.help, "actionKey": field("actionKey")?.help,
            "commands title": commands?.title, "commands footer": commands?.footer,
            "ai.commands": field("ai.commands")?.help, "commands.custom": field("commands.custom")?.label,
            "agentPageContext": field("agentPageContext")?.label,
            "in the list": field("plugins.commandList.stock")?.label, "in the list, help": field("plugins.commandList.stock")?.help,
        ]
    }

    static func foreignKeys(_ document: SettingsDocument) throws -> [String] {
        let text = String(decoding: try JSONEncoder().encode(document), as: UTF8.self)
        let foreign = document.platform == .mac ? ["Ctrl+", "Alt+", "Shift+", "Win+"] : ["⌘", "⌥", "⌃", "⇧", "␣", "⏎"]
        return foreign.filter(text.contains).map { SettingsServiceTests.excerpt($0, in: text) }
    }

    @Test(arguments: platforms, named)
    func aDocumentNamesTheCombinationInItsOwnPlatformsWords(platform: SettingsPlatform, named: Named) throws {
        let service = try rig(named.chord, platform).service
        for system in Self.systems {
            let document = Self.running(system, named.chord) { service.document() }
            for (place, text) in Self.placesThatNameIt(document) {
                #expect(text?.contains(named.name(platform)) == true, "built on \(system.systemName), \(place): \(text ?? "none")")
            }
            #expect(try Self.foreignKeys(document) == [], "built on \(system.systemName)")
        }
    }

    @Test(arguments: platforms, ["en", "zh-Hans"])
    func aDocumentIsTheSameWhateverSystemBuildsIt(platform: SettingsPlatform, language: String) throws {
        for chord in [nil] + Self.named.map(\.chord) {
            let service = try rig(chord, platform).service
            service.interfaceLanguage = { _ in language }
            let documents = Self.systems.map { system in Self.running(system, chord) { service.document() } }
            #expect(documents[0] == documents[1], "\(chord?.name ?? "none")")
            #expect(try documents.flatMap(Self.foreignKeys) == [], "\(chord?.name ?? "none")")
        }
    }

    @Test(arguments: systems)
    func theChoicesAreNamedAsWindowsWritesThem(system: PlatformTerms) throws {
        func labels(_ chord: KeyShortcut?) throws -> [String]? {
            let service = try rig(chord, .windows).service
            return Self.running(system, chord) { service.document().field("magicChord")?.choices?.map(\.label) }
        }
        #expect(try labels(nil) == ["None", "Ctrl+`", "Alt+Space"])
        #expect(try labels(Self.named[2].chord) == ["None", "Ctrl+`", "Alt+Space", "Shift+F5"])
    }

    @Test(arguments: systems)
    func theRefusalNamesTheKeysAsWindowsWritesThem(system: PlatformTerms) throws {
        let key = String(decoding: try JSONEncoder().encode(MagicChord.recommended), as: UTF8.self)
        let rig = try SettingsRig(#""actionKey": \#(key)"#)
        let messages = Self.running(system) { rig.offered("magicChord").compactMap { rig.set("magicChord", .string($0))?.message } }
        #expect(messages == ["Alt+Space is your action key."])
    }
}

extension SettingsServiceTests {
    static func excerpt(_ word: String, in text: String) -> String {
        guard let range = text.range(of: word) else { return word }
        return String(text[..<range.lowerBound].suffix(80) + text[range.lowerBound...].prefix(40))
    }
}
