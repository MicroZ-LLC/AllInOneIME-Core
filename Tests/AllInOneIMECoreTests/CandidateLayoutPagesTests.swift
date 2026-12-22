import Testing
@testable import AllInOneIMECore

@Suite struct CandidateLayoutPagesTests {
    @Test func theWindowMovesOnlyAsFarAsNeededDownAndBackUp() {
        var shown: Range<Int>?
        var seen: [Range<Int>] = []
        for current in [0, 1, 2, 3, 4, 3, 2, 1, 0] {
            let next = CandidateLayout.visiblePages(lines: [2, 2, 2, 2, 2], current: current, from: shown?.lowerBound ?? 0, limit: 5)
            seen.append(next)
            shown = next
        }
        #expect(seen == [0..<2, 0..<2, 1..<3, 2..<4, 3..<5, 3..<5, 2..<4, 1..<3, 0..<2])
    }

    @Test(arguments: [([1, 1, 1, 1, 1], 1, 0..<5), ([2, 1, 1, 1, 2], 1, 0..<4), ([3, 3, 3, 3], 1, 0..<2),
                      ([3, 3, 3, 3], 3, 2..<4), ([7], 0, 0..<1), ([], 0, 0..<0)])
    func wholePagesUpToFiveLinesButNeverFewerThanTwo(_ lines: [Int], _ current: Int, _ shown: Range<Int>) {
        #expect(CandidateLayout.visiblePages(lines: lines, current: current, from: 0, limit: 5) == shown)
    }

    @Test func aWindowLeftPastTheEndIsFilledAgain() {
        #expect(CandidateLayout.visiblePages(lines: [1, 1, 1], current: 2, from: 2, limit: 5) == 0..<3)
    }
}
