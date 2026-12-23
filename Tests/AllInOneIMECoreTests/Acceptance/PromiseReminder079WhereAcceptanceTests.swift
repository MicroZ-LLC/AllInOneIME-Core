import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PromiseReminder079WhereAcceptanceTests {
    typealias Session = PromiseReminder079Session

    static func silent(_ r: Session.Rig, _ why: Comment) {
        r.offered(Session.promise)
        r.tabIsTheApps(why)
        #expect(r.reminders.added.isEmpty, why)
    }

    static func shownThenTypedPast(_ r: Session.Rig, _ number: Int) {
        r.freshField()
        r.offered("I'll send report \(number) tomorrow.")
        r.host.type("x")
    }

    static func isOffered(_ r: Session.Rig, _ number: Int) -> Bool {
        r.freshField()
        r.offered("I'll send report \(number) tomorrow.")
        return r.host.press(FakeHost.tab)
    }

    @Test func notWithTheSwitchOff() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            settings.config.autocomplete = false
            Self.silent(Session.rig(settings), "switch off")
        }
    }

    @Test func switchingItOffTakesTheOfferAway() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            let r = Session.rig(settings)
            r.offered(Session.promise)
            settings.config.autocomplete = false
            r.host.send(.configChanged)
            r.tabIsTheApps("switched off")
        }
    }

    @Test(arguments: [
        "com.apple.Terminal", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.1password.1password",
        "com.microsoft.rdc.macos", "com.example.quiet", "com.example.off",
    ])
    func neverInABlockedApp(_ app: String) async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            settings.config.appProfiles = ["com.example.quiet": AppProfile(noAI: true),
                                           "com.example.off": AppProfile(autocomplete: false)]
            let r = Session.rig(settings, app: app)
            if app == "com.apple.Terminal" {
                r.host.terminal = true
                r.host.focus()
            }
            Self.silent(r, "\(app)")
        }
    }

    @Test func neverInASecureOrPasswordField() async {
        await withInterfaceLanguage("en") {
            let secure = Session.rig()
            secure.host.secure = true
            secure.host.focus()
            Self.silent(secure, "secure field")
            let password = Session.rig()
            password.host.passwordField = true
            password.host.focus()
            Self.silent(password, "password field")
            Self.silent(Session.rig { $0.secureInputActive = { true } }, "secure input")
        }
    }

    @Test func notInsideACommand() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.press(FakeHost.at)
            r.host.type(Session.promise)
            r.rest()
            #expect(r.host.offer == nil)
        }
    }

    @Test func tabInANamedCommandAddsNoReminder() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.press(FakeHost.at)
            r.host.type("translate " + Session.promise)
            r.rest()
            #expect(r.host.offer == nil)
            r.clock.advance(0.5)
            r.host.press(FakeHost.tab)
            r.host.settle(timeout: 0.2) { false }
            #expect(r.reminders.added.isEmpty)
        }
    }

    @Test func onlyAtTheEndOfTheLine() async {
        await withInterfaceLanguage("en") {
            let middle = Session.rig()
            middle.host.document = " and more"
            middle.host.caretOffset = 0
            Self.silent(middle, "text follows on the line")
            let above = Session.rig()
            above.host.document = "\nmore"
            above.host.caretOffset = 0
            above.offered(Session.promise)
            above.takes()
        }
    }

    @Test func fiveNotTakenStopItInThatAppOnly() async {
        await withInterfaceLanguage("en") {
            let store = AutocompleteStore()
            let r = Session.rig(store: store)
            for number in 1...5 { Self.shownThenTypedPast(r, number) }
            #expect(!Self.isOffered(r, 6), "stopped")
            #expect(r.reminders.added.isEmpty)
            let other = Session.rig(app: "com.example.other", store: store)
            #expect(Self.isOffered(other, 7), "another app")
        }
    }

    @Test func theFifthIsStillOffered() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...4 { Self.shownThenTypedPast(r, number) }
            #expect(Self.isOffered(r, 5))
        }
    }

    @Test func oneTakenStartsTheCountAgain() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...4 { Self.shownThenTypedPast(r, number) }
            #expect(Self.isOffered(r, 5))
            for number in 6...9 { Self.shownThenTypedPast(r, number) }
            #expect(Self.isOffered(r, 10))
        }
    }

    @Test func turningAutocompleteOffAndOnStartsOver() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            let r = Session.rig(settings)
            for number in 1...5 { Self.shownThenTypedPast(r, number) }
            #expect(!Self.isOffered(r, 6))
            _ = AIConfig.apply([.autocomplete(false)], to: &settings.config)
            r.host.send(.configChanged)
            r.host.focus()
            _ = AIConfig.apply([.autocomplete(true)], to: &settings.config)
            r.host.send(.configChanged)
            #expect(Self.isOffered(r, 7))
        }
    }
}
