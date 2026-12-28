import Foundation

extension ReminderPattern.Found {
    var isMonthly: Bool { ["nth", "monthdays", "last", "only"].contains { groups[$0] != nil } }

    var isWeekend: Bool { groups.isEmpty || groups["endweek"] == "週末" }

    func isDay(every step: DateComponents) -> Bool {
        if isMonthly { return step.month != nil }
        if groups["workdays"] != nil { return step.day == 1 }
        guard let days = step.day, days.isMultiple(of: 7) else { return false }
        return groups["list"] != nil || isWeekend || groups["weekday"] != nil && groups["week"] == nil && groups["next"] == nil
    }

    func followsEvery(in source: String) -> Bool {
        ["month", "slashmonth", "name", "mday"].allSatisfy { groups[$0] == nil }
            && source[..<range.lowerBound].range(of: "(?:매주|격주|매월|매달|격월|毎週|隔週|毎月|隔月)の?\\s*$", options: .regularExpression) != nil
    }

    func ends(with particle: String, in source: String) -> Bool {
        source[range].range(of: "(?:\(particle))$", options: .regularExpression) != nil
            || source[range.upperBound...].range(of: "^\\s*(?:\(particle))", options: .regularExpression) != nil
    }
}

extension SpokenTimes {
    func namedWeekdays(_ found: ReminderPattern.Found, from start: Date?) -> Set<Int>? {
        if found["workdays"] != nil { return Set(0..<5) }
        if let list = found["list"] { return weekdays(in: list) }
        if start != nil, found.isWeekend { return [5, 6] }
        guard found["week"] == nil, found["next"] == nil else { return nil }
        return found["weekday"].map(weekdays(in:))
    }
}

extension ReminderParser {
    struct RepeatingDay {
        var found: ReminderPattern.Found
        var days: [DateComponents]
        var startsToday: Bool
    }

    private static let starts = "부터는?|から(?:の|は)?"
    private static let ends = "까지는?|まで(?:に(?:は)?|の|は)?"
    func repeatingDay(
        in source: String, _ all: [ReminderPattern.Found], _ words: SpokenTimes, every step: DateComponents, from later: Date? = nil,
        now: Date
    ) -> RepeatingDay? {
        let starts = all.filter { !$0.followsEvery(in: source) && $0.ends(with: Self.starts, in: source) }
        let named = all.first { found in
            found.followsEvery(in: source)
                || !starts.contains { $0.range == found.range } && !found.ends(with: Self.ends, in: source)
        }
        if named == nil, starts.isEmpty, later == nil {
            if let period = periodStart(in: source, words, now: now) { return everyTime(from: period.day, period.found) }
            return all.first.flatMap { everyDay(until: $0, in: source, now: now) }
        }
        guard let found = named, found.isDay(every: step) else { return nil }
        let start =
            later ?? starts.lazy.compactMap { startDate(of: $0, words, now: now) }.first ?? periodStart(in: source, words, now: now)?.day
        let days = occurrences(of: found, words, every: step, from: start, now: now)
        guard !days.isEmpty else { return nil }
        return RepeatingDay(found: found, days: days, startsToday: start.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
    }

    private func everyTime(from start: Date, _ found: ReminderPattern.Found) -> RepeatingDay {
        RepeatingDay(found: found, days: [calendar.dateComponents([.year, .month, .day], from: start)], startsToday: false)
    }

    private func everyDay(until end: ReminderPattern.Found, in source: String, now: Date) -> RepeatingDay? {
        let every = "매일(?!의)|날마다|毎(?:[朝晩夕]|日(?!の(?!午|朝|昼|夕|夜|[0-9])))"
        guard !end.ends(with: "までに", in: source), source.range(of: every, options: .regularExpression) != nil else { return nil }
        return everyTime(from: calendar.startOfDay(for: now), end)
    }

    private func startDate(of found: ReminderPattern.Found, _ words: SpokenTimes, now: Date) -> Date? {
        if found["month"] != nil || found["slashmonth"] != nil {
            return date(of: found, words, asStart: true, now: now).flatMap(calendar.date)
        }
        return occurrences(of: found, words, every: DateComponents(day: 1), now: now).first.flatMap(calendar.date)
    }

    func nearestStart(_ day: DateComponents, _ ahead: DateComponents, now: Date) -> DateComponents {
        let today = calendar.startOfDay(for: now)
        guard let written = calendar.date(from: day), written < today, let next = calendar.date(from: ahead) else { return ahead }
        return next.timeIntervalSince(today) > today.timeIntervalSince(written) ? day : ahead
    }
}
