import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordSettingsFooterAcceptanceTests {
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func footer(language: String, chord: KeyShortcut?) throws -> String? {
        let folder = TestScratch.temporary("chord-footer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        var config = Config.default
        config.uiLanguage = language
        config.commandTrigger = "~"
        config.magicChord = chord
        try JSONEncoder().encode(config).write(to: url)
        let store = SettingsStore(configURL: url)
        let service = SettingsService(store: store, platform: .mac, library: PluginLibrary(directory: folder.appendingPathComponent("plugins")),
                                      secrets: .inMemory())
        return service.document().sections.first { $0.id == "commands" }?.footer
    }

    @Test(arguments: ["en", "zh-Hans"])
    func withAChordTheCommandsFooterIsTheChordsText(language: String) throws {
        let footer = try Self.footer(language: language, chord: Self.chord)
        #expect(footer == MagicKeyText.customCommandsFooter(chord: Self.chord, language: language), "\(String(describing: footer))")
    }

    @Test func withoutAChordTheFooterIsUnchanged() throws {
        #expect(try Self.footer(language: "en", chord: nil) == "Once saved, type ~ and its name at the start of any text field, like ~improve.")
        #expect(try Self.footer(language: "zh-Hans", chord: nil) == "保存后，在任意输入框开头打 ~ 加名字就能用，和 ~improve 一样。")
    }
}
