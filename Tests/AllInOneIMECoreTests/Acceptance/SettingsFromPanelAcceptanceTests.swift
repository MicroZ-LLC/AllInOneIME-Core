import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SettingsFromPanelAcceptanceTests {
    static let editor = "com.example.editor"
    static let systemID = "com.apple.systempreferences"
    static let systemPath = "/System/Applications/System Settings.app"

    static var systemApp: SearchResult {
        var result = SearchResult(name: "System Settings", path: systemPath)
        result.bundleID = systemID
        return result
    }

    static func other(_ name: String) -> SearchResult {
        var result = SearchResult(name: name, path: "/Applications/\(name).app")
        result.bundleID = "com.example.\(name.filter { $0.isLetter }.lowercased())"
        return result
    }

    func host(instant: [SearchResult] = [], history: OpenHistory = OpenHistory(), chinese: Bool = false) -> FakeHost {
        let engine = FakeEngine()
        engine.dictionary["shezhi"] = ["设置"]
        engine.dictionary["xitongshezhi"] = ["系统设置"]
        var services = SessionServices(loadSettings: { .default })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.instantResults = { _, _ in instant }
        services.loadOpenHistory = { history }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    func isSystemSettings(_ action: OneAt.Action?) -> Bool {
        guard case let .open(result) = action else { return false }
        return result.bundleID == Self.systemID && result.path.hasSuffix("/System Settings.app")
    }

    func systemRows(_ actions: [OneAt.Action]) -> Int {
        actions.filter { if case let .open(result) = $0 { result.path.hasSuffix("/System Settings.app") } else { false } }.count
    }

    func expectOrder(_ host: FakeHost, _ word: String) {
        let rows = host.composer.oneAtRows
        #expect(isSystemSettings(rows.first), "\(word): \(rows.map(\.id))")
        #expect(rows.count > 1 && rows[1] == .command(.settings), "\(word): \(rows.map(\.id))")
        #expect(systemRows(rows) == 1, "\(word): \(rows.map(\.id))")
        #expect(host.composer.oneAtHighlighted == 0 && host.panel?.highlighted == 0, "\(word)")
    }

    @Test(arguments: ["setting", "settings", "system settings", "SETTING", "Settings", "SETTINGS", "System Settings",
                      "SYSTEM SETTINGS", "setting ", "system settings "])
    func theEnglishWordsListSystemSettingsFirstAndOursSecond(_ word: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.type("@" + word)
            expectOrder(host, word)
            let panel = try #require(host.panel)
            #expect(panel.rows.count > 1)
            #expect(panel.rows.first?.text.contains("System Settings") == true, "\(panel.rows.map(\.text))")
            #expect(panel.rows.dropFirst().first?.text == "AllInOneIME Settings", "\(panel.rows.map(\.text))")
        }
    }

    @Test(arguments: [("de", "Einstellungen"), ("de", "einstellungen"), ("de", "Systemeinstellungen"),
                      ("de", "SYSTEMEINSTELLUNGEN"), ("fr", "Réglages"), ("fr", "réglages"), ("fr", "Réglages Système"),
                      ("ja", "設定"), ("ja", "システム設定"), ("zh-Hant", "設定"), ("zh-Hant", "系統設定"),
                      ("de", "settings"), ("de", "system settings"), ("de", "Einstellungen ")])
    func theInterfaceLanguagesNamesListSystemSettingsFirst(_ language: String, _ word: String) async {
        await withInterfaceLanguage(language) {
            let host = host()
            host.type("@" + word)
            expectOrder(host, "\(language) \(word)")
        }
    }

    @Test(arguments: [("shezhi", "设置"), ("xitongshezhi", "系统设置")])
    func theChineseWordsListSystemSettingsFirst(_ typed: String, _ word: String) async throws {
        try await withInterfaceLanguage("zh-Hans") {
            let composing = host(chinese: true)
            composing.type("@" + typed)
            #expect(composing.composer.oneAt?.text == word)
            expectOrder(composing, word)
            let panel = try #require(composing.panel)
            #expect(panel.rows.dropFirst().first?.text == "AllInOneIME 设置", "\(panel.rows.map(\.text))")
            composing.press(FakeHost.enter)
            #expect(composing.opened.count == 1 && composing.opened.first?.hasSuffix("/System Settings.app") == true)
            #expect(composing.settingsOpened.isEmpty && composing.document == "" && composing.panel == nil)

            let picked = host(chinese: true)
            picked.type("@" + typed + " ")
            #expect(picked.composer.oneAt?.text == word)
            expectOrder(picked, word)
        }
    }

    @Test func spacesAroundAWordChangeNothing() {
        for word in [" settings ", "  Setting  ", " system settings "] {
            let rows = OneAt.actions(OneAt.Input(text: word, commands: Command.builtins, mainLanguage: .english,
                                                 instant: { _ in [] }))
            #expect(isSystemSettings(rows.first), "\(word): \(rows.map(\.id))")
            #expect(rows.count > 1 && rows[1] == .command(.settings), "\(word): \(rows.map(\.id))")
        }
    }

    @Test func returnOpensSystemSettingsAndWritesNothing() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.document = "hello "
            host.type("@settings")
            host.press(FakeHost.enter)
            #expect(host.opened.count == 1 && host.opened.first?.hasSuffix("/System Settings.app") == true, "\(host.opened)")
            #expect(host.settingsOpened.isEmpty)
            #expect(host.document == "hello " && host.marked == "" && host.panel == nil && !host.composer.isComposing)
        }
    }

    @Test func downReturnOpensOurSettings() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@settings")
            host.press(FakeHost.down)
            host.press(FakeHost.enter)
            #expect(host.settingsOpened == [nil])
            #expect(host.opened.isEmpty)
            #expect(host.document == "" && host.marked == "" && host.panel == nil && !host.composer.isComposing)
        }
    }

    @Test func systemSettingsFoundByTheSearchIsListedOnce() async {
        await withInterfaceLanguage("en") {
            for instant in [[Self.systemApp], [Self.other("Settings Helper"), Self.systemApp],
                            [Self.other("Settings Helper"), Self.other("Setting Up")]] {
                let host = host(instant: instant)
                host.type("@settings")
                expectOrder(host, "\(instant.map(\.name))")
            }
        }
    }

    @Test func whatWasUsedBeforeDoesNotChangeTheOrder() async {
        await withInterfaceLanguage("en") {
            let much = Self.other("Settings Helper")
            var history = OpenHistory()
            for _ in 0..<50 { history.record(much.path) }
            let host = host(instant: [much, Self.systemApp], history: history)
            for _ in 0..<50 {
                host.composer.commandUsage.record("settings", in: Self.editor)
                host.composer.commandUsage.record("open", in: Self.editor)
            }
            host.type("@settings")
            expectOrder(host, "learned")
        }
    }

    @Test func ourOwnNameAndOurPagesStayAsTheyWere() async {
        await withInterfaceLanguage("en") {
            let ours = host()
            ours.type("@allinoneime")
            #expect(!isSystemSettings(ours.composer.oneAtRows.first), "\(ours.composer.oneAtRows.map(\.id))")

            let stats = host()
            stats.type("@stats")
            stats.press(FakeHost.enter)
            #expect(stats.settingsOpened == [.weekStats] && stats.opened.isEmpty)
        }
    }

    @Test func theStartOfTheWordStillRunsOurSettingsCommand() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@sett")
            #expect(host.composer.oneAtRows.first == .command(.settings), "\(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            #expect(host.settingsOpened == [nil] && host.opened.isEmpty && host.document == "")
        }
    }

    @Test func upFromTheFirstRowGoesToTheLastRow() async {
        await withInterfaceLanguage("en") {
            for typed in ["", "settings"] {
                let host = host()
                host.type("@" + typed)
                let count = host.composer.oneAtRows.count
                #expect(count > 1)
                host.press(FakeHost.up)
                #expect(host.composer.oneAtHighlighted == count - 1, "\(typed)")
                host.press(FakeHost.down)
                #expect(host.composer.oneAtHighlighted == 0, "\(typed)")
                #expect(host.settingsOpened.isEmpty)
            }
        }
    }
}
