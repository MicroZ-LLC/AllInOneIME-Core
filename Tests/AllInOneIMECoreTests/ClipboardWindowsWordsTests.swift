import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, MemorySecrets())
struct ClipboardWindowsWordsTests {
    enum Showing: CaseIterable { case plain, inCommand, first, firstInCommand, paged, link, selecting, filtered, noMatch }

    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    func on<T>(_ terms: PlatformTerms, _ body: () throws -> T) rethrows -> T {
        var platform = Platform.current
        platform.terms = terms
        return try Platform.$override.withValue(platform, operation: body)
    }

    func footer(_ showing: Showing) throws -> String {
        let first = [.first, .firstInCommand].contains(showing), inCommand = [.inCommand, .firstInCommand].contains(showing)
        let texts = showing == .link ? ["https://example.com/?utm_source=mail&id=1", "beta"] : (1...(showing == .paged ? 12 : 3)).map { "item \($0)" }
        let items = texts.enumerated().map { ClipboardHistoryItem(text: $1, copiedAt: Self.now - Double($0)) }
        let services = ClipboardHistoryServices(state: { .recording }, items: { items }, canPassPasteKey: { true },
                                                firstShowing: { first }, now: { Self.now })
        let list = ClipboardList(services: services, loadSettings: { .default }, deliver: { _ in })
        guard case let .read(id)? = list.key(FakeHost.controlV, inCommand: inCommand).actions.first else { return "not opened" }
        _ = list.received(.clipboard(.text(texts[0]), id: id))
        let typed: [Showing: KeyEvent] = [.selecting: FakeHost.shiftDown, .filtered: KeyEvent(keyCode: 0x22, characters: "i"),
                                          .noMatch: KeyEvent(keyCode: 0x07, characters: "x")]
        if let key = typed[showing] { #expect(list.key(key, inCommand: false).handled == true) }
        return try #require(list.panel()).footer
    }

    func service(_ platform: SettingsPlatform, _ text: String = "{}") throws -> (SettingsService, URL) {
        let folder = TestScratch.temporary("clipboard-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("config.json")
        try Data(text.utf8).write(to: url)
        let library = PluginLibrary(directory: folder.appendingPathComponent("plugins", isDirectory: true))
        return (SettingsService(store: SettingsStore(configURL: url), platform: platform, library: library), url)
    }

    @Test(arguments: ["en", "zh"], Showing.allCases)
    func theFooterNamesTheKeysOfAPC(language: String, showing: Showing) async throws {
        let footer = try await withInterfaceLanguage(language) { try on(.windows) { try footer(showing) } }
        #expect(!footer.isEmpty && !footer.contains { "⌘⇧⌃⌥⏎⌫".contains($0) } && !footer.contains("Mac"), "\(footer)")
        if ![.selecting, .filtered, .noMatch].contains(showing) {
            #expect(footer.contains(language == "en" ? "Ctrl+V again pastes" : "Ctrl+V 再按一次直接粘贴"), "\(footer)")
        }
    }

    @Test(arguments: [(.plain, "⏎ insert · ↑↓ choose · type to filter · ⇧↓ select more · → or Esc close"),
                      (.paged, "⏎ insert · ↑↓ choose · ← → page · type to filter · ⇧↓ select more · Esc close"),
                      (.selecting, "⏎ insert, one per line · ⇧↑⇧↓ select · → or Esc close"),
                      (.filtered, "⏎ insert · ↑↓ choose · ⇧↓ select more · → type the filter · Esc close"),
                      (.first, "Kept on this Mac only; turn it off in Settings → Common → Clipboard history")] as [(Showing, String)])
    func theFooterOnAMacIsAsBefore(showing: Showing, words: String) async throws {
        let footer = try await withInterfaceLanguage("en") { try on(.mac) { try footer(showing) } }
        #expect(footer == words)
    }

    @Test func theHelpOnAPCNamesControlVAndSaysThatTurningItOffDeletes() async {
        let (english, chinese) = await (withInterfaceLanguage("en") { UIText.clipboardHistoryHelp(terms: .windows) },
                                        withInterfaceLanguage("zh") { UIText.clipboardHistoryHelp(terms: .windows) })
        #expect(english.contains("Ctrl+V") && english.contains("turning it off deletes"), "\(english)")
        #expect(chinese.contains("Ctrl+V") && chinese.contains("关掉就清空"), "\(chinese)")
        let mac = await withInterfaceLanguage("en") { UIText.clipboardHistoryHelp(terms: .mac) }
        #expect(mac == "⌃V lists the text and images you copied lately to put one back in; never what a password manager hides.")
    }

    @Test func theWindowsSettingsHaveTheClipboardHistory() throws {
        let (windows, url) = try service(.windows)
        let on = try #require(windows.document().field("clipboardHistory")), limit = try #require(windows.document().field("clipboardHistoryLimit"))
        #expect(on.value == .bool(true) && on.help?.contains("Ctrl+V") == true, "\(on)")
        #expect(limit.value == .number(20) && limit.min == 5 && limit.max == 100, "\(limit)")
        #expect((try? windows.set("clipboardHistoryLimit", to: .number(50)).get()) != nil)
        #expect(try Config.load(from: url).clipboardHistoryKept == 50 && windows.document().field("clipboardHistoryLimit")?.value == .number(50))
        #expect((try? windows.set("clipboardHistory", to: .bool(false)).get()) != nil)
        #expect(try !Config.load(from: url).clipboardHistoryOn && windows.document().field("clipboardHistory")?.value == .bool(false))
        #expect(windows.document().field("clipboardHistoryLimit") == nil)
        #expect(try service(.mac).0.document().field("clipboardHistory")?.help?.contains("Ctrl+V") == false)
    }
}
