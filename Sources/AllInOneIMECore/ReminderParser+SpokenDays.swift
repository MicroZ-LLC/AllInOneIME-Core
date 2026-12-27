import Foundation

extension ReminderParser {
    func date(of found: ReminderPattern.Found, _ words: SpokenTimes, now: Date) -> DateComponents? {
        let today = calendar.startOfDay(for: now)
        func after(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: days, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        if found["month"] != nil || found["slashmonth"] != nil { return monthAndDay(found, words, now: now) }
        if let day = found["mday"].flatMap(words.number) {
            guard let months = found["which"].flatMap({ words.months[$0] }),
                let month = calendar.date(byAdding: .month, value: months, to: today)
            else { return nil }
            return valid(
                DateComponents(year: calendar.component(.year, from: month), month: calendar.component(.month, from: month), day: day))
        }
        if let name = found["name"] { return words.days[name.filter { !$0.isWhitespace }].flatMap(after) }
        let index = Self.mondayFirst(calendar.component(.weekday, from: today))
        if let weekday = found["weekday"]?.first.flatMap({ words.weekdays.firstIndex(of: $0) }) {
            if let weeks = found["week"].flatMap({ words.weeks[$0] }) { return after(7 * weeks + weekday - index) }
            let ahead = (weekday - index + 7) % 7
            return after(ahead == 0 && found["next"] != nil ? 7 : ahead)
        }
        if let only = found["only"].flatMap(words.number) { return dayOfMonth(only, now: now) }
        let weeks = found["endweek"].flatMap { words.weeks[$0] } ?? 0
        return after(weeks == 0 && index >= 5 ? 0 : 7 * weeks + 5 - index)
    }

    private func monthAndDay(_ found: ReminderPattern.Found, _ words: SpokenTimes, now: Date) -> DateComponents? {
        guard let month = (found["month"] ?? found["slashmonth"]).flatMap(words.number),
            let day = (found["day"] ?? found["slashday"]).flatMap(words.number)
        else { return nil }
        let year = (found["year"] ?? found["slashyear"]).flatMap(words.number) ?? found["era"].flatMap(words.number).map { $0 + 2018 }
        return valid(DateComponents(year: year ?? calendar.component(.year, from: now), month: month, day: day))
            .map { year == nil ? notPast($0, now: now) : $0 }
    }

    private func valid(_ day: DateComponents) -> DateComponents? {
        guard let date = calendar.date(from: day), calendar.component(.day, from: date) == day.day,
            calendar.component(.month, from: date) == day.month
        else { return nil }
        return calendar.dateComponents([.year, .month, .day], from: date)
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
