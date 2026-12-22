import Testing
@testable import AllInOneIMECore

@Suite struct CandidateWindowTests {
    @Test func theWindowMovesOnlyAsFarAsNeededDownAndBackUp() {
        var shown: Range<Int>?
        var seen: [Range<Int>] = []
        for current in [0, 1, 2, 3, 4, 3, 2, 1, 0] {
            let next = CandidateWindow.visible(lines: [2, 2, 2, 2, 2], current: current, previous: shown)
            seen.append(next)
            shown = next
        }
        #expect(seen == [0..<2, 0..<2, 1..<3, 2..<4, 3..<5, 3..<5, 2..<4, 1..<3, 0..<2])
    }

    @Test(arguments: [([1, 1, 1, 1, 1], 1, 0..<5), ([2, 1, 1, 1, 2], 1, 0..<4), ([3, 3, 3, 3], 1, 0..<2),
                      ([3, 3, 3, 3], 3, 2..<4), ([7], 0, 0..<1), ([], 0, 0..<0)])
    func wholePagesUpToFiveLinesButNeverFewerThanTwo(_ lines: [Int], _ current: Int, _ shown: Range<Int>) {
        #expect(CandidateWindow.visible(lines: lines, current: current, previous: nil) == shown)
    }

    @Test func aWindowLeftPastTheEndIsFilledAgain() {
        #expect(CandidateWindow.visible(lines: [1, 1, 1], current: 2, previous: 2..<5) == 0..<3)
    }
}
