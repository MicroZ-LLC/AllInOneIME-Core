import Foundation

public enum CandidateWindow {
    public static func visible(lines: [Int], current: Int, limit: Int = 5, previous: Range<Int>?) -> Range<Int> {
        guard !lines.isEmpty else { return 0..<0 }
        let current = min(max(current, 0), lines.count - 1)
        func fits(_ range: Range<Int>) -> Bool { range.count <= 2 || lines[range].reduce(0, +) <= limit }
        func grownDown(_ range: Range<Int>) -> Range<Int> {
            var range = range
            while range.upperBound < lines.count, fits(range.lowerBound..<range.upperBound + 1) {
                range = range.lowerBound..<range.upperBound + 1
            }
            return range
        }
        func grownUp(_ range: Range<Int>) -> Range<Int> {
            var range = range
            while range.lowerBound > 0, fits(range.lowerBound - 1..<range.upperBound) {
                range = range.lowerBound - 1..<range.upperBound
            }
            return range
        }
        let top = min(max(previous?.lowerBound ?? 0, 0), current)
        let range = grownDown(top..<top + 1)
        return grownUp(range.contains(current) ? range : current..<current + 1)
    }
}
