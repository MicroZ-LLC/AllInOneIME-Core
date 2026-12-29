import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct InlineAnswer079KeysAcceptanceTests {
    typealias Session = InlineAnswer079Session

    @Test func itShowsOnTheKeyThatCompletesItWithNoRequest() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5")
            #expect(r.host.ghost == nil)
            r.host.type("=")
            #expect(r.host.ghost == "→ 8", "no timer fired")
            r.pauseEnds()
            #expect(r.host.ghost == "→ 8" && r.model.requests.isEmpty)
            #expect(r.host.document == "3+5=")
        }
    }

    @Test(arguments: [("23 * 17 =", "→ 391", "391"), ("5 miles", " (8 km)", "5 miles (8 km)")])
    func tabPutsItIn(_ typed: String, _ answer: String, _ document: String) async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Session.showsAndTakes(r, typed, answer)
            #expect(r.host.document == document && r.host.ghost == nil)
        }
    }

    @Test func nothingOfItIsCountedInTheAutocompleteStatistics() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            Session.showsAndTakes(r, "3+5=", "→ 8")
            r.host.press(Session.undo)
            r.host.type(" 2+2=")
            r.host.press(FakeHost.escape)
            let metrics = r.store.metrics
            #expect(metrics.asked == 0 && metrics.shown == 0 && metrics.accepted == 0 && metrics.dismissed == 0, "\(metrics)")
            #expect(metrics.undone == 0 && metrics.acceptedCharacters == 0 && metrics.cloudInputTokens == 0, "\(metrics)")
        }
    }

    @Test func aTabRightAsItAppearsIsTheApps() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.clock.advance(0.05)
            #expect(!r.host.press(FakeHost.tab))
            #expect(r.host.ghost == nil && r.host.document == "3+5=")
        }
    }

    @Test func escMeansNotThisOne() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            #expect(r.host.press(FakeHost.escape))
            #expect(r.host.ghost == nil && r.host.document == "3+5=")
            r.host.press(Session.delete)
            r.host.document = "3+5"
            r.host.type("=")
            #expect(r.host.ghost == nil, "the one waved away")
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.tab), "Tab is the app's")
        }
    }

    @Test func typingOnTakesItDownAndTheKeysGoWhereTheyWould() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.host.type(" and")
            #expect(r.host.ghost == nil && r.host.document == "3+5= and")
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.tab))
            #expect(r.host.document == "3+5= and")
        }
    }

    @Test func aKeyThatIsNotForItGoesOnToTheApp() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.right))
            #expect(r.host.ghost == nil && r.host.document == "3+5=")
        }
    }

    @Test func aShellThatCouldNotShowItLeavesTabToTheApp() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.host.send(.ghostNotShown("→ 8"))
            #expect(r.host.ghost == nil)
            r.clock.advance(0.5)
            #expect(!r.host.press(FakeHost.tab))
            #expect(r.host.document == "3+5=")
        }
    }

    @Test func commandZAfterTabGoesToTheAppAndItIsNotTaken() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            for number in 1...9 { #expect(Session.notTaken(r, "\(number)+1=") != nil) }
            r.host.document = ""
            r.host.focus()
            Session.showsAndTakes(r, "20+1=", "→ 21")
            r.clock.advance(1)
            #expect(!r.host.press(Session.undo), "the app undoes it")
            r.host.document = ""
            r.host.focus()
            r.host.type("30+1=")
            #expect(r.host.ghost == nil, "ten in a row not taken")
        }
    }

    @Test func noAIProviderIsNeeded() async {
        await withInterfaceLanguage("en") {
            let settings = Session.Settings(), model = CloudModel()
            let r = Session.rig(settings, model: model) { $0.converter = model.converter(signedIn: false) { settings.config } }
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.pauseEnds()
            #expect(r.host.ghost == "→ 8" && r.host.noticeAlone == nil && model.requests.isEmpty)
        }
    }

    @Test func withNoAnswerAutocompleteWorksAsBefore() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("Hello wor")
            #expect(r.host.ghost == nil)
            r.pauseEnds(expecting: "x")
            #expect(r.host.ghost == "ld, how are you?" && r.model.requests.count == 1)
        }
    }
}
