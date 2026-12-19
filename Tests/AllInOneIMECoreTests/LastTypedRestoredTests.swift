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

    /// A click only the system reports AFTER the return (at 10.5; back at 10): the run is over, the old end isn't believed.
    @Test func aClickAfterTheReturnEndsTheRun() {
        var typed = Self.comeBack(at: 10)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 10.5, now: 11), now: 11)
        #expect(typed.runEnd == nil && typed.character == nil, "the run is still believed after a click made after the return: \(typed)")
        #expect(world.asked.count == 1 && abs(world.asked[0] - 1) < 1e-9,
                "asked about \(world.asked) seconds, expected the time since the return (1)")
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
