import Foundation

public struct ReminderDraft: Equatable, Sendable {
    public var title: String
    public var due: DateComponents?
    public var hasTime: Bool
    public var date: Date?
    public var writtenAsRepeating: Bool

    public init(
        title: String, due: DateComponents? = nil, hasTime: Bool = false, date: Date? = nil,
        writtenAsRepeating: Bool = false
    ) {
        self.title = title
        self.due = due
        self.hasTime = hasTime
        self.date = date
        self.writtenAsRepeating = writtenAsRepeating
    }

    public func isPast(now: Date, calendar: Calendar = ReminderParser.localCalendar) -> Bool {
        if hasTime, let date { return date < now }
        guard let due, let day = calendar.date(from: due) else { return false }
        return hasTime ? day < now : calendar.startOfDay(for: day) < calendar.startOfDay(for: now)
    }

    public func when(
        now: Date, calendar: Calendar = ReminderParser.localCalendar, language: String,
        clock24: Bool = ReminderDraft.systemUses24HourClock
    ) -> String {
        let t = InterfaceWords(language: language)
        guard let due, let date = calendar.date(from: due) else { return t.tr("未设时间", "no date") }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        var text: String
        switch days {
        case 0: text = t.tr("今天", "today")
        case 1: text = t.tr("明天", "tomorrow")
        case 2 where t.chinese: text = InterfaceLanguage.isSimplifiedChinese(language) ? "后天" : "後天"
        case -1: text = t.tr("昨天", "yesterday")
        default:
            let weekday = calendar.component(.weekday, from: date) - 1
            let (year, month, day) = (
                calendar.component(.year, from: date), calendar.component(.month, from: date),
                calendar.component(.day, from: date)
            )
            let otherYear = year != calendar.component(.year, from: now)
            if t.chinese {
                let weekdays =
                    InterfaceLanguage.isSimplifiedChinese(language)
                    ? ["周日", "周一", "周二", "周三", "周四", "周五", "周六"] : ["週日", "週一", "週二", "週三", "週四", "週五", "週六"]
                text = (otherYear ? "\(year)年" : "") + "\(month)月\(day)日 " + weekdays[weekday]
            } else if language == "en" {
                let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
                text =
                    ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][weekday] + ", \(months[month - 1]) \(day)"
                    + (otherYear ? ", \(year)" : "")
            } else {
                text = Self.formatted(date, template: otherYear ? "EEEMMMdy" : "EEEMMMd", language: language, calendar: calendar)
            }
        }
        if hasTime, let hour = due.hour, let minute = due.minute {
            text += " " + Self.clock(hour: hour, minute: minute, language: language, clock24: clock24)
        }
        if writtenAsRepeating { text += t.tr(" · 只提醒这一次", " · once only") }
        if isPast(now: now, calendar: calendar) { text += t.tr(" · 已过", " · overdue") }
        return text
    }

    public func when(
        now: Date, calendar: Calendar = ReminderParser.localCalendar, chinese: Bool,
        clock24: Bool = ReminderDraft.systemUses24HourClock
    ) -> String {
        when(now: now, calendar: calendar, language: InterfaceLanguage.code(chinese: chinese), clock24: clock24)
    }

    public static func clock(hour: Int, minute: Int, language: String, clock24: Bool) -> String {
        if clock24 { return String(format: "%d:%02d", hour, minute) }
        let time = String(format: "%d:%02d", hour % 12 == 0 ? 12 : hour % 12, minute)
        if InterfaceLanguage.isChinese(language) { return (hour < 12 ? "上午" : "下午") + time }
        if language == "en" { return time + (hour < 12 ? " AM" : " PM") }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let date = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: hour, minute: minute)) ?? Date()
        return formatted(date, template: "hmma", language: language, calendar: calendar)
    }

    public static func clock(hour: Int, minute: Int, chinese: Bool, clock24: Bool) -> String {
        clock(hour: hour, minute: minute, language: InterfaceLanguage.code(chinese: chinese), clock24: clock24)
    }

    static func formatted(_ date: Date, template: String, language: String, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language)
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    public static var systemUses24HourClock: Bool {
        switch Locale.autoupdatingCurrent.hourCycle {
        case .zeroToTwentyThree, .oneToTwentyFour: return true
        default: return false
        }
    }
}

public struct ReminderSchedule: Equatable, Sendable {
    public var due: DateComponents?
    public var alarm: Date?
}

extension ReminderDraft {
    public func schedule(timeZone: TimeZone = .current) -> ReminderSchedule {
        guard var due else { return ReminderSchedule(due: nil, alarm: nil) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        due.calendar = calendar
        guard hasTime else {
            (due.hour, due.minute, due.second, due.nanosecond, due.timeZone) = (nil, nil, nil, nil, nil)
            return ReminderSchedule(due: due, alarm: nil)
        }
        due.timeZone = timeZone
        return ReminderSchedule(due: due, alarm: date ?? calendar.date(from: due))
    }

    public init(stored title: String, due components: DateComponents?, calendar: Calendar = ReminderParser.localCalendar) {
        self.init(title: title)
        guard let components, let year = components.year, let month = components.month, let day = components.day else { return }
        guard components.hour != nil else {
            due = DateComponents(year: year, month: month, day: day)
            return
        }
        var written = components.calendar ?? Calendar(identifier: .gregorian)
        written.timeZone = components.timeZone ?? calendar.timeZone
        guard let moment = written.date(from: components) else { return }
        due = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: moment)
        hasTime = true
        date = moment
    }
}

public struct ReminderParser: Sendable {
    public struct Match: Equatable, Sendable {
        public var range: Range<String.Index>
        public var date: Date

        public init(range: Range<String.Index>, date: Date) {
            self.range = range
            self.date = date
        }
    }

    public var detect: @Sendable (String) -> [Match]
    public var calendar: Calendar

    public init(
        calendar: Calendar = ReminderParser.localCalendar,
        detect: @escaping @Sendable (String) -> [Match] = ReminderParser.dataDetector
    ) {
        self.calendar = calendar
        self.detect = detect
    }

    public static var localCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    public static let dataDetector: @Sendable (String) -> [Match] = { text in Platform.current.dates.dates(in: text) }

    public static let readLength = 500

    func written(_ text: String, now: Date) -> ReminderDraft {
        let written = Written(text, reading: Self.readLength)
        let source = written.text
        let night = source.contains("凌晨") || source.contains("半夜")
        let weekdays = self.weekdays(in: source, now: now)
        var durations = Self.durations(in: source)
        var found = detected(in: source, now: now, weekdays: weekdays) + own(in: source, now: now) + weekdays
        if !durations.isEmpty || found.contains(where: { $0.day != nil && !$0.dotted }) { found.removeAll(where: \.dotted) }
        var phrases = Self.merged(found, in: source)
        for index in durations.indices {
            let duration = durations[index]
            phrases.removeAll { phrase in
                guard phrase.range.overlaps(duration.range) else { return false }
                if duration.isDays, durations[index].time == nil, phrase.range.upperBound > duration.range.upperBound,
                    let time = phrase.time
                {
                    durations[index].time = time
                    durations[index].extent = duration.range.lowerBound..<phrase.range.upperBound
                }
                return true
            }
            if duration.isDays, durations[index].time == nil,
                let next = phrases.firstIndex(where: { $0.range.lowerBound >= duration.range.upperBound }),
                phrases[next].day == nil, let time = phrases[next].time,
                Self.onlyJoins(source[duration.range.upperBound..<phrases[next].range.lowerBound])
            {
                durations[index].time = time
                durations[index].extent = duration.range.lowerBound..<phrases[next].range.upperBound
                phrases.remove(at: next)
            }
        }
        let readings = (durations.map { reading(of: $0, now: now) } + phrases).enumerated()
            .sorted { ($0.element.range.lowerBound, $0.offset) < ($1.element.range.lowerBound, $1.offset) }
            .map(\.element)
        guard var chosen = readings.first else { return ReminderDraft(title: Self.title(text, without: [])) }
        var ranges = [chosen.range]
        for other in readings.dropFirst() {
            guard !Self.isLooseClock(other, in: source), let both = Self.combined(chosen, other) else { continue }
            chosen = both
            ranges.append(other.range)
        }
        guard let found = moment(of: chosen, now: now, night: night) else {
            return ReminderDraft(title: Self.title(text, without: []))
        }
        var date = found.date
        let hasTime = found.hasTime
        if let marker = ranges.lazy.compactMap({ Self.repeatMarker(before: $0.lowerBound, in: source) }).first {
            let step = Self.repeatStep(marker: marker, phrase: String(source[ranges[0]]))
            let today = calendar.startOfDay(for: now)
            var steps = 0
            while steps < 12, hasTime ? date < now : date < today, let next = calendar.date(byAdding: step, to: date) {
                date = next
                steps += 1
            }
            return draft(Self.title(text, without: []), date: date, hasTime: hasTime, repeating: true)
        }
        return draft(Self.title(written.original, without: ranges.map(written.originalRange)), date: date, hasTime: hasTime)
    }

