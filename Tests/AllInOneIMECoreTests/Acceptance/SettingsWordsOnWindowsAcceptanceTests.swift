import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore
@testable import AllInOneIMEText

struct WindowsTerms: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> WindowsTerms? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        var platform = Platform.current
        platform.terms = .windows
        try await Platform.$override.withValue(platform) { try await function() }
    }
}

@Suite(WindowsTerms())
struct SettingsWordsOnWindowsAcceptanceTests {
    typealias Rows = SystemSettingsRowAcceptanceTests
    typealias Words = SettingsFromPanelAcceptanceTests

    let rows = Rows()

    static func startMenuItem(_ name: String, bundleID: String? = nil) -> SearchResult {
        var result = SearchResult(name: name, path: #"C:\ProgramData\Microsoft\Windows\Start Menu\Programs\"# + name + ".lnk")
        result.bundleID = bundleID
        return result
    }

    @Test(arguments: ["setting", "settings", "system settings", "SETTINGS", "Settings", "System Settings", "setting ", "set", "sett",
                      "Sett", "设置", "系统设置"])
    func theSystemsSettingsIsFirstAndOursSecond(_ typed: String) async throws {
        try await withInterfaceLanguage("en") {
            let listed = rows.host(instant: [Self.startMenuItem("Setapp")])
            listed.type("@" + typed)
            rows.expectPinned(listed, typed)
            let panel = try #require(listed.panel)
            #expect(panel.rows.prefix(2).map(\.text) == ["Open System Settings", "AllInOneIME Settings"], "\(panel.rows.map(\.text))")
            #expect(panel.rows.first?.comment == "app · @open", "\(panel.rows.map(\.comment))")
            #expect(panel.highlighted == 0 && panel.showsSettings)

            for way in Rows.Way.allCases {
                let first = rows.host()
                first.type("@" + typed)
                rows.take(0, way, in: first)
                rows.expectOnlySystemSettingsOpened(first, "\(typed) \(way)")

                let second = rows.host()
                second.type("@" + typed)
                rows.take(1, way, in: second)
                rows.expectOnlyOurSettingsOpened(second, "\(typed) \(way) second")
            }
        }
    }

    @Test(arguments: ["sys", "system", "system se", "系统", "设", "tting", "allinoneime"])
    func textThatPinsNothingOnTheMacPinsNothingHere(_ typed: String) async {
        func listed() -> [String] {
            let host = rows.host(instant: [Self.startMenuItem("Setapp")])
            host.type("@" + typed)
            return rows.ids(host.composer.oneAtRows)
        }
        await withInterfaceLanguage("en") {
            var platform = Platform.current
            platform.terms = .mac
            let onTheMac = Platform.$override.withValue(platform, operation: listed), here = listed()
            #expect(here == onTheMac, "\(typed)")
            #expect(!here.contains("system"), "\(typed): \(here)")
        }
    }

    @Test func theRowIsAnAppWithoutABundleID() async throws {
        for (language, text, comment) in [("en", "System Settings", "app"), ("zh-Hans", "系统设置", "应用")] {
            try await withInterfaceLanguage(language) {
                var input = OneAt.Input(text: "settings", commands: Command.builtins)
                input.language = language
                guard case let .open(result)? = OneAt.actions(input).first else {
                    Issue.record("\(language): no row that opens")
                    return
                }
                #expect(result.path == "ms-settings:" && result.path == OneAt.windowsSettingsPath)
                #expect(result.bundleID == nil && result.webURL == nil, "\(language)")
                let row = SessionText.openRow(result, language: language, terms: .windows)
                #expect(row.text == text && row.comment == comment, "\(language): \(row)")
            }
        }
    }

    @Test(arguments: [("shezhi", "设置"), ("xitongshezhi", "系统设置")])
    func pinyinListsBothInChinese(_ typed: String, _ word: String) async throws {
        try await withInterfaceLanguage("zh-Hans") {
            for picks in ["", " "] {
                let host = Words().host(chinese: true, interface: "zh-Hans")
                host.type("@" + typed + picks)
                #expect(host.composer.oneAt?.text == word)
                rows.expectPinned(host, typed + picks)
                let panel = try #require(host.panel)
                #expect(panel.rows.prefix(2).map(\.text) == ["打开系统设置", "AllInOneIME 设置"], "\(panel.rows.map(\.text))")
                #expect(panel.rows.first?.comment == "应用 · @open", "\(panel.rows.map(\.comment))")
                host.press(FakeHost.enter)
                rows.expectOnlySystemSettingsOpened(host, document: "", typed + picks)
            }
        }
    }

    static func checkInterfaceNames() throws {
        let tables = try Words.catalogTables()
        UIText.useCatalog(tables, preferred: ["en"])
        for (language, word) in Words.interfaceNames {
            UIText.choice = language
            let host = Words().host(interface: language)
            host.type("@" + word)
            let listed = host.composer.oneAtRows, texts = host.panel?.rows.map(\.text) ?? []
            let system = try #require(tables[language]?["System Settings"]), ours = tables[language]?["AllInOneIME Settings"]
            let right = Rows().isSystemSettings(listed.first) && listed.dropFirst().first == .command(.settings)
                && listed.filter(Rows().isSystemSettings).count == 1 && host.composer.oneAtHighlighted == 0
                && texts.first?.contains(system) == true && texts.dropFirst().first == ours
            if !right { print("FAIL \(language) \(word): \(listed.map(\.id)) \(texts)") }
        }
        print("CHECKED \(Words.interfaceNames.count)")
        fflush(nil)
    }

    @Test func theInterfaceLanguagesWordsListBoth() async throws {
        let result = await #expect(processExitsWith: .success, observing: [\.standardOutputContent]) {
            try Rows.onPC { try SettingsWordsOnWindowsAcceptanceTests.checkInterfaceNames() }
        }
        let output = String(decoding: try #require(result).standardOutputContent, as: UTF8.self)
        let failures = output.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("FAIL") }
        #expect(failures.isEmpty, "\(failures.joined(separator: "\n"))")
        #expect(output.contains("CHECKED \(Words.interfaceNames.count)"), "\(output)")
    }

