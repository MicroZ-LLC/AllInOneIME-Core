import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PromiseReminder079SessionAcceptanceTests {
    typealias Session = PromiseReminder079Session

    @Test func tabAddsTheReminderOnceAndLeavesTheTextAlone() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.promise)
            #expect(r.reminders.added.isEmpty, "nothing is asked of Reminders when offering")
            let caret = r.host.caret
            r.takes()
            #expect(r.host.document == Session.promise && r.host.caret == caret)
            let added = r.reminders.added.first
            #expect(added?.title == "send you the quote")
            #expect(added?.due?.hour == 15 && added?.due?.minute == 0 && added?.hasTime == true)
            r.clock.advance(0.5)
            r.tabIsTheApps("one reminder for one Tab")
        }
    }

    @Test func aPromiseInChineseIsAddedTheSameWay() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered("我明天下午3点把报价发给你。")
            r.takes()
            #expect(r.reminders.added.first?.title == "把报价发给你")
            #expect(r.host.document == "我明天下午3点把报价发给你。")
        }
    }

    @Test(arguments: [".", "!", "。", "！"])
    func closingPunctuationOffersAtOnce(_ mark: String) async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type(Session.unfinished + mark)
            r.clock.advance(0.5)
            r.takes()
        }
    }

    @Test func anUnfinishedSentenceIsOfferedOnlyAfterTheRest() async {
        await withInterfaceLanguage("en") {
            let early = Session.rig()
            early.host.type(Session.unfinished)
            early.clock.advance(0.4)
            early.host.fireTimers { early.host.timerDelays[$0, default: 0] < 0.6 }
            early.tabIsTheApps("0.6 s have not passed")
            let rested = Session.rig()
            rested.offered(Session.unfinished)
            rested.takes()
        }
    }

    @Test func noRequestGoesOutWhileItShows() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type(Session.promise)
            r.autocomplete.pauseEnds()
            r.rest()
            #expect(r.model.requests.isEmpty)
            r.takes()
        }
    }

    @Test func anOrdinarySentenceLeavesTabToTheApp() async {
        await withInterfaceLanguage("en") {
            for text in ["I'll be out tomorrow.", "I won't send it tomorrow.", "He will send it tomorrow."] {
                let r = Session.rig()
                r.offered(text)
                r.tabIsTheApps("\(text)")
                #expect(r.host.document == text)
            }
        }
    }

    @Test func theNextKeyTakesItDown() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.promise)
            r.host.type(" ")
            r.clock.advance(0.1)
            r.tabIsTheApps("gone with the next key")
            #expect(r.reminders.added.isEmpty)
        }
    }

    @Test func itComesBackIfTheLineStillQualifies() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.unfinished)
            r.host.type(" sharp")
            r.rest()
            r.clock.advance(0.5)
            r.takes()
        }
    }

    @Test func notOfferedAgainForTheSameSentenceAfterTab() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.promise)
            r.takes()
            r.host.document = ""
            r.offered(Session.promise)
            r.tabIsTheApps("already added")
            #expect(r.reminders.added.count == 1)
            r.host.document = ""
            r.offered("I'll call you tomorrow.")
            r.takes()
        }
    }

    @Test func notOfferedAgainForTheSameSentenceAfterEsc() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.promise)
            #expect(r.host.press(FakeHost.escape))
            #expect(r.host.document == Session.promise)
            r.tabIsTheApps("waved away")
            r.host.document = ""
            r.offered(Session.promise)
            r.tabIsTheApps("the same sentence")
            r.host.document = ""
            r.offered("I'll call you tomorrow.")
            r.takes()
        }
    }

    @Test func commandZRightAfterTabNeverAddsAnotherOrChangesTheText() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.offered(Session.promise)
            r.takes()
            r.clock.advance(1)
            r.host.press(InlineAnswer079Session.undo)
            r.host.settle(timeout: 0.2) { false }
            #expect(r.reminders.added.count == 1 && r.host.document == Session.promise)
        }
    }

    @Test func aRefusalLeavesTheTextAsItWas() async {
        await withInterfaceLanguage("en") {
            let reminders = Session.Reminders()
            reminders.refuses = true
            let r = Session.rig(reminders: reminders)
            r.offered(Session.promise)
            r.takes()
            #expect(r.host.document == Session.promise)
        }
    }

    @Test func anInlineAnswerGoesFirst() async {
        await withInterfaceLanguage("en") {
            let r = Session.rig()
            r.host.type("I'll send the total tomorrow, 3+5=")
            #expect(r.host.ghost == "→ 8")
            r.clock.advance(0.5)
            #expect(r.host.press(FakeHost.tab))
            r.host.settle(timeout: 0.2) { false }
            #expect(r.reminders.added.isEmpty && r.host.document.hasSuffix("tomorrow, 8"))
        }
    }
}
