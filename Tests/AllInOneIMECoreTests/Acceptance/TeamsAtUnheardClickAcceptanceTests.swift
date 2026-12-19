import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// A click only the system reports ends the typed run (0.7.9, "teams-at-ax", pass B, items 6a and 6b of DESIGN.md; review-29.md
// bullets 1 and 2). Acceptance tests written by an author other than the fix's (AGENTS.md rule 11). The memory's own rule for
// 6a is in LastTypedRestoredTests.
//
// How the tests tell a run that is over from one that is believed: the Teams model (stale client), "hello" typed in an empty
// box, then ⌫ x5 and the magic key. With the run believed, ⌫ x5 take all of it out and the record knows what was before it (the
// start): the client's stale "o" ("h" where it lags one ⌫ behind) is a character ⌫ took out, the memory decides, the list opens. With the run over (a click moved
// the caret), the next key forgets it: ⌫ takes nothing in the record's eyes, the client's "o" stands as the field's own
// character, and the magic key types its own character after it, no list. The clicks are `world.button()`
// (`SessionServices.buttonUsedWithin`/`pointerUsedWithin` of the rig), never `SessionEvent.pointerDown`.
//
// 6a: run typed in Teams, focus away (`.blur`), a click only while away, focus back (`host.focus()`), a click only the system
// reports AFTER the return, the next key: the run is over (today it is still believed: the record kept for the return skips
// the check). Control: the click only while away: the record is kept, the list opens. The return's time is the session's
// clock (`ProcessInfo.systemUptime`, the one `LastTyped.endRun` uses); the tests take a few milliseconds between the events.
//
// Loop C (DESIGN.md P4): `endRun` discounts button use until `restoredAt + LastTyped.clickLetGo`: the button-up of the click that
// brought the focus back (within `clickLetGo` of the return) keeps the record (the 2026-12-18 rule); a click after the return that
// ends the run comes more than `clickLetGo` after it (the tests sleep on the real clock).
//
// 6b: `SessionServices.buttonUsedWithin` becomes `((_ seconds: TimeInterval) -> Bool)?`, default nil: a shell that cannot tell
// buttons from the wheel. `endRun` then asks `pointerUsedWithin` (`caretMayHaveMoved`). A shell with no button teller
// (`buttonUsedWithin = nil`), `pointerUsedWithin` true after a click the system reports, the next key: the run is over (today
// `= nil` does not compile, and a closure that says false never ends it). Control: with a button teller (the Mac's), wheel use
// alone (pointer true, button false) does not end the run.
@Suite(.serialized)
struct TeamsAtUnheardClickAcceptanceTests {
    typealias Magic = TeamsAt.Magic
    typealias Backspace = TeamsAt.Backspace
    typealias Typist = TeamsAt.Typist
    typealias Shows = TeamsAt.Shows

    /// When the wheel was last used, as a shell that tells the wheel apart from the buttons reports it.
    final class Wheel: @unchecked Sendable {
        private let at = Locked<TimeInterval?>(initialState: nil)
        func turn() { at.withLock { $0 = ProcessInfo.processInfo.systemUptime } }
        func used(within seconds: TimeInterval) -> Bool {
            at.withLock { $0.map { ProcessInfo.processInfo.systemUptime - $0 < seconds } ?? false }
        }
    }

    /// "hello" typed in an empty Teams-model box (English input).
    private func typed(_ field: Magic.Field, _ shows: Shows, trigger: String) throws -> Typist {
        let typist = try TeamsAt.typist(field, shows, trigger: trigger, input: .english)
        typist.type("hello")
        try #require(typist.host.document == "hello", "the premise: \(field), \(shows): \(typist.state)")
        return typist
    }

    /// ⌫ x5, then the magic key; whether the key typed its own character after what the client still tells of "hello" (the
    /// lagging client has shown four of the five ⌫: "h"): the run was over.
    private func endsWithItsOwn(_ typist: Typist, _ trigger: String) -> Bool {
        TeamsAt.backspace(5, in: typist)
        typist.magicKey()
        return TeamsAt.typedItsOwn(typist, trigger, .english) && typist.host.document.hasPrefix("h")
    }

    // MARK: - 6a

    /// A click only the system reports, made more than `LastTyped.clickLetGo` after the focus came back (real clock: one wait
    /// for all the keys): the run is over.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickAfterTheReturnEndsTheRun(field: Magic.Field, shows: Shows) throws {
        let typists = try Magic.allTriggers.map { trigger -> (String, Typist) in
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()  // while away
            typist.host.focus()
            return (trigger, typist)
        }
        Thread.sleep(forTimeInterval: LastTyped.clickLetGo + 0.1)
        for (trigger, typist) in typists {
            typist.rig.world.button()  // after the return and its grace, not heard as an event
            #expect(endsWithItsOwn(typist, trigger),
                    "\(field), \(shows): hello, away, a click, back, \(LastTyped.clickLetGo + 0.1) s, a click, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    /// Loop C (P4): the button-up of the click that brought the focus back (a button used right after the return, not heard as
    /// an event) keeps the record: the list opens (the run, taken out whole, is what the memory knows). Today the run is over.
    @Test(arguments: Backspace.reads, Shows.behind)
    func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheRecord(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()  // the mouse-down, while away (heard and left)
            typist.host.focus()
            typist.rig.world.button()  // the button-up, right after the return
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, away, a click, back, its button-up, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    /// Control: a click only while away leaves the record: the list opens (the run, taken out whole, is what the memory knows).
    @Test(arguments: Backspace.reads, Shows.behind)
    func aClickWhileAwayKeepsTheRecord(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.send(.blur)
            typist.rig.world.button()  // while away
            typist.host.focus()
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, away, a click, back, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    // MARK: - 6b

    /// A shell with no button teller (`buttonUsedWithin` nil), a click only the system reports (`pointerUsedWithin`): the
    /// next key ends the run.
    @Test(arguments: Backspace.reads, Shows.behind)
    func noButtonTellerAClickTheSystemReportsEndsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.host.session.services.buttonUsedWithin = nil
            typist.rig.world.button()
            #expect(endsWithItsOwn(typist, trigger), "\(field), \(shows): hello, a click (no button teller), ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    /// Control: with a button teller (the Mac's), wheel use alone (pointer true, button false) does not end the run: the list
    /// opens.
    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonTellerTheWheelAloneKeepsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            let wheel = Wheel()
            typist.host.session.services.buttonUsedWithin = { _ in false }
            typist.host.session.services.pointerUsedWithin = { wheel.used(within: $0) }
            wheel.turn()
            TeamsAt.backspace(5, in: typist)
            typist.magicKey()
            #expect(typist.listOpen, "\(field), \(shows): hello, the wheel, ⌫ x5 \(trigger): \(typist.state)")
        }
    }

    /// Control: with a button teller, a button used since ends it (the Mac, as before).
    @Test(arguments: Backspace.reads, Shows.behind)
    func aButtonTellerAButtonEndsTheRun(field: Magic.Field, shows: Shows) throws {
        for trigger in Magic.allTriggers {
            let typist = try typed(field, shows, trigger: trigger)
            typist.rig.world.button()
            #expect(endsWithItsOwn(typist, trigger), "\(field), \(shows): hello, a click (button teller), ⌫ x5 \(trigger): \(typist.state)")
        }
    }
}