    @Test func theBareListIsAsOnTheMac() async throws {
        try await rows.theBareListHasSystemSettingsWhereOurCommandWas()
        try await rows.theBareListsRowSaysOpenSystemSettingsAndNoneIsNamedForOurs()
        for way in Rows.Way.allCases { try await rows.everyWayToTakeTheBareListsRowOpensSystemSettings(way) }
        try await rows.theBareListInChineseModeOpensSystemSettingsToo()
        try await rows.theBareListOverASelectionWithoutAIHasSystemSettingsToo()
        try await rows.deletingWhatWasTypedBringsTheBareListsRowBack()
    }

    @Test(arguments: ["s", "se"])
    func oneOrTwoLettersAreAsOnTheMac(_ typed: String) async throws {
        for chinese in [false, true] { try await rows.fewerLettersPinNothing(typed, chinese: chinese) }
        try await rows.withFewerLettersTheOtherRowsStayInTheirOrder(typed)
        rows.spotlightsSystemSettingsAboveOrBelowOurCommandMakesOneRow(typed)
        try await rows.openingItWithOneLetterMakesItClimb()
    }

    @Test func theUsersOwnCommandsAndOtherTextAreAsOnTheMac() async throws {
        for typed in ["tting", "ings", "etti"] {
            try await rows.textThatFindsOurCommandButIsNoStartOfASettingsWordLeavesItAsItIs(typed)
        }
        try await rows.aCommandOfTheUsersThatIsFirstStaysFirst()
        try await rows.aCommandOfTheUsersThatIsNotFirstFollowsBothSettings()
        rows.anAppThatIsFirstStaysFirst()
        await rows.threeLettersInChineseModePinToo()
    }

    @Test(arguments: ["setting", "settings", "设置", "sett"])
    func theStartMenusShortcutOfOurSettingsIsNotListedASecondTime(_ typed: String) async {
        await withInterfaceLanguage("en") {
            let ours = Self.startMenuItem("AllInOneIME Settings", bundleID: Updater.settingsBundleID)
            let other = Self.startMenuItem("Settings Helper")
            let host = rows.host(instant: [ours, other])
            host.type("@" + typed)
            rows.expectPinned(host, typed)
            #expect(!host.composer.oneAtRows.contains(.open(ours)), "\(host.composer.oneAtRows.map(\.id))")
            #expect(host.composer.oneAtRows.contains(.open(other)), "\(host.composer.oneAtRows.map(\.id))")
            #expect(host.panel?.rows.filter { $0.text.contains("AllInOneIME Settings") }.count == 1)
        }
    }

    @Test(arguments: ["", "s", "set", "settings", "stats", "12*3", "zzqxv", "please move the meeting to friday"])
    func theGearOpensOurSettingsNeverTheSystems(_ typed: String) async throws {
        try await withInterfaceLanguage("en") {
            for chinese in [false, true] {
                let host = rows.host(chinese: chinese)
                host.type("@" + typed)
                try #require(host.panel?.showsSettings == true, "\(typed), chinese \(chinese)")
                let effects = host.composer.openSettings()
                #expect(effects.contains(.openSettings), "\(typed), chinese \(chinese): \(effects)")
                #expect(!effects.contains { if case .open = $0 { true } else { false } }, "\(typed), chinese \(chinese): \(effects)")
                #expect(!host.composer.isComposing, "\(typed), chinese \(chinese)")
            }
        }
    }

    @Test func theGearDoesNothingWithoutTheMagicKeysPanel() async {
        await withInterfaceLanguage("en") {
            for typed in ["", "nihao", "@question "] {
                let host = rows.host(chinese: true)
                host.type(typed)
                #expect(host.panel?.showsSettings != true, "\(typed)")
                let draft = host.composer.draft, composing = host.composer.isComposing
                #expect(host.composer.openSettings().isEmpty, "\(typed)")
                #expect(host.composer.draft == draft && host.composer.isComposing == composing, "\(typed)")
            }
        }
    }
}
