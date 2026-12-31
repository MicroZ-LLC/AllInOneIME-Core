import Foundation

struct SelectionReads {
    private(set) var reported: Range<Int>??
    private var awaited: Int?
    private var count = 0

    mutating func report(_ range: Range<Int>?) { reported = .some(range) }

    mutating func ask() -> Int {
        count += 1
        awaited = count
        return count
    }

    func awaits(_ id: Int) -> Bool { awaited == id }

    mutating func answered() { awaited = nil }
}
