import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct SelectionNeedsPermissionTests {
    private static let hint = "Can't read the selected text: allow AllInOneIME in System Settings → Privacy & Security → Accessibility"

    private func field(allowed: Bool, selected: Bool = true, useSelection: Bool = true, noAIIn app: String? = nil) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.useSelection = useSelection
        if let app { config.appProfiles = [app: AppProfile(noAI: true)] }
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.frontContextAllowed = { allowed }
        let host = FakeHost(services: services)
        host.readsWhatIsWanted = true
        host.cannotTellPasswordField = true
        host.document = selected ? "hello there" : ""
        host.selection = selected ? 0..<11 : nil
        app.map { host.app = $0 }
        host.focus()
        host.composer.setInputMode(.english)
        host.press(FakeHost.at)
        return host
    }

    private func notice(_ host: FakeHost) -> String? { host.session.notice }

    @Test(arguments: ["translate", "improve"])
    func pickingACommandOnSelectedTextItMayNotReadSaysWhatToAllow(_ name: String) async {
        await withInterfaceLanguage("en") {
            let host = field(allowed: false)
            host.type(name)
            host.press(FakeHost.enter)
            #expect(notice(host) == Self.hint, "\(host.composer.draft): \(String(describing: notice(host)))")
            #expect(host.document == "hello there")
        }
    }

    @Test func runningTheEmptyCommandSaysItAgain() async {
        await withInterfaceLanguage("en") {
            let host = field(allowed: false)
            host.type("translate")
            host.press(FakeHost.tab)
            host.session.showNothing()
            host.press(FakeHost.enter)
            #expect(notice(host) == Self.hint, "\(String(describing: notice(host)))")
        }
    }

    @Test func withThePermissionOrWithoutASelectionNothingIsSaidAboutIt() async {
        await withInterfaceLanguage("en") {
            for host in [field(allowed: true), field(allowed: false, selected: false), field(allowed: false, useSelection: false)] {
                host.type("translate")
                host.press(FakeHost.tab)
                #expect(notice(host) == nil, "\(String(describing: notice(host)))")
                host.press(FakeHost.enter)
                #expect(notice(host) != Self.hint)
            }
        }
    }

    @Test func anAppWithNoAIIsNotAskedForAPermissionThatWouldNotHelp() async {
        await withInterfaceLanguage("en") {
            let host = field(allowed: false, noAIIn: "com.example.bank")
            host.type("translate")
            host.press(FakeHost.tab)
            #expect(notice(host) != Self.hint)
            host.press(FakeHost.enter)
            #expect(notice(host) != Self.hint)
        }
    }
}

private extension InputSession {
    func showNothing() { _ = endNotice(notice ?? "") }
}
