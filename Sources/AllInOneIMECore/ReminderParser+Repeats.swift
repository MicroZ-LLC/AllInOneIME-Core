import Foundation

extension ReminderParser {
    func occurrences(
        of found: ReminderPattern.Found, _ words: SpokenTimes, every step: DateComponents, from start: Date? = nil, now: Date
    ) -> [DateComponents] {
        let today = calendar.startOfDay(for: now), weeks = max(1, (step.day ?? 7) / 7), months = step.month ?? 1
        let first = start.map { (found.isMonthly ? months : weeks) > 1 ? $0 : max($0, today) } ?? today
        if found.isMonthly, let days = daysOfAMonth(found, words) {
            return coming(from: first, notBefore: today, every: months) { days($0, first) }
        }
        if let named = words.namedWeekdays(found, from: start) {
            let index = Self.mondayFirst(calendar.component(.weekday, from: first))
            return coming(from: first, notBefore: today, every: found["workdays"] == nil ? weeks : 1) { week in
                named.compactMap { calendar.date(byAdding: .day, value: 7 * week + $0 - index, to: first) }
            }
        }
        return date(of: found, words, now: now).map { [$0] } ?? []
    }

    private func daysOfAMonth(_ found: ReminderPattern.Found, _ words: SpokenTimes) -> ((Int, Date) -> [Date])? {
        if let nth = found["nth"], let weekday = found["nthday"].flatMap({ words.weekdays(in: $0).first }) {
            let places = words.places(in: nth)
            return { month, start in places.compactMap { self.weekday(weekday, $0, inMonths: month, of: start) }.compactMap(calendar.date) }
        }
        guard let numbers = words.daysOfMonth(found) else { return nil }
        return { month, start in numbers.compactMap { self.day($0, inMonths: month, of: start) }.compactMap(calendar.date) }
    }

    private func coming(from start: Date, notBefore today: Date, every step: Int, in days: (Int) -> [Date]) -> [DateComponents] {
        func ahead(_ period: Int) -> [Date] { Set(days(period)).filter { $0 >= start }.sorted() }
        guard let first = (0...12).first(where: { !ahead($0).isEmpty }) else { return [] }
        var found: [Date] = []
        for period in stride(from: first, through: first + 6000, by: step) where found.count < 2 {
            found += ahead(period).filter { $0 >= today }
        }
        return found.map { calendar.dateComponents([.year, .month, .day], from: $0) }
    }

    private func day(_ number: Int, inMonths months: Int, of date: Date) -> DateComponents? {
        guard let first = firstDay(inMonths: months, of: date), let last = lastDay(inMonths: months, of: date) else { return nil }
        if number == SpokenTimes.lastDay { return last }
        guard number > 0, number <= last.day ?? 0 else { return nil }
        var parts = calendar.dateComponents([.year, .month], from: first)
        parts.day = number
        return parts
    }

    private func firstDay(inMonths months: Int, of date: Date) -> Date? {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)).flatMap {
            calendar.date(byAdding: .month, value: months, to: $0)
        }
    }

    private func lastDay(inMonths months: Int, of date: Date) -> DateComponents? {
        firstDay(inMonths: months + 1, of: date).flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }.map {
            calendar.dateComponents([.year, .month, .day], from: $0)
        }
    }

    private func weekday(_ weekday: Int, _ place: Int, inMonths months: Int, of date: Date) -> DateComponents? {
        guard let first = firstDay(inMonths: months, of: date), let last = lastDay(inMonths: months, of: date)?.day else { return nil }
        let day = 1 + (weekday - Self.mondayFirst(calendar.component(.weekday, from: first)) + 7) % 7
        var parts = calendar.dateComponents([.year, .month], from: first)
        parts.day = place > 0 ? day + 7 * (place - 1) : day + 7 * ((last - day) / 7)
        return (parts.day ?? 0) <= last ? parts : nil
    }

    func isMeantByAnother(
        _ day: DateComponents, _ found: ReminderPattern.Found, _ rest: [ReminderPattern.Found], every step: DateComponents, now: Date
    ) -> Bool {
        guard found["month"] != nil || found["slashday"] != nil, let date = calendar.date(from: day), date < calendar.startOfDay(for: now),
            (step.day ?? 7) <= 7, (step.month ?? 1) == 1
        else { return false }
        return rest.contains { $0["month"] == nil && $0["slashday"] == nil }
    }

    func comingRepeat(of date: Date, hasTime: Bool, every step: DateComponents, now: Date) -> Date {
        let isPast = hasTime ? date <= now : date < calendar.startOfDay(for: now)
        guard isPast else { return date }
        let day = calendar.component(.day, from: date)
        return (1...4000).lazy.compactMap { count -> Date? in
            let ahead = DateComponents(
                year: step.year.map { $0 * count }, month: step.month.map { $0 * count }, day: step.day.map { $0 * count })
            guard let next = calendar.date(byAdding: ahead, to: date) else { return nil }
            return step.day != nil || calendar.component(.day, from: next) == day ? next : nil
        }.first { hasTime ? $0 > now : $0 >= calendar.startOfDay(for: now) } ?? date
    }
}
