import Foundation

public enum ListPage {
    public static let size = 5

    public static func turns(_ count: Int) -> Bool { count > size }

    public static func first(top: Int, chosen: Int, count: Int) -> Int {
        guard turns(count) else { return 0 }
        let top = min(max(top, 0), count - 1)
        if (top..<top + size).contains(chosen) { return top }
        return min(max(chosen < top ? chosen : chosen - size + 1, 0), count - size)
    }

    public static func window(first: Int, count: Int) -> Range<Int> {
        min(max(first, 0), count)..<min(max(first, 0) + size, count)
    }

    public static func turned(_ step: Int, first: Int, count: Int) -> Int? {
        guard turns(count), step != 0 else { return nil }
        if step > 0 { return first + size < count ? first + size : nil }
        return first > 0 ? max(first - size, 0) : nil
    }

    public static func position(_ window: Range<Int>, count: Int) -> String? {
        turns(count) ? "\(window.lowerBound + 1)–\(window.upperBound) / \(count)" : nil
    }
}