    func draft(_ title: String, date: Date, hasTime: Bool, repeating: Bool = false) -> ReminderDraft {
        let fields: Set<Calendar.Component> = hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day]
        return ReminderDraft(
            title: title, due: calendar.dateComponents(fields, from: date), hasTime: hasTime,
            date: hasTime ? date : nil, writtenAsRepeating: repeating)
    }

    func reading(of duration: Duration, now: Date) -> Phrase {
        let today = calendar.startOfDay(for: now), amount = Int(duration.amount)
        let day: Date?
        switch duration.unit {
        case .minute, .hour:
            let seconds = duration.amount * (duration.unit == .minute ? 60 : 3600)
            let date = Date(timeIntervalSinceReferenceDate: ((now.timeIntervalSinceReferenceDate + seconds) / 60).rounded() * 60)
            return Phrase(range: duration.range, exact: date)
        case .day: day = calendar.date(byAdding: .day, value: amount, to: today)
        case .week: day = calendar.date(byAdding: .day, value: 7 * amount, to: today)
        case .month: day = calendar.date(byAdding: .month, value: amount, to: today)
        }
        return Phrase(
            range: duration.time == nil ? duration.range : duration.extent,
            day: calendar.dateComponents([.year, .month, .day], from: day ?? today), time: duration.time)
    }

    struct Phrase {
        var range: Range<String.Index>
        var day: DateComponents?
        var time: Time?
        var part: String?
        var exact: Date?
        var detected = false
        var dotted = false
    }

    struct Time: Equatable {
        var hour: Int
        var minute: Int
        var ambiguous = false, minutesEarlier = 0

        func within(_ part: String) -> Time {
            guard ambiguous, let hour = ReminderParser.hour(hour, in: part) else { return self }
            return Time(hour: hour, minute: minute)
        }
    }

    func moment(of phrase: Phrase, now: Date, night: Bool) -> (date: Date, hasTime: Bool)? {
        if let exact = phrase.exact { return (exact, true) }
        let day = phrase.day.flatMap { calendar.date(from: $0) }
        guard let time = phrase.time else { return day.map { ($0, false) } }
        if let part = phrase.part, day.map({ calendar.isDate($0, inSameDayAs: now) }) ?? true,
            let today = stillGoing(part, usually: time, now: now)
        {
            return (today, false)
        }
        return moment(time, on: day, now: now, night: night).map { ($0, true) }
    }

    private func stillGoing(_ part: String, usually time: Time, now: Date) -> Date? {
        let today = calendar.startOfDay(for: now)
        guard let end = Self.end(of: part), time.hour < 24,
            let usual = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: today), usual <= now,
            let over = end < 24
                ? calendar.date(bySettingHour: end, minute: 0, second: 0, of: today)
                : calendar.date(byAdding: .day, value: 1, to: today),
            now < over
        else { return nil }
        return today
    }

    func moment(_ time: Time, on day: Date?, now: Date, night: Bool) -> Date? {
        var hours = [time.hour]
        if time.ambiguous, time.hour < 12 { hours = [time.hour, time.hour + 12].filter { night || $0 >= 6 } }
        func candidates(on day: Date) -> [Date] {
            hours.compactMap { hour in
                calendar.date(byAdding: .day, value: hour / 24, to: day).flatMap {
                    calendar.date(bySettingHour: hour % 24, minute: time.minute, second: 0, of: $0)
                }
            }.map { $0.addingTimeInterval(TimeInterval(-60 * time.minutesEarlier)) }.sorted()
        }
        if let day {
            let all = candidates(on: day)
            return calendar.isDate(day, inSameDayAs: now) ? all.first { $0 > now } ?? all.last : all.first
        }
        let today = calendar.startOfDay(for: now)
        if let next = candidates(on: today).first(where: { $0 > now }) { return next }
        return (1...2).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }.flatMap(candidates).first { $0 > now }
    }

    private func detected(in source: String, now: Date, weekdays: [Phrase]) -> [Phrase] {
        let years = Self.yearWords(in: source)
        return detect(source).compactMap { match -> Phrase? in
            var range = Self.withoutALittle(Self.withoutMeal(match.range, in: source), in: source)
            guard !range.isEmpty else { return nil }
            let phrase = String(source[range])
            var time: Time?, part: String?
            if let clock = Self.bareClock(in: phrase) {
                time = Self.hasEveningMeal(source[match.range]) ? clock.within("晚上") : clock
            } else if Self.mentionsTime(phrase) {
                let parts = calendar.dateComponents([.hour, .minute], from: match.date)
                time = Time(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
                if Self.clocks(in: phrase).isEmpty { part = Self.part(in: phrase) }
            }
            var day: DateComponents?
            if Self.mentionsDay(phrase) || time == nil { day = calendar.dateComponents([.year, .month, .day], from: match.date) }
            if let coming = comingWeekday(in: phrase, now: now) { day = coming }
            if let found = day, Self.namesMonthAndDay(phrase), !Self.namesYear(phrase) {
                if let word = years.first(where: { Self.nextTo($0.range, range, in: source) }) {
                    day?.year = calendar.component(.year, from: now) + word.years
                    range = min(range.lowerBound, word.range.lowerBound)..<max(range.upperBound, word.range.upperBound)
                } else {
                    day = notPast(found, now: now)
                }
            }
            if let weekday = weekdays.first(where: { $0.range.overlaps(range) }) {
                day = weekday.day
                range = min(range.lowerBound, weekday.range.lowerBound)..<max(range.upperBound, weekday.range.upperBound)
            }
            return Phrase(range: range, day: day, time: time, part: part, detected: true)
        }
    }

    func notPast(_ day: DateComponents, now: Date) -> DateComponents {
        guard let date = calendar.date(from: day), date < calendar.startOfDay(for: now),
            let next = calendar.date(byAdding: .year, value: 1, to: date)
        else { return day }
        return calendar.dateComponents([.year, .month, .day], from: next)
    }

    private func own(in source: String, now: Date) -> [Phrase] {
        var found: [Phrase] = []
        for clock in Self.clocks(in: source) {
            if clock.meridiem == nil, let part = Self.partOfDay(before: clock.range.lowerBound, in: source) {
                guard let hour = Self.hour(clock.hour, in: part.word) else { continue }
                found.append(Phrase(range: part.start..<clock.range.upperBound, time: Time(hour: hour, minute: clock.minute)))
            } else if Self.hasEveningMeal(source[..<clock.range.lowerBound], atEnd: true) {
                found.append(Phrase(range: clock.range, time: clock.time.within("晚上")))
            } else {
                found.append(Phrase(range: clock.range, time: clock.time))
            }
        }
        for match in Self.noon.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            if let range = Range(match.range, in: source) { found.append(Phrase(range: range, time: Time(hour: 12, minute: 0))) }
        }
        for (range, number) in Self.daysOfMonth(in: source) + Self.ordinalDays(in: source) {
            if let day = dayOfMonth(number, now: now) { found.append(Phrase(range: range, day: day)) }
        }
        let years = Self.yearWords(in: source)
        func add(month: Int, day: Int, at written: Range<String.Index>, dotted: Bool = false) {
            let word = years.first { Self.nextTo($0.range, written, in: source) }
            let year = calendar.component(.year, from: now) + (word?.years ?? 0)
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                calendar.component(.day, from: date) == day
            else { return }
            let components = calendar.dateComponents([.year, .month, .day], from: date)
            let range = word.map { min($0.range.lowerBound, written.lowerBound)..<max($0.range.upperBound, written.upperBound) }
            found.append(
                Phrase(
                    range: range ?? written, day: word == nil ? notPast(components, now: now) : components,
                    dotted: dotted))
        }
        for written in Self.dottedDates(in: source) { add(month: written.month, day: written.day, at: written.range, dotted: true) }
        for match in Self.holidays.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let range = Range(match.range, in: source) else { continue }
            if source[range].hasPrefix("元旦") { add(month: 1, day: 1, at: range) } else { add(month: 12, day: 25, at: range) }
        }
        return found + spans(in: source, now: now)
    }

    private static let holidays = try! NSRegularExpression(pattern: "元旦节?|圣诞节")

    static func merged(_ phrases: [Phrase], in source: String) -> [Phrase] {
        let sorted = phrases.sorted {
            if $0.range.lowerBound != $1.range.lowerBound { return $0.range.lowerBound < $1.range.lowerBound }
            if $0.range.upperBound != $1.range.upperBound { return $0.range.upperBound > $1.range.upperBound }
            return $0.detected && !$1.detected
        }
        var out: [Phrase] = []
        for phrase in sorted {
            guard var last = out.last else {
                out.append(phrase)
                continue
            }
            if phrase.range.lowerBound < last.range.upperBound {
                guard phrase.range.upperBound > last.range.upperBound else { continue }
                last.range = last.range.lowerBound..<phrase.range.upperBound
                last.day = last.day ?? phrase.day
                if let time = phrase.time { (last.time, last.part) = (time, phrase.part) }
            } else if onlyJoins(source[last.range.upperBound..<phrase.range.lowerBound]),
                last.day != nil && last.time == nil && phrase.day == nil && phrase.time != nil
                    || last.time != nil && last.day == nil && phrase.day != nil && phrase.time == nil
            {
                last.range = last.range.lowerBound..<phrase.range.upperBound
                last.day = last.day ?? phrase.day
                if last.time == nil { (last.time, last.part) = (phrase.time, phrase.part) }
            } else {
                out.append(phrase)
                continue
            }
            out[out.count - 1] = last
        }
        return out
    }

    static func onlyJoins(_ text: Substring) -> Bool { text.allSatisfy { $0.isWhitespace || joiners.contains($0) } }
    private static let joiners: Set<Character> = Set("的，,、：:-–—（）()【】[]「」")

    static func combined(_ phrase: Phrase, _ other: Phrase) -> Phrase? {
        guard phrase.exact == nil, other.exact == nil else { return nil }
        var both = phrase
        if phrase.time == nil, other.day == nil, let time = other.time {
            (both.time, both.part) = (time, other.part)
        } else if phrase.day == nil, phrase.time != nil, other.time == nil, let day = other.day {
            both.day = day
        } else if let part = phrase.part, other.day == nil, other.part == nil, let clock = other.time {
            (both.time, both.part) = (clock.within(part), nil)
        } else if let part = other.part, phrase.day == nil, phrase.part == nil, let clock = phrase.time {
            (both.day, both.time, both.part) = (other.day, clock.within(part), nil)
        } else {
            return nil
        }
        return both
    }

    static func isLooseClock(_ phrase: Phrase, in source: String) -> Bool {
        guard phrase.day == nil, phrase.part == nil, phrase.exact == nil, phrase.time?.ambiguous == true,
            source[phrase.range].contains(where: { $0 == "点" || $0 == "點" })
        else { return false }
        return !endsClause(at: phrase.range.upperBound, in: source)
    }

    static func endsClause(at index: String.Index, in text: String) -> Bool {
        var rest = text[index...]
        if let word = aroundTheTime.first(where: rest.hasPrefix) { rest = rest.dropFirst(word.count) }
        guard let next = rest.first else { return true }
        return next.isWhitespace || next.isPunctuation
    }

    private static let aroundTheTime = ["左右", "之前", "以前", "之后", "以后", "前", "后"]

    private func comingWeekday(in phrase: String, now: Date) -> DateComponents? {
        guard let match = Self.nextWeekday.firstMatch(in: phrase, range: NSRange(phrase.startIndex..., in: phrase)),
            let range = Range(match.range(withName: "day"), in: phrase),
            let offset = Self.weekdayIndex(phrase[range])
        else { return nil }
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)
        guard [6, 7, 1].contains(weekday), let date = calendar.date(byAdding: .day, value: (9 - weekday) % 7 + offset, to: today) else {
            return nil
        }
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    func dayOfMonth(_ number: Int, now: Date) -> DateComponents? {
        let today = calendar.startOfDay(for: now)
        var month = calendar.dateComponents([.year, .month], from: today)
        for _ in 0..<12 {
            if let date = calendar.date(from: DateComponents(year: month.year, month: month.month, day: number)),
                calendar.component(.day, from: date) == number, date >= today
            {
                return calendar.dateComponents([.year, .month, .day], from: date)
            }
            guard let next = calendar.date(from: DateComponents(year: month.year, month: (month.month ?? 1) + 1, day: 1)) else {
                return nil
            }
            month = calendar.dateComponents([.year, .month], from: next)
        }
        return nil
    }

    private func weekdays(in source: String, now: Date) -> [Phrase] {
        let today = calendar.startOfDay(for: now)
        let todayIndex = Self.mondayFirst(calendar.component(.weekday, from: today))
        func day(_ offset: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: offset, to: today).map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        let whole = NSRange(source.startIndex..., in: source)
        var found: [Phrase] = []
        for match in Self.chineseWeekday.matches(in: source, range: whole) {
            guard let range = Range(match.range, in: source), let which = Range(match.range(withName: "which"), in: source),
                let weekday = Self.weekdayIndex(source[range])
            else { continue }
            let weeks = source[which] == "下下" ? 2 : source[which] == "下" ? 1 : 0
            if let day = day(7 * weeks + weekday - todayIndex) { found.append(Phrase(range: range, day: day)) }
        }
        for match in Self.repeatedWeekday.matches(in: source, range: whole) {
            guard let range = ["zh", "en"].lazy.compactMap({ Range(match.range(withName: $0), in: source) }).first,
                let weekday = Self.weekdayIndex(source[range])
            else { continue }
            if let day = day((weekday - todayIndex + 7) % 7) { found.append(Phrase(range: range, day: day)) }
        }
        return found
    }

    private func spans(in source: String, now: Date) -> [Phrase] {
        let today = calendar.startOfDay(for: now)
        let todayIndex = Self.mondayFirst(calendar.component(.weekday, from: today))
        let whole = NSRange(source.startIndex..., in: source)
        func which(_ match: NSTextCheckingResult, _ names: [String]) -> String {
            names.lazy.compactMap { Range(match.range(withName: $0), in: source) }.first.map { source[$0].lowercased() } ?? ""
        }
        func phrase(_ match: NSTextCheckingResult, _ date: Date?) -> Phrase? {
            guard let range = Range(match.range, in: source), let date else { return nil }
            return Phrase(range: range, day: calendar.dateComponents([.year, .month, .day], from: date))
        }
        var found: [Phrase] = []
        for match in Self.weekend.matches(in: source, range: whole) {
            let word = which(match, ["which", "en"])
            let weeks = word.hasPrefix("下下") ? 2 : word.hasPrefix("下") || word == "next" ? 1 : 0
            let offset = weeks == 0 && todayIndex >= 5 ? 0 : 7 * weeks + 5 - todayIndex
            found += [phrase(match, calendar.date(byAdding: .day, value: offset, to: today))].compactMap { $0 }
        }
        for match in Self.monthEnd.matches(in: source, range: whole) {
            let word = which(match, ["which", "en"])
            let month = calendar.date(byAdding: .month, value: word.hasPrefix("下") || word == "next" ? 1 : 0, to: today)
            let end = month.flatMap { calendar.dateInterval(of: .month, for: $0) }
            found += [phrase(match, end.flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) })].compactMap { $0 }
        }
        for match in Self.nextWeek.matches(in: source, range: whole) {
            let weeks = which(match, ["which"]) == "下下" ? 2 : 1
            found += [phrase(match, calendar.date(byAdding: .day, value: 7 * weeks - todayIndex, to: today))].compactMap { $0 }
        }
        for match in Self.nextMonth.matches(in: source, range: whole) {
            let months = which(match, ["which"]) == "下下" ? 2 : 1
            let written = ["d", "ed", "ed2"].lazy.compactMap { Range(match.range(withName: $0), in: source) }.first
                .flatMap { Self.number(String(source[$0])) }
            guard let month = calendar.date(byAdding: .month, value: months, to: today) else { continue }
            var day = calendar.dateComponents([.year, .month], from: month)
            day.day = written ?? 1
            guard let date = calendar.date(from: day), calendar.component(.day, from: date) == day.day else { continue }
            found += [phrase(match, date)].compactMap { $0 }
        }
        for match in Self.monthStart.matches(in: source, range: whole) {
            let word = which(match, ["which"])
            let date: Date?
            if word.isEmpty {
                date = dayOfMonth(1, now: now).flatMap { calendar.date(from: $0) }
            } else {
                let month = calendar.date(byAdding: .month, value: word.hasPrefix("下下") ? 2 : word.hasPrefix("下") ? 1 : 0, to: today)
                date = month.flatMap { calendar.dateInterval(of: .month, for: $0)?.start }
            }
            found += [phrase(match, date)].compactMap { $0 }
        }
        for match in Self.yearEnd.matches(in: source, range: whole) {
            let word = which(match, ["which", "en"])
            let years = word == "后" ? 2 : word == "明" || word == "next" ? 1 : 0
            let year = calendar.component(.year, from: today) + years
            found += [phrase(match, calendar.date(from: DateComponents(year: year, month: 12, day: 31)))].compactMap { $0 }
        }
        return found
    }

    private static let weekend = try! NSRegularExpression(
        pattern:
            "(?:(?<![上下这本])|(?<=一下))(?<which>这个?|本|\(notInGlance)下下个?|\(notInGlance)下个?)?周末|\\b(?:(?<en>this|next)\\s+)?weekend\\b",
        options: .caseInsensitive)
    private static let monthEnd = try! NSRegularExpression(
        pattern:
            "(?<![0-9零〇一二两三四五六七八九十上])(?<!上个)(?<which>这个?|本|下个?)?月[底末]"
            + "|\\b(?:the\\s+)?end\\s+of\\s+(?:(?<en>this|next|the)\\s+)?month\\b", options: .caseInsensitive)
    private static let nextMonth = try! NSRegularExpression(
        pattern:
            "(?:(?<![上这本每下])|(?<=一下))(?<which>\(notInGlance)下下|\(notInGlance)下)个?月(?:\\s*(?<d>[0-9]{1,2}|[一二三四五六七八九十]{1,3})\\s*[号號日](?![\(notADay)])"
            + "|(?!\\s*[底末初中上下旬份0-9０-９零〇一二两三四五六七八九十号號日]))"
            + "|\\bnext\\s+month(?:\\s+on\\s+the\\s+(?<ed>[0-9]{1,2})(?:st|nd|rd|th))?\\b"
            + "|\\b(?:on\\s+)?the\\s+(?<ed2>[0-9]{1,2})(?:st|nd|rd|th)\\s+next\\s+month\\b", options: .caseInsensitive)
    private static let monthStart = try! NSRegularExpression(
        pattern:
            "(?<![0-9零〇一二两三四五六七八九十上正腊冬闰])(?<!上个)(?<which>这个?|本|下下个?|下个?)?月初")
    private static let yearEnd = try! NSRegularExpression(
        pattern:
            "(?<![0-9０-９零〇一二两三四五六七八九十去前上年])"
            + "(?:(?<which>今|(?<![说声表证发光文分透聪标注阐查简])明|(?<![然之以最随而前先背落延往])后)年?|年)?年[底末]"
            + "|\\b(?:the\\s+)?end\\s+of\\s+(?:(?<en>this|next|the)\\s+)?year\\b", options: .caseInsensitive)
    private static let nextWeek = try! NSRegularExpression(
        pattern:
            "(?:(?<![上这本每下])|(?<=一下))(?<which>\(notInGlance)下下|\(notInGlance)下)个?(?:周|星期|礼拜)(?![一二三四五六日天末])|\\bnext\\s+week\\b",
        options: .caseInsensitive)

    private static let chineseWeekday = try! NSRegularExpression(
        pattern:
            "(?:(?<![上这本下每])|(?<=一下))(?<which>这|本|\(notInGlance)下下|\(notInGlance)下)个?(?:周|星期|礼拜)[一二三四五六日天]")
    private static let repeatedWeekday = try! NSRegularExpression(
        pattern:
            "每\\s*个?\\s*(?<zh>(?:周|星期|礼拜)[一二三四五六日天])|\\b(?:every|each)\\s+(?:other\\s+)?(?<en>" + englishWeekday + ")\\b",
        options: .caseInsensitive)

    static let englishWeekday =
        "(?:mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)"
    private static let nextWeekday = try! NSRegularExpression(
        pattern: "\\bnext\\s+(?<day>" + englishWeekday + ")\\b",
        options: .caseInsensitive)
    private static let chineseWeekdays: [Character: Int] = ["一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6, "天": 6]

    static func weekdayIndex(_ name: Substring) -> Int? {
        if let last = name.last, let index = chineseWeekdays[last] { return index }
        return ["mon", "tue", "wed", "thu", "fri", "sat", "sun"].firstIndex(of: name.prefix(3).lowercased())
    }

    static func mondayFirst(_ weekday: Int) -> Int { (weekday + 5) % 7 }

    struct Clock {
        var range: Range<String.Index>
        var hour: Int
        var minute: Int
        var meridiem: Character?

        var time: Time {
            if let meridiem { return Time(hour: hour % 12 + (meridiem == "p" ? 12 : 0), minute: minute) }
            return Time(hour: hour, minute: minute, ambiguous: (1...12).contains(hour))
        }
    }

    private static let chineseClock = try! NSRegularExpression(
        pattern:
            "(?<![0-9.．:：第周期拜零〇一二两三四五六七八九十百千万])(?<h>[0-9]{1,2}|[零〇一二两三四五六七八九十]{1,3})\\s*[点點]"
            + "(?:\\s*(?:(?<half>半)|(?<quarter>[一三])\\s*刻|(?<m>[0-9]{1,2}(?![0-9])|(?:(?!一(?:[定块塊边邊]|直(?![接播飞飛达達奔到])|起(?![床飞飛身跑])))[零〇一二三四五六七八九十]){1,3})\\s*分?|钟|整))?"
    )
    private static let latinClocks: [(NSRegularExpression, [String])] = [
        ("(?<![0-9:：.])(?<h>[0-9]{1,2})\\s*[:：]\\s*(?<m>[0-9]{2})(?![0-9])(?:\\s*(?<ampm>[ap])\\.?\\s*m\\b\\.?)?", ["h", "m", "ampm"]),
        ("(?<![0-9.])(?<h>[0-9]{1,2})\\s*[时時](?:\\s*(?<m>[0-9]{1,2})\\s*分)?(?![间候期代长差段])", ["h", "m"]),
        (
            "\\bat\\s+(?<h>[0-9]{1,2})(?:[:.](?<m>[0-9]{2}))?(?![0-9%])(?:\\s*(?<ampm>[ap])\\.?\\s*m\\b\\.?)?(?!\\s*o['’]?clock)",
            ["h", "m", "ampm"]
        ),
        ("\\b(?:at\\s+)?(?<h>[0-9]{1,2})\\s*o['’]?clock\\b", ["h"]),
        ("\\b(?<h>[0-9]{1,2})\\s*(?<ampm>[ap])\\.?\\s*m\\b\\.?", ["h", "ampm"]),
    ].map { (try! NSRegularExpression(pattern: $0.0, options: .caseInsensitive), $0.1) }
    private static let noon = try! NSRegularExpression(pattern: "\\b(?:at\\s+)?(?:noon|midday)\\b", options: .caseInsensitive)

    private static let wordsWithDian: Set<Character> = ["击", "赞", "评", "名", "菜", "单", "数", "子", "心", "滴", "缀", "播", "燃", "亮", "破", "头"]
    private static let countedAfterDian = [
        "建议", "意见", "问题", "要求", "经验", "想法", "看法", "原因", "内容", "理由", "体会",
        "收获", "注意事项", "要点", "事项", "措施", "原则", "好处", "优势", "优点", "缺点", "不足",
        "区别", "疑问", "启示", "心得", "感想", "感受", "结论", "观点", "共识", "教训", "特点",
        "意义", "作用", "变化", "差异", "需求", "规则", "顾虑", "思路", "目标", "反思",
    ]
    private static let countedModifiers = ["小", "个人", "主要", "具体", "重要"]

    static func countsThings(_ rest: Substring) -> Bool {
        var rest = rest
        if let modifier = countedModifiers.first(where: rest.hasPrefix) { rest = rest.dropFirst(modifier.count) }
        return countedAfterDian.contains(where: rest.hasPrefix)
    }
    private static let aLittleBefore: Set<Character> = Set("有早晚快慢多少好大小高低长短近远轻重稍差这那买吃喝带拿要留省加放写看学点些再又更还就找做用弄存赚花剩挤让来去走跑睡起")
    private static let aLittleAfter: Set<Character> = Set("儿点也都些时钱事东水吧啊呀")

    static func clocks(in text: String) -> [Clock] {
        let whole = NSRange(text.startIndex..., in: text)
        var found: [Clock] = chineseClock.matches(in: text, range: whole).compactMap { readChineseClock($0, in: text) }
        for (regex, names) in latinClocks {
            for match in regex.matches(in: text, range: whole) {
                func group(_ name: String) -> Substring? {
                    names.contains(name) ? Range(match.range(withName: name), in: text).map { text[$0] } : nil
                }
                guard let range = Range(match.range, in: text), let hour = group("h").flatMap({ Int($0) }), hour <= 24,
                    case let minute = group("m").flatMap({ Int($0) }) ?? 0, minute < 60
                else { continue }
                let meridiem = group("ampm")?.lowercased().first
                if meridiem != nil, !(1...12).contains(hour) { continue }
                found.append(Clock(range: range, hour: hour, minute: minute, meridiem: meridiem))
            }
        }
        found += dottedClocks(in: text)
        found.sort { ($0.range.lowerBound, $1.range.upperBound) < ($1.range.lowerBound, $0.range.upperBound) }
        var out: [Clock] = []
        for clock in found where !(out.last.map { clock.range.lowerBound < $0.range.upperBound } ?? false) { out.append(clock) }
        return out
    }

    private static func readChineseClock(_ match: NSTextCheckingResult, in text: String) -> Clock? {
        func group(_ name: String) -> String? { Range(match.range(withName: name), in: text).map { String(text[$0]) } }
        guard let range = Range(match.range, in: text), let written = group("h"), let hour = number(written), hour <= 24 else { return nil }
        var minute = 0
        if group("half") != nil {
            minute = 30
        } else if let quarter = group("quarter") {
            minute = quarter == "一" ? 15 : 45
        } else if let m = group("m") {
            guard let value = number(m), value < 60 else { return nil }
            minute = value
        }
        if let last = text[range].last, last == "点" || last == "點" {
            if let next = text[range.upperBound...].first, wordsWithDian.contains(next) { return nil }
            if countsThings(text[range.upperBound...]), partOfDay(before: range.lowerBound, in: text) == nil,
                !dayBefore(range.lowerBound, in: text)
            {
                return nil
            }
            if written == "一" {
                if let before = text[..<range.lowerBound].last, aLittleBefore.contains(before) { return nil }
                if let after = text[range.upperBound...].first, aLittleAfter.contains(after) { return nil }
            }
        }
        return Clock(range: range, hour: hour, minute: minute, meridiem: nil)
    }

    static func bareClock(in phrase: String) -> Time? {
        guard !saysHalfOfDay(phrase), let time = clocks(in: phrase).first?.time, time.ambiguous else { return nil }
        return time
    }

    static func saysHalfOfDay(_ phrase: String) -> Bool {
        if phrase.contains(where: { "早晚午夜晨".contains($0) }) { return true }
        return phrase.range(
            of: "\\b(a\\.?m|p\\.?m|morning|afternoon|evening|night|tonight|noon|midday|midnight)\\b|[0-9]\\s*[ap]\\.?m\\b",
            options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let partsOfDay = [
        "早上", "早晨", "清晨", "上午", "中午", "正午", "下午", "傍晚", "晚上", "夜里", "夜间", "凌晨",
        "半夜", "午夜", "今晚", "明晚", "今早", "明早", "早", "晚",
    ]

    static func partOfDay(before index: String.Index, in text: String) -> (word: String, start: String.Index)? {
        var end = index
        while end > text.startIndex, text[text.index(before: end)].isWhitespace { end = text.index(before: end) }
        let before = text[..<end]
        guard let word = partsOfDay.first(where: { before.hasSuffix($0) }) else { return nil }
        return (word, text.index(end, offsetBy: -word.count))
    }

    static func hour(_ hour: Int, in part: String) -> Int? {
        guard hour <= 24 else { return nil }
        switch part {
        case "下午", "傍晚", "afternoon":
            return (1...11).contains(hour) ? hour + 12 : hour
        case "晚上", "晚", "今晚", "明晚", "夜", "evening", "tonight", "night":
            return (1...11).contains(hour) ? hour + 12 : hour == 12 ? 24 : hour
        case "中午", "正午":
            return (1...2).contains(hour) ? hour + 12 : hour
        case "半夜", "午夜", "夜里", "夜间":
            return hour == 12 ? 24 : hour
        case "凌晨":
            return hour == 12 ? 0 : hour
        default:
            return hour
        }
    }

    private static let roughParts = [
        "早上", "早晨", "清晨", "上午", "中午", "下午", "傍晚", "晚上", "夜里", "夜间", "凌晨",
        "今晚", "明晚", "今早", "明早", "afternoon", "morning", "evening", "tonight", "night",
        "早", "晚", "夜",
    ]

    static func part(in phrase: String) -> String? {
        let lower = phrase.lowercased()
        if ["半夜", "午夜", "正午"].contains(where: phrase.contains)
            || lower.range(of: "\\b(noon|midday|midnight)\\b", options: .regularExpression) != nil
        {
            return nil
        }
        return roughParts.first(where: lower.contains)
    }

    static func end(of part: String) -> Int? {
        switch part {
        case "凌晨": return 6
        case "早上", "早晨", "清晨", "上午", "早", "今早", "明早", "morning": return 12
        case "中午": return 14
        case "下午", "afternoon": return 18
        case "傍晚": return 19
        case "晚上", "晚", "今晚", "明晚", "夜里", "夜间", "夜", "evening", "tonight", "night": return 24
        default: return nil
        }
    }

    private static let notADay = "楼樓线線门門床位房馆館厅廳机機车車桌口码碼窗台柜櫃店院厂廠箱球字座舱艙站道元币幣游遊队隊员員件包罐框键鍵文内"

    private static let dayOfMonthPattern: NSRegularExpression = {
        let notAMonth = "(?<![0-9０-９零〇一二两三四五六七八九十]月)"
        return try! NSRegularExpression(
            pattern:
                "(?<![0-9０-９第./-])\(notAMonth)(?<d>[0-9]{1,2})\\s*[号號日](?![\(notADay)])"
                + "|(?<![零〇一二两三四五六七八九十第])\(notAMonth)(?<c>[一二三四五六七八九十]{1,3})\\s*[号號](?![\(notADay)])")
    }()

    static func daysOfMonth(in text: String) -> [(Range<String.Index>, Int)] {
        dayOfMonthPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let digits = Range(match.range(withName: "d"), in: text).flatMap { Int(text[$0]) }
            let chinese = Range(match.range(withName: "c"), in: text).flatMap { chineseNumber(String(text[$0])) }
            guard let day = digits ?? chinese, (1...31).contains(day) else { return nil }
            return (range, day)
        }
    }

    private static let ordinalDay = try! NSRegularExpression(
        pattern:
            "\\b(?<the>the\\s+)?(?<d>[0-9]{1,2})(?:st|nd|rd|th)\\b(?!\\s+(?:of|floor|time|times|attempt|try|place|row|line|page|"
            + "level|round|grade|step|item|one|century|anniversary|birthday|edition|chapter|season|episode|day|week|month|"
            + "year|street|avenue|ave|generation|version|quarter|period|lesson|question|issue|game|option|point|hole|"
            + "inning|seat|gate|door|house|stop|exit|lap|person|car|draft)\\b)", options: .caseInsensitive)

    static func ordinalDays(in text: String) -> [(Range<String.Index>, Int)] {
        ordinalDay.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text), let digits = Range(match.range(withName: "d"), in: text),
                let day = Int(text[digits]), (1...31).contains(day)
            else { return nil }
            if match.range(withName: "the").location == NSNotFound,
                text[..<range.lowerBound].suffix(24).range(of: "\\b(on|by)\\s+$", options: [.regularExpression, .caseInsensitive]) == nil
            {
                return nil
            }
            return (range, day)
        }
    }

    private static let dottedDate = try! NSRegularExpression(
        pattern:
            "(?<![0-9０-９.．,])(?<m>1[0-2]|0?[1-9])[.．](?<d>3[01]|[12][0-9]|0?[1-9])(?![0-9０-９%％]|[.．][0-9])")
    private static let unitsAfterNumber: Set<Character> = Set("元块角毛分钱斤两克吨米寸尺升度倍折岁万亿千百个只件张本次秒天周年月级版星点镑磅刀%％¥￥$€£")
    private static let wordUnitsAfterNumber = [
        "日元", "小时", "公里", "公斤", "厘米", "毫米", "毫升", "英寸", "英里", "美元",
        "美金", "港币", "欧元", "英镑",
    ]
    private static let beforeNumber: Set<Character> = Set("¥￥$€£₩₹+-±=×/")
    private static let measuredBefore = try! NSRegularExpression(
        pattern:
            "(?:(?<![0-9０-９零〇一二两三四五六七八九十百])分|数|率|价|价格|价钱|体温|气温|水温|室温|温度|血压|气压|胎压|血糖|体重|视力"
            + "|成绩|绩点|版|版本|第)\\s*(?:[:：]|是|为)?$")

    private static func measures(_ lead: Substring) -> Bool {
        let tail = String(lead.suffix(12))
        return measuredBefore.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)) != nil
    }

    static func dottedDates(in text: String) -> [(range: Range<String.Index>, month: Int, day: Int)] {
        dottedDate.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text),
                let month = Range(match.range(withName: "m"), in: text).flatMap({ Int(text[$0]) }),
                let day = Range(match.range(withName: "d"), in: text).flatMap({ Int(text[$0]) })
            else { return nil }
            var lead = text[..<range.lowerBound], rest = text[range.upperBound...]
            while let last = lead.last, last.isWhitespace { lead = lead.dropLast() }
            while let first = rest.first, first.isWhitespace { rest = rest.dropFirst() }
            guard !lead.isEmpty || !rest.isEmpty else { return nil }
            if let before = lead.last, isLatin(before) || beforeNumber.contains(before) || measures(lead) { return nil }
            if let after = rest.first,
                after.isASCII && after.isLetter || unitsAfterNumber.contains(after)
                    || wordUnitsAfterNumber.contains(where: rest.hasPrefix)
            {
                return nil
            }
            if partOfDay(before: range.lowerBound, in: text) != nil || dayBefore(range.lowerBound, in: text) { return nil }
            return (range, month, day)
        }
    }

    private static let dottedClock = try! NSRegularExpression(
        pattern:
            "(?<![0-9０-９.．,])(?<h>[0-9]{1,2})[.．](?<m>[0-5][0-9])(?![0-9０-９%％]|[.．][0-9])")
    private static let dayAtEnd = try! NSRegularExpression(
        pattern:
            "(?:今天|明天|后天|今日|明日|[周期拜][一二三四五六日天]|[0-9零〇一二两三四五六七八九十][号號日])\\s*$")

    static func dayBefore(_ index: String.Index, in text: String) -> Bool {
        let lead = String(text[..<index].suffix(12))
        return dayAtEnd.firstMatch(in: lead, range: NSRange(lead.startIndex..., in: lead)) != nil
    }

    static func dottedClocks(in text: String) -> [Clock] {
        dottedClock.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text),
                let hour = Range(match.range(withName: "h"), in: text).flatMap({ Int(text[$0]) }), hour <= 24,
                let minute = Range(match.range(withName: "m"), in: text).flatMap({ Int(text[$0]) }),
                partOfDay(before: range.lowerBound, in: text) != nil || dayBefore(range.lowerBound, in: text)
            else { return nil }
            return Clock(range: range, hour: hour, minute: minute, meridiem: nil)
        }
    }

    private static let yearWord = try! NSRegularExpression(pattern: "明年|今年|后年|\\b(?:next|this)\\s+year\\b", options: .caseInsensitive)

    static func yearWords(in text: String) -> [(range: Range<String.Index>, years: Int)] {
        yearWord.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let range = Range(match.range, in: text) else { return nil }
            let word = text[range].lowercased()
            return (range, word == "明年" || word.hasPrefix("next") ? 1 : word == "后年" ? 2 : 0)
        }
    }

    static func nextTo(_ a: Range<String.Index>, _ b: Range<String.Index>, in text: String) -> Bool {
        let gap: Substring? =
            a.upperBound <= b.lowerBound
            ? text[a.upperBound..<b.lowerBound]
            : b.upperBound <= a.lowerBound ? text[b.upperBound..<a.lowerBound] : nil
        return gap?.allSatisfy { $0.isWhitespace || $0 == "," || $0 == "，" } ?? false
    }

    private static let monthAndDay = try! NSRegularExpression(
        pattern:
            "[0-9零〇一二两三四五六七八九十]\\s*月\\s*[0-9零〇一二两三四五六七八九十]"
            + "|\\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?\\s*[0-9]{1,2}(?![0-9:])"
            + "|(?<![0-9:])[0-9]{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\b"
            + "|(?<![0-9/:.])[0-9]{1,2}\\s*/\\s*[0-9]{1,2}(?![0-9/])", options: .caseInsensitive)

    static func namesMonthAndDay(_ phrase: String) -> Bool {
        monthAndDay.firstMatch(in: phrase, range: NSRange(phrase.startIndex..., in: phrase)) != nil
    }

    static func namesYear(_ phrase: String) -> Bool {
        phrase.range(
            of: "年|[0-9]{4}|\\byear\\b|[0-9]{1,2}\\s*[/.-]\\s*[0-9]{1,2}\\s*[/.-]\\s*[0-9]{2}",
            options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let meals = [
        "breakfast", "brunch", "lunch", "dinner", "supper", "下午茶", "早茶", "夜宵", "宵夜",
        "早饭", "早餐", "午饭", "午餐", "中饭", "晚饭", "晚餐",
    ]
    private static let eveningMeals = ["dinner", "supper", "晚饭", "晚餐", "夜宵", "宵夜"]
    private static let longestMeal = meals.map(\.count).max() ?? 0

    static func withoutMeal(_ range: Range<String.Index>, in source: String) -> Range<String.Index> {
        var lower = range.lowerBound, upper = range.upperBound
        let start = source.index(lower, offsetBy: -longestMeal, limitedBy: source.startIndex) ?? source.startIndex
        let end = source.index(upper, offsetBy: longestMeal, limitedBy: source.endIndex) ?? source.endIndex
        for meal in meals {
            var from = start
            while lower < upper, let found = source.range(of: meal, options: .caseInsensitive, range: from..<end) {
                from = found.upperBound
                guard found.lowerBound < upper else { break }
                guard found.upperBound > lower, isWord(found, in: source) else { continue }
                if found.lowerBound <= lower { lower = found.upperBound } else { upper = found.lowerBound }
            }
        }
        var phrase = source[lower..<max(lower, upper)]
        while let first = phrase.first, first.isWhitespace { phrase = phrase.dropFirst() }
        while let last = phrase.last, last.isWhitespace { phrase = phrase.dropLast() }
        return phrase.startIndex..<phrase.endIndex
    }

    static func hasEveningMeal(_ text: Substring, atEnd: Bool = false) -> Bool {
        var text = text
        while let last = text.last, last.isWhitespace { text = text.dropLast() }
        if atEnd { text = text.suffix(longestMeal + 1) }
        let options: String.CompareOptions = atEnd ? [.caseInsensitive, .backwards, .anchored] : .caseInsensitive
        return eveningMeals.contains { meal in text.range(of: meal, options: options).map { isWord($0, in: text) } ?? false }
    }

    private static func isWord<S: StringProtocol>(_ range: Range<String.Index>, in text: S) -> Bool where S.Index == String.Index {
        guard text[range].first.map(isLatin) == true else { return true }
        return (range.lowerBound == text.startIndex || !isLatin(text[text.index(before: range.lowerBound)]))
            && (range.upperBound == text.endIndex || !isLatin(text[range.upperBound]))
    }

    static func withoutALittle(_ range: Range<String.Index>, in source: String) -> Range<String.Index> {
        var phrase = source[range]
        if phrase.hasSuffix("儿") { phrase = phrase.dropLast() }
        guard phrase.hasSuffix("晚一点") || phrase.hasSuffix("早一点") else { return range }
        phrase = phrase.dropLast(3)
        while let last = phrase.last, last.isWhitespace { phrase = phrase.dropLast() }
        return phrase.startIndex..<phrase.endIndex
    }

    struct Written {
        let original: String
        let text: String
        private let origins: [Range<Int>]

        private static let words = ["明早": "明天早上", "今早": "今天早上", "明晚": "明天晚上"]

        init(_ original: String, reading limit: Int = .max) {
            self.original = original
            let chars = Self.simplified(Array(original.prefix(limit)))
            var text = "", origins: [Range<Int>] = []
            var i = 0
            while i < chars.count {
                var replacement: (word: String, length: Int)?
                if i + 1 < chars.count, let word = Self.words[String(chars[i...(i + 1)])] {
                    replacement = (word, 2)
                } else if chars[i] == "早", Self.clockFollows(chars, from: i + 1) {
                    replacement = ("早上", 1)
                } else if let range = Self.clockRange(chars, from: i) {
                    replacement = range
                }
                if let (word, length) = replacement {
                    text += word
                    origins += Array(repeating: i..<(i + length), count: word.count)
                    i += length
                } else {
                    text.append(chars[i])
                    origins.append(i..<(i + 1))
                    i += 1
                }
            }
            self.text = text
            self.origins = origins
        }

        private static func simplified(_ chars: [Character]) -> [Character] {
            let text = String(chars)
            guard text.containsHan,
                let converted = text.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false).map(Array.init),
                converted.count == chars.count
            else { return chars }
            return converted
        }

        private static func clockRange(_ chars: [Character], from start: Int) -> (word: String, length: Int)? {
            let numerals = "零〇一二两三四五六七八九十"
            guard chars[start].isASCII && chars[start].isNumber || numerals.contains(chars[start]) else { return nil }
            if start > 0, case let before = chars[start - 1],
                before.isASCII && before.isNumber || numerals.contains(before) || "第.．:：".contains(before)
            {
                return nil
            }
            let rest = String(chars[start..<min(start + 24, chars.count)])
            guard let match = clockSpan.firstMatch(in: rest, range: NSRange(rest.startIndex..., in: rest)),
                let whole = Range(match.range, in: rest), let from = Range(match.range(withName: "start"), in: rest)
            else { return nil }
            var word = String(rest[from])
            if !word.contains(where: { $0 == "点" || $0 == "點" }) { word += "点" }
            return (word, rest.distance(from: rest.startIndex, to: whole.upperBound))
        }

        private static let clockSpan: NSRegularExpression = {
            let n = "(?:[0-9]{1,2}|[零〇一二两三四五六七八九十]{1,3})"
            let minutes = "(?:半|一刻|三刻|[0-9]{1,2}分?|[零〇一二两三四五六七八九十]{1,3}分?)"
            return try! NSRegularExpression(
                pattern:
                    "^(?<start>" + n + "(?:\\s*[点點]钟?" + minutes + "?)?)\\s*+[-–—~～到至]\\s*+" + n + "\\s*[点點]" + minutes + "?")
        }()

        private static func clockFollows(_ chars: [Character], from start: Int) -> Bool {
            var i = start
            while i < chars.count, chars[i].isWhitespace { i += 1 }
            let digits = i
            while i < chars.count, chars[i].isASCII && chars[i].isNumber || "零〇一二两三四五六七八九十".contains(chars[i]) { i += 1 }
            guard i > digits, i < chars.count, !(i == digits + 1 && chars[digits] == "一") else { return false }
            return "点點:：".contains(chars[i])
        }

        func originalRange(_ range: Range<String.Index>) -> Range<String.Index> {
            let lower = text.distance(from: text.startIndex, to: range.lowerBound)
            let upper = text.distance(from: text.startIndex, to: range.upperBound)
            let from = lower < origins.count ? origins[lower].lowerBound : origins.last?.upperBound ?? 0
            let to = upper > lower ? origins[min(upper, origins.count) - 1].upperBound : from
            return original.index(original.startIndex, offsetBy: from)..<original.index(original.startIndex, offsetBy: to)
        }
    }

    struct Duration: Equatable {
        enum Unit: Equatable { case minute, hour, day, week, month }
        var range: Range<String.Index>
        var amount: Double
        var unit: Unit
        var time: Time?
        var extent: Range<String.Index>

        init(range: Range<String.Index>, amount: Double, unit: Unit) {
            self.range = range
            self.amount = amount
            self.unit = unit
            extent = range
        }

        var isDays: Bool { unit == .day || unit == .week || unit == .month }
    }

    private static let chineseDuration = try! NSRegularExpression(
        pattern:
            "(?:(?<n>(?<![0-9.])[0-9]++(?:\\.[0-9]++)?|(?<![零〇一二两三四五六七八九十])[零〇一二两三四五六七八九十]++)\\s*+(?:个\\s*+)?"
            + "(?:(?<plushalf>半)\\s*+)?|(?<half>半)\\s*+(?:个\\s*+)?)"
            + "(?<unit>分钟|小时|钟头|天|日|周|星期|礼拜|(?<=个)月)\\s*+(?:以后|之后|后)")
    private static let englishAmount =
        "(?:(?<n>[0-9]+(?:\\.[0-9]+)?)\\s*|(?<w>an?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|"
        + "twelve|fifteen|twenty|thirty|forty-five|forty|fifty|sixty|ninety)\\s+|(?<half>half\\s+an?)\\s+)"
        + "(?<unit>months?|minutes?|mins?|m|hours?|hrs?|h|days?|weeks?)(?<plushalf>\\s+and\\s+a\\s+half)?"
    private static let englishDurations = [
        "\\b(?:in|after)\\s+" + englishAmount + "\\b",
        "\\b" + englishAmount + "\\s+(?:from\\s+now|later)\\b",
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    private static let englishNumbers: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20, "thirty": 30,
        "forty": 40, "forty-five": 45, "fifty": 50, "sixty": 60, "ninety": 90,
    ]

    static func durations(in text: String) -> [Duration] {
        let whole = NSRange(text.startIndex..., in: text)
        return ([(chineseDuration, false)] + englishDurations.map { ($0, true) }).flatMap { regex, english in
            regex.matches(in: text, range: whole).compactMap { match -> Duration? in
                func group(_ name: String) -> String? {
                    guard english || name != "w" else { return nil }
                    return Range(match.range(withName: name), in: text).map { String(text[$0]).lowercased() }
                }
                guard let range = Range(match.range, in: text), let unitWord = group("unit") else { return nil }
                let unit: Duration.Unit
                switch unitWord {
                case "分钟", "minute", "minutes", "min", "mins", "m": unit = .minute
                case "小时", "钟头", "hour", "hours", "hr", "hrs", "h": unit = .hour
                case "天", "日", "day", "days": unit = .day
                case "月", "month", "months": unit = .month
                default: unit = .week
                }
                var amount: Double
                if group("half") != nil {
                    amount = 0.5
                } else if let n = group("n") ?? group("w"),
                    let value = Double(n) ?? englishNumbers[n] ?? chineseNumber(n).map(Double.init)
                {
                    amount = value + (group("plushalf") != nil ? 0.5 : 0)
                } else {
                    return nil
                }
                if unit == .day || unit == .week || unit == .month { guard amount == amount.rounded() else { return nil } }
                guard amount > 0, amount <= 10_000 else { return nil }
                return Duration(range: range, amount: amount, unit: unit)
            }
        }.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    static func chineseNumber(_ text: String) -> Int? {
        let digits: [Character: Int] = [
            "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5,
            "六": 6, "七": 7, "八": 8, "九": 9,
        ]
        let chars = Array(text)
        guard let ten = chars.firstIndex(of: "十") else {
            if chars.count == 2, chars[0] == "零" || chars[0] == "〇" { return digits[chars[1]] }
            return chars.count == 1 ? digits[chars[0]] : nil
        }
        let before = chars[..<ten], after = chars[(ten + 1)...]
        guard before.count <= 1, after.count <= 1 else { return nil }
        let tens = before.first.map { digits[$0] } ?? 1, ones = after.first.map { digits[$0] } ?? 0
        guard let tens, let ones else { return nil }
        return tens * 10 + ones
    }

    private static func number(_ text: String) -> Int? { Int(text) ?? chineseNumber(text) }

    static func mentionsTime(_ phrase: String) -> Bool {
        let lower = phrase.lowercased()
        let words = [
            "凌晨", "早上", "早晨", "上午", "中午", "正午", "下午", "傍晚", "晚", "夜", "早",
            "noon", "midnight", "morning", "afternoon", "evening", "tonight", "night",
        ]
        if words.contains(where: lower.contains) { return true }
        let clock =
            "[0-9][\\s]*[:：][\\s]*[0-9]|[0-9零〇一二两三四五六七八九十][\\s]*[点點时時]|[0-9][\\s]*(am|pm|a\\.m\\.|p\\.m\\.)"
            + "|\\bat\\s+[0-9]|o'?clock"
        return lower.range(of: clock, options: .regularExpression) != nil
    }

    static func mentionsDay(_ phrase: String) -> Bool {
        let chinese = ["今", "明", "昨", "后天", "前天", "周", "星期", "礼拜", "号", "日", "月", "年"]
        if chinese.contains(where: phrase.contains) { return true }
        let lower = phrase.lowercased()
        let english = [
            "today", "tonight", "tomorrow", "yesterday", "this", "next", "last", "week", "month", "year",
            "mon", "tue", "wed", "thu", "fri", "sat", "sun",
            "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
        ]
        let words = lower.split(whereSeparator: { !$0.isLetter })
        if words.contains(where: { word in english.contains(where: { word.hasPrefix($0) }) }) { return true }
        return lower.range(
            of: "(?<![:0-9])[0-9]{1,4}\\s*[/-]\\s*[0-9]{1,2}(?![:0-9])|[0-9](st|nd|rd|th)\\b",
            options: .regularExpression) != nil
    }

    private static let repeatBefore = try! NSRegularExpression(
        pattern:
            "每\\s*个?\\s*(?:天|日|晚上|晚|早上|早晨|早|夜里|夜|周末|周|星期|礼拜|月|年)?\\s*的?\\s*$"
            + "|\\b(?:every|each)\\s+(?:other\\s+)?(?:(?:day|morning|afternoon|evening|night|week|weekday|month|year)\\s+)?"
            + "(?:(?:at|on|in)\\s+)?(?:the\\s+)?$"
            + "|\\b(?:daily|nightly|weekly|monthly|yearly|annually)\\s+(?:(?:at|on)\\s+)?(?:the\\s+)?$", options: .caseInsensitive)

    static func repeatMarker(before index: String.Index, in text: String) -> String? {
        let lead = String(text[..<index].suffix(40))
        guard let match = repeatBefore.firstMatch(in: lead, range: NSRange(lead.startIndex..., in: lead)),
            let range = Range(match.range, in: lead)
        else { return nil }
        return String(lead[range])
    }

    static func repeatStep(marker: String, phrase: String) -> DateComponents {
        func has(_ pattern: String, _ text: String) -> Bool {
            text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
        if has("[天日晚早夜]|day|morning|afternoon|evening|night|daily|nightly", marker) { return DateComponents(day: 1) }
        if has("[周星礼]|week", marker) { return DateComponents(day: 7) }
        if has("月|month", marker) { return DateComponents(month: 1) }
        if has("年|year|annual", marker) { return DateComponents(year: 1) }
        if has("周|星期|礼拜|weekend|\\b" + englishWeekday + "\\b", phrase) { return DateComponents(day: 7) }
        if namesMonthAndDay(phrase) || has("年[底末]|end of (?:the |this |next )?year|元旦|圣诞", phrase) { return DateComponents(year: 1) }
        if has("[0-9零〇一二两三四五六七八九十]\\s*[号號日]|[0-9](st|nd|rd|th)\\b|月[底末初]|end of", phrase) { return DateComponents(month: 1) }
        return DateComponents(day: 1)
    }

    static func title(_ text: String, without ranges: [Range<String.Index>]) -> String {
        var result = text
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            let lower = text.distance(from: text.startIndex, to: range.lowerBound)
            let upper = text.distance(from: text.startIndex, to: range.upperBound)
            result = cut(result, result.index(result.startIndex, offsetBy: lower)..<result.index(result.startIndex, offsetBy: upper))
        }
        result = trimmed(result)
        while true {
            if let lead = leads.first(where: result.hasPrefix) {
                result = trimmed(String(result.dropFirst(lead.count)))
            } else if let lead = result.range(of: "^remind me(\\s+to)?\\b", options: [.regularExpression, .caseInsensitive]) {
                result.removeSubrange(lead)
                result = trimmed(result)
            } else {
                return result
            }
        }
    }

    private static func cut(_ text: String, _ range: Range<String.Index>) -> String {
        let range = withBrackets(range, in: text)
        var before = String(text[..<range.lowerBound]), after = String(text[range.upperBound...])
        func trim() {
            while let last = before.last, last.isWhitespace { before.removeLast() }
            while let first = after.first, first.isWhitespace { after.removeFirst() }
        }
        trim()
        if let dangling = before.range(
            of: "(^|\\s)(?:(?:at|on|by|around|before|over)\\s+the|at|on|by|around|before|the)$",
            options: [.regularExpression, .caseInsensitive])
        {
            before.removeSubrange(dangling)
        } else if let last = before.last, last == "在" || last == "于", standsAlone(before.dropLast()) {
            before.removeLast()
        }
        if let lead = ["之前", "以前", "之内", "以内", "左右", "的"].first(where: after.hasPrefix) {
            after.removeFirst(lead.count)
        } else if after.hasPrefix("前"),
            verbsAfterQian.contains(where: after.dropFirst().hasPrefix)
                || !(after.dropFirst().first.map(wordsWithQian.contains) ?? false)
        {
            after.removeFirst()
        }
        trim()
        var spaced = text[..<range.lowerBound].last?.isWhitespace == true && text[range.upperBound...].first?.isWhitespace == true
        while let open = before.last, let close = after.first, brackets.contains(where: { $0.open == open && $0.close == close }) {
            before.removeLast()
            after.removeFirst()
            spaced = before.last?.isWhitespace == true && after.first?.isWhitespace == true
            trim()
        }
        if before.isEmpty || before.last?.isPunctuation == true || leads.contains(before) {
            if after.hasPrefix("是"), !["是否", "是不是", "是非"].contains(where: after.hasPrefix) {
                after.removeFirst()
            } else if let word = after.range(of: "^is(?=\\s)", options: [.regularExpression, .caseInsensitive]) {
                after.removeSubrange(word)
            }
            trim()
        }
        var joint = ""
        if let last = before.last, let first = after.first, !first.isPunctuation, !"([（【「“".contains(last),
            spaced || isLatin(last) && isLatin(first)
        {
            joint = " "
        }
        return before + joint + after
    }

    private static let brackets: [(open: Character, close: Character)] = [("（", "）"), ("(", ")"), ("【", "】"), ("[", "]"), ("「", "」")]

    static func withBrackets(_ range: Range<String.Index>, in text: String) -> Range<String.Index> {
        var lower = range.lowerBound, upper = range.upperBound
        for (open, close) in brackets {
            let inside = text[lower..<upper]
            let opens = inside.filter { $0 == open }.count, closes = inside.filter { $0 == close }.count
            if opens > closes, upper < text.endIndex, text[upper] == close {
                upper = text.index(after: upper)
            } else if closes > opens, lower > text.startIndex, text[text.index(before: lower)] == open {
                lower = text.index(before: lower)
            }
        }
        return lower..<upper
    }

    private static func standsAlone(_ prefix: Substring) -> Bool {
        guard let last = prefix.last else { return true }
        return last.isWhitespace || last.isPunctuation || last == "我"
    }

    private static let wordsWithQian: Set<Character> = Set("台面往门排任端提方辈进线后夕景途锋妻夫天年者身额沿卫列")
    private static let verbsAfterQian = ["提交", "提供", "提出", "提醒", "列出", "进行"]
    private static let leads = ["提醒我一下", "提醒一下", "提醒我", "记得"]

    private static let trimmedCharacters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "，。、；：！？,.;:!?…·~～-—–"))

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: trimmedCharacters) }

    private static func isLatin(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }
}
