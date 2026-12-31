import Foundation

extension InlineAnswer {
    static let countdown = Finder(kind: .countdown) { line, setting in
        let calendar = setting.calendar(), today = calendar.startOfDay(for: setting.now)
        if let (day, length) = chineseCountdown(line), let days = days(until: day.observed(in: setting.region), from: today, calendar) {
            return [Match(length: length) { _ in " \(days) 天" }]
        }
        if let (day, length) = englishCountdown(line), let days = days(until: day.observed(in: setting.region), from: today, calendar) {
            return [Match(length: length) { _ in " = \(days)" }]
        }
        return []
    }

    private static func chineseCountdown(_ typed: InlineAnswerLine) -> (NamedDay, Int)? {
        var line = typed
        guard line.take(longestOf: ["还有", "還有"]) != nil else { return nil }
        line.skipSpaces()
        guard let day = line.take(longestOf: chineseDays.keys).flatMap({ chineseDays[$0] }) ?? line.takeMonthAndDay() else { return nil }
        line.skipSpaces()
        guard line.take(longestOf: ["离", "離", "距", "距离", "距離"]) != nil else { return nil }
        return (day, line.length)
    }

    private static func englishCountdown(_ typed: InlineAnswerLine) -> (NamedDay, Int)? {
        var line = typed
        guard let day = line.take(longestOf: englishDays.keys).flatMap({ englishDays[$0] }), line.skipSpaces(),
            line.take(longestOf: ["until"]) != nil, line.skipSpaces(), line.take(longestOf: ["days"]) != nil, line.startsWord,
            !countsAlready(line)
        else { return nil }
        return (day, line.length)
    }

    private static func countsAlready(_ beforeDays: InlineAnswerLine) -> Bool {
        var line = beforeDays
        line.skipSpaces()
        guard let last = line.last, last.isLetter && !last.isWide || last.isNumber || "+)".contains(last) else { return false }
        return line.take(longestOf: asksForDays) == nil || !line.startsWord
    }

    private static let asksForDays = ["how many", "how many more", "number of", "remaining", "the"]
    private static let yearsAhead = 8

    private static func days(until day: NamedDay?, from today: Date, _ calendar: Calendar) -> Int? {
        let year = calendar.component(.year, from: today)
        for year in year...year + yearsAhead {
            guard let next = day?.date(in: year, calendar), next >= today else { continue }
            let days = calendar.dateComponents([.day], from: today, to: next).day ?? 0
            return days > 0 ? days : nil
        }
        return nil
    }
}

extension InlineAnswerLine {
    fileprivate mutating func takeMonthAndDay() -> InlineAnswer.NamedDay? {
        guard take("日") || take("号") || take("號"), let day = takeDigits(1...2), take("月"), let month = takeDigits(1...2) else { return nil }
        return .on(month: month, day: day)
    }
}
