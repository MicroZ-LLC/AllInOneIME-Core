import Foundation

extension InlineAnswer {
    static let duration = Finder(kind: .duration) { typed, _ in
        var line = typed
        guard let end = line.takeTime(afterZone: true), line.takeUntil(), let start = line.takeTime(), line.last != "差",
            let minutes = minutes(from: start, to: end)
        else { return [] }
        return [Match(length: line.length) { $0.added(lasting(minutes, in: $0)) }]
    }

    private static let hour = Words("h", "小时", "小時")
    private static let minute = Words("min", "分钟", "分鐘")

    private static func minutes(from start: ClockTime, to end: ClockTime) -> Int? {
        let first = start.hour * 60 + start.minute, last = end.hour * 60 + end.minute
        guard first != last else { return nil }
        if end.saysHalfDay, !start.saysHalfDay, (1...12).contains(start.hour) {
            let halfDay = 12 * 60, mayBeInTheSameHalfDay = first % halfDay <= last % halfDay
            return mayBeInTheSameHalfDay ? nil : [first, first + halfDay].map { (last - $0 + 4 * halfDay) % (2 * halfDay) }.min()
        }
        if last > first { return last - first }
        let halfDaysAreOpen = !end.saysHalfDay && (1...12).contains(end.hour) && start.typedHour ?? start.hour <= 12
        if halfDaysAreOpen {
            guard last + 12 * 60 != first else { return nil }
            if last + 12 * 60 > first { return last + 12 * 60 - first }
        }
        return last + 24 * 60 - first
    }

    private static func lasting(_ minutes: Int, in wording: Wording) -> String {
        let hours = minutes >= 60 ? "\(minutes / 60) \(hour[wording])" : nil
        let rest = minutes % 60 > 0 ? "\(minutes % 60) \(minute[wording])" : nil
        return [hours, rest].compactMap { $0 }.joined(separator: " ")
    }
}

extension InlineAnswerLine {
    fileprivate mutating func takeUntil() -> Bool {
        let spaced = skipSpaces()
        if take(longestOf: ["到", "至", "-", "–", "~", "～"]) != nil {
            skipSpaces()
            return true
        }
        return spaced && take(longestOf: ["to", "until"]) != nil && skipSpaces()
    }
}
