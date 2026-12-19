import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// `LastTyped` when the focus comes back to the app whose record was kept (`blurred(app:keeping:)`, `focused(app:at:)`), 0.7.9
// "teams-at-ax", pass B, item 6a (review-29.md, bullet 1; DESIGN.md "Item 6a"). Unit tests, outside Acceptance, with explicit
// times; the session-level reproduction is TeamsAtUnheardClickAcceptanceTests.
//
// The spec: `focused(app:)` becomes `focused(app:at:)`, `at` the time the focus came back. Where the record comes back
// (`restored`), the next key's `endRun(moved:now:)` discounts only the mouse-button use before that time: it asks
// `moved(now - max(time + ownClick, restoredAt))`, so a click made only after the return (one only the system reports)
// ends the run, and a click made only while away leaves the record (the control). Today `endRun` asks nothing at all after a
// return (the run is kept whatever was clicked).
// Loop C (DESIGN.md P4): the button-up of the click that brought the focus back is not "a click after the return": `endRun`
// discounts button use until `restoredAt + LastTyped.clickLetGo` (`since = now - max(time + ownClick, restoredAt + clickLetGo)`),
// the 2026-12-18 rule. A click after the return that ends the run comes more than `clickLetGo` after it.
@Suite(.serialized)
struct LastTypedRestoredTests {
    static let app = "com.microsoft.teams2"

    /// "hello" typed at 1, the focus away (the record kept for `app`) and back at `returned`.
    static func comeBack(at returned: TimeInterval) -> LastTyped {
        var typed = LastTyped()
        for character in "hello" { typed.answered(k(String(character)), passedOn: true, inserted: nil, at: 1) }
        typed.blurred(app: app, keeping: true)
        typed.focused(app: app, at: returned)
        return typed
    }

    /// The seconds `moved` was asked about, and whether a mouse button was last used at `button` (`now - button < seconds`).
    final class World {
        var asked: [TimeInterval] = []
        func buttonUsed(at button: TimeInterval, now: TimeInterval) -> (TimeInterval) -> Bool {
            { [self] seconds in
                asked.append(seconds)
                return now - button < seconds
            }
        }
    }

    /// A click only the system reports AFTER the return, more than `clickLetGo` after it (back at 10, the click at 11.5): the
    /// run is over, the old end isn't believed; `moved` is asked about the time since the return's grace ended (11 to 12: 1).
    @Test func aClickAfterTheReturnEndsTheRun() {
        var typed = Self.comeBack(at: 10)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 11.5, now: 12), now: 12)
        #expect(typed.runEnd == nil && typed.character == nil, "the run is still believed after a click made after the return: \(typed)")
        #expect(world.asked.count == 1 && abs(world.asked[0] - 1) < 1e-9,
                "asked about \(world.asked) seconds, expected the time since the return plus \(LastTyped.clickLetGo) s (1)")
    }

    /// Loop C (P4): the button-up of the click that brought the focus back, within `clickLetGo` after the return (back at 10, the
    /// button at 10.5, the key at 11), keeps the record. Today the run is forgotten (`run: []`).
    @Test func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 10.5, now: 11), now: 11)
        #expect(typed.runEnd == "o" && typed.character == "o", "the returning click's button-up ended the run: \(typed)")
    }

    /// Loop C (P4): the same with the key later (the button at 10.5, the key at 10.9, still within the grace).
    @Test func aButtonUpLateInTheGraceKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 10.8, now: 10.9), now: 10.9)
        #expect(typed.runEnd == "o", "a button used within \(LastTyped.clickLetGo) s of the return ended the run: \(typed)")
    }

    /// Loop C (P4), the edge: a click just after the grace (back at 10, the click at 11.2, the key at 11.5) ends the run.
    @Test func aClickJustAfterTheGraceEndsTheRun() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 11.2, now: 11.5), now: 11.5)
        #expect(typed.runEnd == nil, "a click after the grace did not end the run: \(typed)")
    }

    /// Control: a click only while away (at 5; back at 10) leaves the record, as before.
    @Test func aClickWhileAwayKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 5, now: 11), now: 11)
        #expect(typed.runEnd == "o" && typed.character == "o", "a click made while away ended the run: \(typed)")
    }

    /// Control: nothing clicked at all (back at 10, the last button use long ago): kept.
    @Test func noClickKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: { _ in false }, now: 11)
        #expect(typed.runEnd == "o", "\(typed)")
    }

    /// The return is discounted once: the key after the first one asks as any key does (since the run's last character).
    @Test func theReturnIsDiscountedOnlyForTheNextKey() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: { _ in false }, now: 11)
        typed.answered(k("x"), passedOn: true, inserted: nil, at: 11)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 11.5, now: 12), now: 12)
        #expect(typed.runEnd == nil, "a click after the second key didn't end the run: \(typed)")
    }
}
