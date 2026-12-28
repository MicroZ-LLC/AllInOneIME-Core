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
    private static let period = ReminderPattern(
        "(?:(?<week>다다음|다음|이번)\\s*주|(?<week2>再来週|来週|今週)|(?<month>다다음|다음|이번|내)\\s*달|(?<month2>再来月|来月|今月)"
            + "|(?<yearname>내후년|내년|올해|再来年|来年|今年)(?:の?\\s*(?<number>[0-9]{1,2})[월月])?|(?<![0-9])(?<number2>[0-9]{1,2})[월月])\\s*(?:부터|から)",
        groups: ["week", "week2", "month", "month2", "yearname", "number", "number2"])

    func repeatingDay(
        in source: String, _ all: [ReminderPattern.Found], _ words: SpokenTimes, every step: DateComponents, now: Date
    ) -> RepeatingDay? {
        let starts = all.filter { !$0.followsEvery(in: source) && $0.ends(with: Self.starts, in: source) }
        let named = all.first { found in
            found.followsEvery(in: source)
                || !starts.contains { $0.range == found.range } && !found.ends(with: Self.ends, in: source)
        }
        if named == nil, starts.isEmpty, let end = all.first { return everyDay(until: end, in: source, words, now: now) }
        guard let found = named, found.isDay(every: step) else { return nil }
        let start = starts.lazy.compactMap { startDate(of: $0, words, now: now) }.first ?? periodStart(in: source, words, now: now)
        let days = occurrences(of: found, words, every: step, from: start, now: now)
        guard !days.isEmpty else { return nil }
        return RepeatingDay(found: found, days: days, startsToday: start.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
    }

    private func everyDay(until end: ReminderPattern.Found, in source: String, _ words: SpokenTimes, now: Date) -> RepeatingDay? {
        let every = "매일(?!의)|날마다|毎(?:[朝晩夕]|日(?!の(?!午|朝|昼|夕|夜|[0-9])))"
        guard !end.ends(with: "までに", in: source), source.range(of: every, options: .regularExpression) != nil else { return nil }
        let today = calendar.startOfDay(for: now), first = max(today, periodStart(in: source, words, now: now) ?? today)
        let days = [0, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
        return RepeatingDay(
            found: end, days: days.map { calendar.dateComponents([.year, .month, .day], from: $0) }, startsToday: first == today)
    }

    private func startDate(of found: ReminderPattern.Found, _ words: SpokenTimes, now: Date) -> Date? {
        if found["month"] != nil || found["slashmonth"] != nil {
            return date(of: found, words, asStart: true, now: now).flatMap(calendar.date)
        }
        return occurrences(of: found, words, every: DateComponents(day: 1), now: now).first.flatMap(calendar.date)
    }

    private func periodStart(in source: String, _ words: SpokenTimes, now: Date) -> Date? {
        guard let found = Self.period.all(in: source).first else { return nil }
        let today = calendar.startOfDay(for: now), index = Self.mondayFirst(calendar.component(.weekday, from: today))
        if let weeks = (found["week"] ?? found["week2"]).flatMap({ words.weeks[$0] }) {
            return calendar.date(byAdding: .day, value: 7 * weeks - index, to: today)
        }
        var first = calendar.dateComponents([.year, .month], from: today)
        first.day = 1
        if let months = (found["month"] ?? found["month2"]).flatMap({ words.months[$0] }) {
            return calendar.date(from: first).flatMap { calendar.date(byAdding: .month, value: months, to: $0) }
        }
        first.month = (found["number"] ?? found["number2"]).flatMap(Int.init) ?? 1
        guard let years = found["yearname"].flatMap({ SpokenTimes.years[$0] }) else {
            return valid(first).flatMap { nearestStart($0, now: now) }.flatMap(calendar.date)
        }
        first.year = first.year.map { $0 + years }
        return valid(first).flatMap(calendar.date)
    }

    func nearestStart(_ day: DateComponents, now: Date) -> DateComponents? {
        let today = calendar.startOfDay(for: now), ahead = notPast(day, now: now)
        guard let written = calendar.date(from: day), written < today, let next = calendar.date(from: ahead) else { return ahead }
        return next.timeIntervalSince(today) > today.timeIntervalSince(written) ? day : ahead
    }
}
