import Foundation

extension ReminderParser {
    func occurrences(of found: ReminderPattern.Found, _ words: SpokenTimes, every step: DateComponents, now: Date) -> [DateComponents] {
        let today = calendar.startOfDay(for: now), index = Self.mondayFirst(calendar.component(.weekday, from: today))
        let weeks = max(7, step.day ?? 7), months = step.month ?? 1
        func after(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: days, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        if let named = found["workdays"].map({ _ in Set(0..<5) }) ?? found["list"].map({ words.weekdays(in: $0) }) {
            return coming(from: today, every: found["workdays"] == nil ? weeks / 7 : 1) { week in
                named.compactMap { after(7 * week + $0 - index) }
            }
        }
        if let nth = found["nth"], let weekday = found["nthday"].flatMap({ words.weekdays(in: $0).first }) {
            let places = words.places(in: nth)
            return coming(from: today, every: months) { month in places.compactMap { self.weekday(weekday, $0, inMonths: month, of: today) }
            }
        }
        if let numbers = words.daysOfMonth(found) {
            return coming(from: today, every: months) { month in numbers.compactMap { self.day($0, inMonths: month, of: today) } }
        }
        guard let day = date(of: found, words, now: now) else { return [] }
        guard found["weekday"] != nil, found["week"] == nil, let date = calendar.date(from: day),
            let later = calendar.date(byAdding: .day, value: weeks, to: date)
        else { return [day] }
        return [day, calendar.dateComponents([.year, .month, .day], from: later)]
    }

    private func coming(from today: Date, every step: Int, in days: (Int) -> [DateComponents]) -> [DateComponents] {
        func ahead(_ period: Int) -> [Date] { Set(days(period).compactMap(calendar.date)).filter { $0 >= today }.sorted() }
        guard let first = (0...12).first(where: { !ahead($0).isEmpty }) else { return [] }
        let later = (1...12).map { ahead(first + $0 * step) }.first { !$0.isEmpty } ?? []
        return (ahead(first) + later).map { calendar.dateComponents([.year, .month, .day], from: $0) }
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
