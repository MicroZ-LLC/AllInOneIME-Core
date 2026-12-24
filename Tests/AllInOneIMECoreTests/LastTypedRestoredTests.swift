import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct LastTypedRestoredTests {
    static let app = "com.microsoft.teams2"

    static func comeBack(at returned: TimeInterval) -> LastTyped {
        var typed = LastTyped()
        for character in "hello" { typed.answered(k(String(character)), passedOn: true, inserted: nil, at: 1) }
        typed.blurred(app: app, keeping: true)
        typed.focused(app: app, at: returned)
        return typed
    }

    final class World {
        var asked: [TimeInterval] = []
        func buttonUsed(at button: TimeInterval, now: TimeInterval) -> (TimeInterval) -> Bool {
            { [self] seconds in
                asked.append(seconds)
                return now - button < seconds
            }
        }
    }

    @Test func aClickAfterTheReturnEndsTheRun() {
        var typed = Self.comeBack(at: 10)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 11.5, now: 12), now: 12)
        #expect(typed.runEnd == nil && typed.character == nil, "the run is still believed after a click made after the return: \(typed)")
        #expect(world.asked.count == 1 && abs(world.asked[0] - 1) < 1e-9,
                "asked about \(world.asked) seconds, expected the time since the return plus \(LastTyped.clickLetGo) s (1)")
    }

    @Test func theButtonUpOfTheClickThatBroughtTheFocusKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 10.5, now: 11), now: 11)
        #expect(typed.runEnd == "o" && typed.character == "o", "the returning click's button-up ended the run: \(typed)")
    }

    @Test func aButtonUpLateInTheGraceKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 10.8, now: 10.9), now: 10.9)
        #expect(typed.runEnd == "o", "a button used within \(LastTyped.clickLetGo) s of the return ended the run: \(typed)")
    }

    @Test func aClickJustAfterTheGraceEndsTheRun() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: World().buttonUsed(at: 11.2, now: 11.5), now: 11.5)
        #expect(typed.runEnd == nil, "a click after the grace did not end the run: \(typed)")
    }

    @Test func aClickWhileAwayKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 5, now: 11), now: 11)
        #expect(typed.runEnd == "o" && typed.character == "o", "a click made while away ended the run: \(typed)")
    }

    @Test func noClickKeepsTheRecord() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: { _ in false }, now: 11)
        #expect(typed.runEnd == "o", "\(typed)")
    }

    @Test func theReturnIsDiscountedOnlyForTheNextKey() {
        var typed = Self.comeBack(at: 10)
        typed.endRun(moved: { _ in false }, now: 11)
        typed.answered(k("x"), passedOn: true, inserted: nil, at: 11)
        let world = World()
        typed.endRun(moved: world.buttonUsed(at: 11.5, now: 12), now: 12)
        #expect(typed.runEnd == nil, "a click after the second key didn't end the run: \(typed)")
    }
}
