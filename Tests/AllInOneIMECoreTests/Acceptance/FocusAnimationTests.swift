import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct FocusAnimationTests {
    private let tolerance = 1e-9

    private func times(from start: Double, to end: Double, step: Double = 0.001) -> [Double] {
        let count = Int(((end - start) / step).rounded())
        return (0...count).map { start + Double($0) * step }
    }

    @Test func theDurationIsAboutOneHundredAndTenMilliseconds() {
        #expect(FocusAnimation.duration == 0.11, "duration expected 0.11, saw \(FocusAnimation.duration)")
    }

    @Test func aFreshAnimationIsAtRestAtItsPosition() {
        let animation = FocusAnimation(at: 3)
        #expect(animation.target == 3, "target expected 3, saw \(animation.target)")
        for time in [0.0, 1, 100] {
            #expect(animation.position(at: time) == 3, "position at \(time) expected 3, saw \(animation.position(at: time))")
            #expect(!animation.isMoving(at: time), "expected at rest at \(time)")
        }
    }

    @Test func aMoveStartsAtTheOldPositionAndIsMovingAtOnce() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 5)
        #expect(animation.target == 1, "target expected 1, saw \(animation.target)")
        #expect(abs(animation.position(at: 5)) <= tolerance, "position at the start expected 0, saw \(animation.position(at: 5))")
        #expect(animation.isMoving(at: 5), "expected moving at the start")
        #expect(animation.isMoving(at: 5.05), "expected moving at 50 ms")
    }

    @Test func aMoveEasesOutSoMoreThanHalfTheWayIsDoneAtHalfTheTime() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 2)
        let seen = animation.position(at: 2 + FocusAnimation.duration / 2)
        #expect(seen > 0.5 && seen < 1, "position at half time expected strictly between 0.5 and 1, saw \(seen)")
    }

    @Test func aMoveNeverOvershootsAndOnlyAdvances() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        var previous = animation.position(at: 0)
        for time in times(from: 0, to: 0.3) {
            let seen = animation.position(at: time)
            #expect(seen >= previous - tolerance, "position went back from \(previous) to \(seen) at \(time)")
            #expect(seen <= 1 + tolerance, "position \(seen) passed the target 1 at \(time)")
            previous = seen
        }
    }

    @Test func aMoveIsAtItsTargetExactlyOnceTheDurationHasPassed() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 4, at: 10)
        for time in [10 + FocusAnimation.duration, 10.12, 11, 500] {
            #expect(animation.position(at: time) == 4, "position at \(time) expected exactly 4, saw \(animation.position(at: time))")
            #expect(!animation.isMoving(at: time), "expected at rest at \(time)")
        }
        #expect(animation.isMoving(at: 10 + FocusAnimation.duration - 0.01), "expected still moving 10 ms before the end")
        #expect(animation.position(at: 10 + FocusAnimation.duration - 0.01) < 4, "expected short of the target 10 ms before the end")
    }

    @Test func movingToALowerIndexWorksTheSame() {
        var animation = FocusAnimation(at: 5)
        animation.move(to: 3, at: 1)
        let half = animation.position(at: 1 + FocusAnimation.duration / 2)
        #expect(half < 4 && half > 3, "position at half time expected strictly between 3 and 4, saw \(half)")
        var previous = 5.0
        for time in times(from: 1, to: 1.3) {
            let seen = animation.position(at: time)
            #expect(seen <= previous + tolerance, "position went back up from \(previous) to \(seen) at \(time)")
            #expect(seen >= 3 - tolerance, "position \(seen) passed the target 3 at \(time)")
            previous = seen
        }
        #expect(animation.position(at: 1 + FocusAnimation.duration) == 3, "expected exactly 3 at the end")
        #expect(!animation.isMoving(at: 1 + FocusAnimation.duration), "expected at rest at the end")
    }

    @Test func aRetargetContinuesFromWhereTheFocusIsWithoutAJump() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        let before = animation.position(at: 0.05)
        animation.move(to: 2, at: 0.05)
        let after = animation.position(at: 0.05)
        #expect(abs(after - before) <= tolerance, "position jumped from \(before) to \(after) at the retarget")
        #expect(before > 0 && before < 1, "position at 50 ms expected strictly between 0 and 1, saw \(before)")
    }

    @Test func aRetargetHeadsStraightForTheNewTargetAndNeverBacksUp() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        let start = animation.position(at: 0.05)
        animation.move(to: 2, at: 0.05)
        var previous = start
        for time in times(from: 0.05, to: 0.3) {
            let seen = animation.position(at: time)
            #expect(seen >= previous - tolerance, "position went back from \(previous) to \(seen) at \(time)")
            #expect(seen >= start - tolerance, "position \(seen) went below the retarget value \(start) at \(time)")
            #expect(seen <= 2 + tolerance, "position \(seen) passed the new target 2 at \(time)")
            previous = seen
        }
    }

    @Test func aRetargetReachesTheNewTargetOneDurationAfterTheRetarget() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        animation.move(to: 2, at: 0.05)
        let end = 0.05 + FocusAnimation.duration
        #expect(animation.position(at: end) == 2, "position at \(end) expected exactly 2, saw \(animation.position(at: end))")
        #expect(!animation.isMoving(at: end), "expected at rest at \(end)")
        #expect(animation.isMoving(at: end - 0.01), "expected still moving 10 ms before \(end)")
        #expect(animation.position(at: end - 0.01) < 2, "expected short of 2 10 ms before \(end)")
        #expect(animation.target == 2, "target expected 2, saw \(animation.target)")
    }

    @Test func aRetargetBackTowardTheStartTurnsAroundFromTheCurrentValue() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        let turn = animation.position(at: 0.05)
        animation.move(to: 0, at: 0.05)
        var previous = turn
        for time in times(from: 0.05, to: 0.3) {
            let seen = animation.position(at: time)
            #expect(seen <= previous + tolerance, "position rose from \(previous) to \(seen) at \(time)")
            #expect(seen >= -tolerance, "position \(seen) passed the target 0 at \(time)")
            previous = seen
        }
        #expect(animation.position(at: 0.05 + FocusAnimation.duration) == 0, "expected exactly 0 one duration after the retarget")
    }

    @Test func fastRetargetsEndOneDurationAfterTheLastKeyWithNoQueue() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        animation.move(to: 2, at: 0.01)
        animation.move(to: 3, at: 0.02)
        #expect(animation.target == 3, "target expected 3, saw \(animation.target)")
        let end = 0.02 + FocusAnimation.duration
        #expect(animation.position(at: end) == 3, "position at \(end) expected exactly 3, saw \(animation.position(at: end))")
        #expect(!animation.isMoving(at: end), "expected at rest at \(end)")
    }

    @Test func aJumpIsAtRestAtTheTargetAtOnce() {
        var animation = FocusAnimation(at: 0)
        animation.move(to: 1, at: 0)
        animation.jump(to: 6)
        for time in [0.0, 0.02, 0.05, 1] {
            #expect(animation.position(at: time) == 6, "position at \(time) expected 6, saw \(animation.position(at: time))")
            #expect(!animation.isMoving(at: time), "expected at rest at \(time)")
        }
        #expect(animation.target == 6, "target expected 6, saw \(animation.target)")
    }

    @Test func movingToThePositionItIsAtDoesNotMove() {
        var animation = FocusAnimation(at: 2)
        animation.move(to: 2, at: 0)
        for time in [0.0, 0.05, 0.2] {
            #expect(animation.position(at: time) == 2, "position at \(time) expected 2, saw \(animation.position(at: time))")
        }
    }
}
