import Foundation

enum SyncCases {
    static let seeds = ProcessInfo.processInfo.environment["ALLINONEIME_SYNC_SEEDS"].flatMap(Int.init)
    static let batch = 6

    static func batches(_ usual: Int) -> [ClosedRange<Int>] {
        let last = seeds ?? usual
        return stride(from: 1, through: last, by: batch).map { $0...min($0 + batch - 1, last) }
    }

    static var isLongRun: Bool { seeds != nil }

    private static func column<T>(_ values: [T], _ count: Int, _ salt: Int) -> [T] {
        var random = HistoryRandom(state: UInt64(salt) &* 7919 &+ UInt64(values.count))
        var out: [T] = []
        while out.count < count { out += random.shuffled(values) }
        return Array(out.prefix(count))
    }

    static func some<A>(_ all: [A], usually few: [A]) -> [A] { isLongRun ? all : few }

    static func some<A>(_ a: [A], _ count: Int) -> [A] { isLongRun ? a : Array(column(a, count, 1).prefix(a.count)) }

    static func some<A, B>(_ a: [A], _ b: [B], _ count: Int = 0) -> [(A, B)] {
        if isLongRun { return a.flatMap { a in b.map { (a, $0) } } }
        let count = count > 0 ? count : max(a.count, b.count)
        return Array(zip(column(a, count, 1), column(b, count, 2)))
    }

    static func some<A, B, C>(_ a: [A], _ b: [B], _ c: [C], _ count: Int = 0) -> [(A, B, C)] {
        if isLongRun { return some(a, b).flatMap { pair in c.map { (pair.0, pair.1, $0) } } }
        let count = count > 0 ? count : max(a.count, b.count, c.count), pairs = some(a, b, count)
        return zip(pairs, column(c, count, 3)).map { ($0.0, $0.1, $1) }
    }

    static func some<A, B, C, D>(_ a: [A], _ b: [B], _ c: [C], _ d: [D], _ count: Int = 0) -> [(A, B, C, D)] {
        if isLongRun { return some(a, b, c).flatMap { three in d.map { (three.0, three.1, three.2, $0) } } }
        let count = count > 0 ? count : max(a.count, b.count, c.count, d.count), threes = some(a, b, c, count)
        return zip(threes, column(d, count, 4)).map { ($0.0, $0.1, $0.2, $1) }
    }
}
