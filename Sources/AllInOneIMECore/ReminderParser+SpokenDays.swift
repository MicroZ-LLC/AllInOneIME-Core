import Foundation

extension ReminderParser {
    func date(of found: ReminderPattern.Found, _ words: SpokenTimes, asStart: Bool = false, now: Date) -> DateComponents? {
        let today = calendar.startOfDay(for: now)
        func after(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: days, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        if found["month"] != nil || found["slashmonth"] != nil { return monthAndDay(found, words, asStart: asStart, now: now) }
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
        let weeks = found["endweek"].flatMap { words.weeks[$0] } ?? 0
        return after(weeks == 0 && index >= 5 ? 0 : 7 * weeks + 5 - index)
    }

    private func monthAndDay(_ found: ReminderPattern.Found, _ words: SpokenTimes, asStart: Bool, now: Date) -> DateComponents? {
        guard let month = (found["month"] ?? found["slashmonth"]).flatMap(words.number),
            let day = (found["day"] ?? found["slashday"]).flatMap(words.number)
        else { return nil }
        let named = (found["yearname"] ?? found["slashname"]).flatMap { SpokenTimes.years[$0] },
            thisYear = calendar.component(.year, from: now)
        let year =
            (found["year"] ?? found["slashyear"]).flatMap(words.number) ?? found["era"].flatMap(words.number).map { $0 + 2018 }
            ?? named.map { thisYear + $0 }
        let today = calendar.startOfDay(for: now), years = year.map { [$0] } ?? Array(thisYear...thisYear + 8)
        let days = years.compactMap { valid(DateComponents(year: $0, month: month, day: day)) }
        func isAhead(_ day: DateComponents) -> Bool { calendar.date(from: day).map { $0 >= today } ?? false }
        if year != nil { return asStart || found["slashname"] == nil ? days.first : days.first(where: isAhead) }
        guard let ahead = days.first(where: isAhead), let first = days.first else { return nil }
        return asStart ? nearestStart(first, ahead, now: now) : ahead
    }

    func valid(_ day: DateComponents) -> DateComponents? {
        guard let date = calendar.date(from: day), calendar.component(.day, from: date) == day.day,
            calendar.component(.month, from: date) == day.month
        else { return nil }
        return calendar.dateComponents([.year, .month, .day], from: date)
    }
}
