import Foundation
import Testing
@testable import AllInOneIMECore

@Suite
struct RowMagnificationTests {
    private let exact = 1e-9
    private let loose = 1e-6

    private func grid(from start: Double, to end: Double, step: Double) -> [Double] {
        let count = Int(((end - start) / step).rounded())
        return (0...count).map { start + Double($0) * step }
    }

    @Test func theConstantsAreThePeakTheNeighbourTheNextNeighbourAndTheReach() {
        #expect(RowMagnification.peak == 1.12, "peak expected 1.12, saw \(RowMagnification.peak)")
        #expect(RowMagnification.neighbour == 1.06, "neighbour expected 1.06, saw \(RowMagnification.neighbour)")
        #expect(RowMagnification.nextNeighbour == 1.02, "nextNeighbour expected 1.02, saw \(RowMagnification.nextNeighbour)")
        #expect(RowMagnification.reach == 3, "reach expected 3, saw \(RowMagnification.reach)")
    }

    @Test func theRowUnderTheFocusIsAtThePeak() {
        let seen = RowMagnification.scale(distance: 0)
        #expect(abs(seen - 1.12) < loose, "scale(0) expected 1.12, saw \(seen)")
    }

    @Test func aRowOneAwayIsAtTheNeighbourScaleOnEitherSide() {
        for distance in [1.0, -1.0] {
            let seen = RowMagnification.scale(distance: distance)
            #expect(abs(seen - 1.06) < loose, "scale(\(distance)) expected 1.06, saw \(seen)")
        }
    }

    @Test func aRowTwoAwayIsAtTheNextNeighbourScaleOnEitherSide() {
        for distance in [2.0, -2.0] {
            let seen = RowMagnification.scale(distance: distance)
            #expect(abs(seen - 1.02) < loose, "scale(\(distance)) expected 1.02, saw \(seen)")
        }
    }

    @Test func fromThreeAwayOnTheScaleIsExactlyOne() {
        for distance in [3.0, 3.0000001, 3.5, 4, 10, 1000, -3, -3.5, -1000] {
            let seen = RowMagnification.scale(distance: distance)
            #expect(abs(seen - 1) <= exact, "scale(\(distance)) expected exactly 1, saw \(seen)")
        }
    }

    @Test func theScaleIsSymmetricAroundTheFocus() {
        for distance in grid(from: 0, to: 4, step: 0.05) {
            let ahead = RowMagnification.scale(distance: distance)
            let behind = RowMagnification.scale(distance: -distance)
            #expect(abs(ahead - behind) <= exact, "scale(\(distance)) \(ahead) differs from scale(\(-distance)) \(behind)")
        }
    }

    @Test func theScaleNeverGrowsWithDistance() {
        let distances = grid(from: 0, to: 4, step: 0.001)
        var previous = RowMagnification.scale(distance: distances[0])
        for distance in distances.dropFirst() {
            let seen = RowMagnification.scale(distance: distance)
            #expect(seen <= previous + exact, "scale rose from \(previous) to \(seen) at distance \(distance)")
            previous = seen
        }
    }

    @Test func theScaleStaysBetweenOneAndThePeak() {
        for distance in grid(from: -4, to: 4, step: 0.01) {
            let seen = RowMagnification.scale(distance: distance)
            #expect(seen >= 1 - exact, "scale(\(distance)) expected at least 1, saw \(seen)")
            #expect(seen <= 1.12 + exact, "scale(\(distance)) expected at most 1.12, saw \(seen)")
        }
    }

    @Test func betweenTheFocusAndOneAwayTheScaleIsBetweenThePeakAndTheNeighbour() {
        for distance in grid(from: 0.05, to: 0.95, step: 0.05) {
            let seen = RowMagnification.scale(distance: distance)
            #expect(seen > 1.06 && seen < 1.12, "scale(\(distance)) expected strictly between 1.06 and 1.12, saw \(seen)")
        }
    }

    @Test func betweenOneAndTwoAwayTheScaleIsBetweenTheNeighbourAndTheNextNeighbour() {
        for distance in grid(from: 1.05, to: 1.95, step: 0.05) {
            let seen = RowMagnification.scale(distance: distance)
            #expect(seen > 1.02 && seen < 1.06, "scale(\(distance)) expected strictly between 1.02 and 1.06, saw \(seen)")
        }
    }

    @Test func betweenTwoAndThreeAwayTheScaleIsBetweenTheNextNeighbourAndOne() {
        for distance in grid(from: 2.05, to: 2.95, step: 0.05) {
            let seen = RowMagnification.scale(distance: distance)
            #expect(seen > 1 && seen < 1.02, "scale(\(distance)) expected strictly between 1 and 1.02, saw \(seen)")
        }
    }

    @Test func theScaleHasNoJumpBetweenCloseDistances() {
        let distances = grid(from: -4, to: 4, step: 0.001)
        for (a, b) in zip(distances, distances.dropFirst()) {
            let step = abs(RowMagnification.scale(distance: b) - RowMagnification.scale(distance: a))
            #expect(step <= 0.0005, "scale jumped by \(step) between \(a) and \(b), expected at most 0.0005")
        }
    }

    @Test func theTopIsFlatAtTheFocus() {
        let top = RowMagnification.scale(distance: 0)
        for distance in [0.001, -0.001] {
            let slope = abs(RowMagnification.scale(distance: distance) - top) / 0.001
            #expect(slope <= 0.01, "slope at \(distance) expected about 0 (flat top), saw \(slope)")
        }
    }

    @Test func theCurveMeetsOneWithoutAKink() {
        let h = 0.001
        let below = (RowMagnification.scale(distance: 3 - h) - RowMagnification.scale(distance: 3 - 2 * h)) / h
        #expect(abs(below) <= 0.02, "slope just before distance 3 expected near 0 (smooth landing on 1), saw \(below)")
        let above = (RowMagnification.scale(distance: 3 + 2 * h) - RowMagnification.scale(distance: 3 + h)) / h
        #expect(abs(above) <= exact, "slope after distance 3 expected 0, saw \(above)")
    }

    @Test func theCurveBendsGraduallyEverywhere() {
        let h = 0.01
        for distance in grid(from: -4, to: 4, step: 0.01) {
            let before = RowMagnification.scale(distance: distance - h)
            let here = RowMagnification.scale(distance: distance)
            let after = RowMagnification.scale(distance: distance + h)
            let bend = abs(after - 2 * here + before) / (h * h)
            #expect(bend <= 1, "second difference at \(distance) expected at most 1 (no kink), saw \(bend)")
        }
    }
}
