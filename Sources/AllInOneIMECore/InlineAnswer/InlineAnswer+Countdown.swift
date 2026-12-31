import Foundation

extension InlineAnswer {
    static let countdown = Finder(kind: .countdown) { line, setting in
        if let (day, length) = chineseCountdown(line, setting.holidays), let days = days(until: day, in: setting) {
            return [Match(length: length) { _ in " \(days) 天" }]
        }
        if let (day, length) = englishCountdown(line, setting.holidays), let days = days(until: day, in: setting) {
            return [Match(length: length) { _ in " = \(days)" }]
        }
        return []
    }

    fileprivate enum CountedDay {
        case builtIn(NamedDay)
        case inCalendars(CalendarHolidays, name: String)
    }

    private static let chineseLeads = ["离", "離", "距", "距离", "距離"]

    private static func chineseCountdown(_ typed: InlineAnswerLine, _ holidays: CalendarHolidays?) -> (CountedDay, Int)? {
        var line = typed
        guard line.take(longestOf: ["还有", "還有"]) != nil else { return nil }
        line.skipSpaces()
        let named = line.takeName(in: holidays, after: chineseLeads) ?? line.takeBuiltInDay(chineseDays)
        guard let day = named ?? line.takeMonthAndDay().map(CountedDay.builtIn) else { return nil }
        line.skipSpaces()
        guard line.take(longestOf: chineseLeads) != nil else { return nil }
        return (day, line.length)
    }

    private static func englishCountdown(_ typed: InlineAnswerLine, _ holidays: CalendarHolidays?) -> (CountedDay, Int)? {
        var line = typed
        guard let day = line.takeName(in: holidays, after: ["until"]) ?? line.takeBuiltInDay(englishDays), line.skipSpaces(),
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

    private static func days(until day: CountedDay, in setting: Setting) -> Int? {
        let today = CalendarHolidays.Day(of: setting.now, in: setting.timeZone)
        guard let next = next(day, from: today, in: setting), next > today else { return nil }
        return next.number - today.number
    }

    private static func next(_ day: CountedDay, from today: CalendarHolidays.Day, in setting: Setting) -> CalendarHolidays.Day? {
        switch day {
        case let .builtIn(day): return next(day, from: today, in: setting)
        case let .inCalendars(holidays, name):
            let key = CalendarHolidays.key(name), starts = holidays.starts(of: name, from: today)
            guard starts.count > 1 else { return starts.first ?? builtInDays[key].flatMap { next($0, from: today, in: setting) } }
            let earliest = min(starts.min() ?? today, today), held = heldDays(key, in: setting.region.uppercased())
            return held.flatMap { next($0, from: earliest, in: setting) }.flatMap { starts.contains($0) ? $0 : nil }
        }
    }

    private static func next(_ day: NamedDay, from first: CalendarHolidays.Day, in setting: Setting) -> CalendarHolidays.Day? {
        let calendar = setting.calendar(), year = calendar.component(.year, from: setting.now)
        guard let day = day.observed(in: setting.region) else { return nil }
        return (year - 1...year + yearsAhead).lazy.compactMap { day.date(in: $0, calendar) }
            .map { CalendarHolidays.Day(of: $0, in: setting.timeZone) }.first { $0 >= first }
    }

    private static func heldDays(_ key: String, in region: String) -> NamedDay? {
        daysHeldByRegion[key].map { $0[region] } ?? builtInDays[key]
    }

    private static let builtInDays = Dictionary(
        chineseDays.merging(englishDays) { first, _ in first }.map { (CalendarHolidays.key($0), $1) },
        uniquingKeysWith: { first, _ in first })
}

extension InlineAnswerLine {
    fileprivate mutating func takeBuiltInDay(_ days: [String: InlineAnswer.NamedDay]) -> InlineAnswer.CountedDay? {
        take(longestOf: days.keys).flatMap { days[$0] }.map(InlineAnswer.CountedDay.builtIn)
    }

    fileprivate mutating func takeName(in holidays: CalendarHolidays?, after leads: [String]) -> InlineAnswer.CountedDay? {
        guard let holidays, !holidays.isEmpty else { return nil }
        for length in stride(from: min(holidays.longestTypedName, end), to: 0, by: -1) {
            var line = self
            guard let name = line.take(last: length), name.first?.isWhitespace == false, name.last?.isWhitespace == false else { continue }
            let nameTaken = line
            line.skipSpaces()
            guard line.take(longestOf: leads) != nil, holidays.names(name) else { continue }
            self = nameTaken
            return .inCalendars(holidays, name: name)
        }
        return nil
    }

    fileprivate mutating func takeMonthAndDay() -> InlineAnswer.NamedDay? {
        guard take("日") || take("号") || take("號"), let day = takeDigits(1...2), take("月"), let month = takeDigits(1...2) else { return nil }
        return .on(month: month, day: day)
    }
}
