import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswer079WhereAcceptanceTests {
    typealias Session = InlineAnswer079Session

    static func silent(_ r: Session.Rig, _ why: Comment) {
        r.host.type("3+5=")
        #expect(r.host.ghost == nil, why)
        r.pauseEnds()
        #expect(r.host.ghost == nil && r.model.requests.isEmpty, why)
        r.clock.advance(0.5)
        #expect(!r.host.press(FakeHost.tab), why)
        #expect(r.host.document == "3+5=", why)
    }

    @Test func notWithTheSwitchOff() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            settings.config.autocomplete = false
            Self.silent(Session.rig(settings), "switch off")
        }
    }

    @Test func switchingItOffTakesTheAnswersAway() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            let r = Session.rig(settings)
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            settings.config.autocomplete = false
            r.host.send(.configChanged)
            r.host.document = ""
            r.host.focus()
            Self.silent(r, "switched off")
        }
    }

    @Test(arguments: [
        "com.apple.Terminal", "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.1password.1password", "com.microsoft.rdc.macos",
        "com.example.quiet", "com.example.off",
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
            let elsewhere = Session.rig { $0.secureInputActive = { true } }
            Self.silent(elsewhere, "secure input")
        }
    }

    @Test func notInsideACommand() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.press(FakeHost.at)
            r.host.type("3+5=")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func notWhilePinyinIsComposed() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            settings.config.setOrder([Language.chinese, .english])
            let r = Session.rig(settings)
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.host.type("ni")
            #expect(r.host.ghost == nil)
        }
    }

    @Test func onlyAtTheEndOfTheLine() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.document = "3+5 apples"
            r.host.caretOffset = 3
            r.host.type("=")
            #expect(r.host.document == "3+5= apples" && r.host.ghost == nil)
            let next = Session.rig()
            next.host.document = "3+5\napples"
            next.host.caretOffset = 3
            next.host.type("=")
            #expect(next.host.document == "3+5=\napples" && next.host.ghost == "→ 8")
        }
    }

    @Test func tenNotTakenStopThatKindInThatAppOnly() async {
        await withInterfaceLanguage("en") {
            let store = AutocompleteStore()
            let r = Session.rig(store: store)
            Session.stopSums(r)
            #expect(Session.notTaken(r, "40+1=") == nil, "stopped")
            #expect(Session.notTaken(r, "5 miles") == " (8 km)", "another kind")
            #expect(!store.stopped(in: "com.example.editor") && store.metrics.stoppedApps == 0, "Autocomplete itself goes on")
            let other = Session.rig(app: "com.example.other", store: store)
            #expect(Session.notTaken(other, "3+5=") == "→ 8", "another app")
        }
    }

    @Test func oneTakenStartsTheCountAgain() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...9 { #expect(Session.notTaken(r, "\(number)+1=") != nil) }
            r.host.document = ""
            r.host.focus()
            Session.showsAndTakes(r, "20+1=", "→ 21")
            for number in 30...38 { #expect(Session.notTaken(r, "\(number)+1=") != nil) }
            #expect(Session.notTaken(r, "50+1=") == "→ 51", "only nine since the one taken, then the tenth")
            #expect(Session.notTaken(r, "60+1=") == nil)
        }
    }

    @Test func turningAutocompleteOffAndOnStartsOver() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings()
            let store = AutocompleteStore()
            let r = Session.rig(settings, store: store)
            Session.stopSums(r)
            #expect(Session.notTaken(r, "40+1=") == nil)
            _ = AIConfig.apply([.autocomplete(false)], to: &settings.config)
            r.host.send(.configChanged)
            r.host.focus()
            _ = AIConfig.apply([.autocomplete(true)], to: &settings.config)
            r.host.send(.configChanged)
            #expect(Session.notTaken(r, "41+1=") == "→ 42")
        }
    }
}
