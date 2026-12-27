import Foundation

extension ReminderParser {
    func occurrences(of found: ReminderPattern.Found, _ words: SpokenTimes, every step: DateComponents, now: Date) -> [DateComponents] {
        let today = calendar.startOfDay(for: now), index = Self.mondayFirst(calendar.component(.weekday, from: today))
        let weeks = max(7, step.day ?? 7), months = step.month ?? 1
        func after(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: days, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        let workdays = found["workdays"].map { _ in Set(0..<5) }
        if let named = workdays ?? found["list"].map({ words.weekdays(in: $0) }) {
            let ahead = (0..<7).filter { named.contains((index + $0) % 7) }
            return (ahead + ahead.prefix(1).map { $0 + (workdays == nil ? weeks : 7) }).compactMap(after)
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

    private func coming(from today: Date, every months: Int, in days: (Int) -> [DateComponents]) -> [DateComponents] {
        func ahead(_ month: Int) -> [Date] { days(month).compactMap(calendar.date).filter { $0 >= today }.sorted() }
        guard let first = (0...12).first(where: { !ahead($0).isEmpty }) else { return [] }
        let later = (1...12).map { ahead(first + $0 * months) }.first { !$0.isEmpty } ?? []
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

    func sameDay(_ date: Date, everyMonths months: Int) -> Date? {
        let day = calendar.component(.day, from: date), start = calendar.dateComponents([.year, .month], from: date)
        return (1...12).lazy.compactMap { step -> Date? in
            guard let month = calendar.date(from: start).flatMap({ calendar.date(byAdding: .month, value: step * months, to: $0) }) else {
                return nil
            }
            let parts = calendar.dateComponents([.year, .month], from: month)
            return valid(DateComponents(year: parts.year, month: parts.month, day: day)).flatMap(calendar.date)
        }.first
    }

    func comingRepeat(of date: Date, hasTime: Bool, every step: DateComponents, now: Date) -> Date {
        let isPast = hasTime ? date <= now : date < calendar.startOfDay(for: now)
        guard isPast else { return date }
        if let months = step.month {
            let time = calendar.dateComponents([.hour, .minute], from: date)
            return sameDay(date, everyMonths: months).flatMap {
                calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: $0)
            } ?? date
        }
        return (1...31).lazy.compactMap { count in
            calendar.date(byAdding: DateComponents(year: (step.year ?? 0) * count, day: (step.day ?? 0) * count), to: date)
        }.first { hasTime ? $0 > now : $0 >= calendar.startOfDay(for: now) } ?? date
    }
}
