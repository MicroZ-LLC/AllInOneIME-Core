import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
@testable import AllInOneIMEText

@Suite(MacTerms())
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

    func host(instant: [SearchResult] = [], history: OpenHistory = OpenHistory(), chinese: Bool = false,
              interface: String? = nil) -> FakeHost {
        let engine = FakeEngine()
        engine.dictionary["shezhi"] = ["设置"]
        engine.dictionary["xitongshezhi"] = ["系统设置"]
        var config = Config.default
        config.uiLanguage = interface
        let settings = config
        var services = SessionServices(loadSettings: { settings })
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

    static let interfaceNames: [(String, String)] = [
        ("de", "Einstellungen"), ("de", "einstellungen"), ("de", "Systemeinstellungen"),
        ("de", "SYSTEMEINSTELLUNGEN"), ("fr", "Réglages"), ("fr", "réglages"), ("fr", "Réglages Système"),
        ("ja", "設定"), ("ja", "システム設定"), ("zh-Hant", "設定"), ("zh-Hant", "系統設定"),
        ("de", "settings"), ("de", "system settings"), ("de", "Einstellungen "),
        ("ko", "설정"), ("ko", "시스템 설정"), ("es", "Ajustes"), ("es", "Ajustes del Sistema"),
        ("pt-BR", "Ajustes do Sistema"),
    ]

    static func catalogTables() throws -> [String: [String: String]] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Localizable.xcstrings"))
        let catalog = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let strings = catalog?["strings"] as? [String: Any] ?? [:]
        var tables: [String: [String: String]] = [:]
        for (key, entry) in strings {
            let localizations = (entry as? [String: Any])?["localizations"] as? [String: Any] ?? [:]
            for (language, localization) in localizations {
                let unit = (localization as? [String: Any])?["stringUnit"] as? [String: Any]
                if let value = unit?["value"] as? String { tables[language, default: [:]][key] = value }
            }
        }
        return tables
    }

    static func checkInterfaceNames() throws {
        let tables = try catalogTables()
        UIText.useCatalog(tables, preferred: ["en"])
        var checked = 0
        for (language, word) in interfaceNames {
            UIText.choice = language
            let host = SettingsFromPanelAcceptanceTests().host(interface: language)
            host.type("@" + word)
            let rows = host.composer.oneAtRows
            let texts = host.panel?.rows.map(\.text) ?? []
            let system = tables[language]?["System Settings"]
            let ours = tables[language]?["AllInOneIME Settings"]
            var wrong: [String] = []
            if UIText.language != language { wrong.append("interface is \(UIText.language)") }
            if !SettingsFromPanelAcceptanceTests().isSystemSettings(rows.first) { wrong.append("first row") }
            if rows.count < 2 || rows[1] != .command(.settings) { wrong.append("second row") }
            if SettingsFromPanelAcceptanceTests().systemRows(rows) != 1 { wrong.append("System Settings rows") }
            if host.composer.oneAtHighlighted != 0 || host.panel?.highlighted != 0 { wrong.append("highlight") }
            if system == nil || texts.first?.contains(system ?? "") != true { wrong.append("first text") }
            if ours == nil || texts.dropFirst().first != ours { wrong.append("second text") }
            if !wrong.isEmpty { print("FAIL \(language) \(word): \(wrong) \(rows.map(\.id)) \(texts)") }
            checked += 1
        }
        print("CHECKED \(checked)")
        fflush(nil)
    }

    @Test func theInterfaceLanguagesNamesListSystemSettingsFirst() async throws {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            var platform = Platform.current
            platform.terms = .mac
            try Platform.$override.withValue(platform) { try SettingsFromPanelAcceptanceTests.checkInterfaceNames() }
        }
        let output = String(decoding: try #require(result).standardOutputContent, as: UTF8.self)
        let failures = output.split(separator: "\n").filter { $0.hasPrefix("FAIL") }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
        #expect(output.contains("CHECKED \(Self.interfaceNames.count)"), "\(output)")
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
            host.document = "hello\n"
            host.type("@settings")
            host.press(FakeHost.enter)
            #expect(host.opened.count == 1 && host.opened.first?.hasSuffix("/System Settings.app") == true, "\(host.opened)")
            #expect(host.settingsOpened.isEmpty)
            #expect(host.document == "hello\n" && host.marked == "" && host.panel == nil && !host.composer.isComposing)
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

    @Test func theStartOfTheWordOpensSystemSettingsAndOursIsSecond() async {
        await withInterfaceLanguage("en") {
            let first = host()
            first.type("@sett")
            expectOrder(first, "sett")
            first.press(FakeHost.enter)
            #expect(first.opened.count == 1 && first.opened.first?.hasSuffix("/System Settings.app") == true, "\(first.opened)")
            #expect(first.settingsOpened.isEmpty && first.document == "")

            let second = host()
            second.type("@sett")
            second.press(FakeHost.down)
            second.press(FakeHost.enter)
            #expect(second.settingsOpened == [nil] && second.opened.isEmpty && second.document == "")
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
