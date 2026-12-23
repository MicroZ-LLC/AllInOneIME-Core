import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct SettingsRowOnceAcceptanceTests {
    typealias Rows = SystemSettingsRowAcceptanceTests

    static let words = ["setting", "settings", "Settings", "设置"]

    static var ourApp: SearchResult {
        var result = SearchResult(name: "AllInOneIME Settings", path: "/Applications/AllInOneIME Settings.app")
        result.bundleID = "com.allinoneime.settings"
        return result
    }

    func isOurApp(_ action: OneAt.Action) -> Bool {
        guard case let .open(result) = action else { return false }
        return result.bundleID == Self.ourApp.bundleID
    }

    @Test(arguments: words)
    func ourSettingsAreListedOnceUnderSystemSettings(word: String) async {
        await withInterfaceLanguage("en") {
            let other = Rows.app("Settings Helper")
            let host = Rows().host(instant: [Self.ourApp, other])
            host.type("@" + word)
            let rows = host.composer.oneAtRows
            Rows().expectPinned(host, word)
            #expect(!rows.contains(where: isOurApp), "\(word): \(rows.map(\.id))")
            #expect(rows.contains(.open(other)), "\(word): another app's row went too: \(rows.map(\.id))")
            let texts = host.panel?.rows.map(\.text) ?? []
            #expect(texts.prefix(2) == ["Open System Settings", "AllInOneIME Settings"], "\(word): \(texts)")
            #expect(texts.filter { $0.contains("AllInOneIME Settings") }.count == 1, "\(word): \(texts)")
        }
    }

    @Test func theSecondRowOpensOurSettingsAndNotTheApp() async {
        await withInterfaceLanguage("en") {
            let host = Rows().host(instant: [Self.ourApp])
            host.type("@setting")
            host.press(FakeHost.down)
            host.press(FakeHost.enter)
            Rows().expectOnlyOurSettingsOpened(host, "setting")
        }
    }

    @Test(arguments: words)
    func theAppsRowStaysWhereOurCommandIsNotOffered(word: String) {
        let commands = Command.builtins.filter { $0 != .settings }
        let rows = OneAt.actions(OneAt.Input(text: word, commands: commands, instant: { _ in [Self.ourApp] }))
        #expect(Rows().isSystemSettings(rows.first), "\(rows.map(\.id))")
        #expect(rows.filter(isOurApp).count == 1, "\(rows.map(\.id))")
        #expect(!rows.contains(.command(.settings)))
    }

    @Test func theAppStaysListedForItsOwnName() async {
        await withInterfaceLanguage("en") {
            let host = Rows().host(instant: [Self.ourApp])
            host.type("@AllInOneIME")
            #expect(host.composer.oneAtRows.contains(where: isOurApp), "\(host.composer.oneAtRows.map(\.id))")
        }
    }

    func chineseHost(_ instant: [SearchResult]) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "zh-Hans"
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.programInstalled = { _ in true }
        services.instantResults = { _, _ in instant }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    @Test func inChineseASpaceStandsOnlyBeforeALatinName() async {
        await withInterfaceLanguage("zh-Hans") {
            let settings = chineseHost([])
            settings.type("@设置")
            #expect(settings.panel?.rows.first?.text == "打开系统设置", "\(settings.panel?.rows.map(\.text) ?? [])")
            for (name, text) in [("Safari", "打开 Safari"), ("微信", "打开微信")] {
                let host = chineseHost([Rows.app(name)])
                host.type("@" + name)
                #expect(host.panel?.rows.contains { $0.text == text } == true, "\(host.panel?.rows.map(\.text) ?? [])")
            }
        }
    }

    enum Attached: CaseIterable, Sendable {
        case screenshot, text
    }

    @Test(arguments: Attached.allCases, ["setting", "settings"])
    func withSomethingAttachedTheRowThatAsksStaysBeforeSystemSettings(attached: Attached, word: String) async {
        let field = FrontContextAcceptanceTests.Field(.init(nil), english: true, recognizer: FrontContextAcceptanceTests.Recognizer())
        field.type("@")
        if attached == .screenshot {
            field.host.clipboard = .image(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
            field.press(FakeHost.controlV)
            #expect(await field.settle { field.host.composer.attachment != nil && !field.host.composer.readingScreenshot })
        } else {
            field.host.composer.attachment = .copiedText("The invoice is due on Friday.")
        }
        field.type(word)
        let rows = field.host.composer.oneAtRows
        #expect(rows.first == .write(.question), "\(rows.map(\.id))")
        #expect(rows.dropFirst().first.map { Rows().isSystemSettings($0) } == true, "\(rows.map(\.id))")
        #expect(rows.dropFirst(2).first == .command(.settings), "\(rows.map(\.id))")
        #expect(field.host.composer.oneAtHighlighted == 0)
    }
}
