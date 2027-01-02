import Foundation

public struct WrittenDates: DateDetector {
    private struct Day {
        var date: Date
        var found: ReminderPattern.Found
    }

    private let calendar: Calendar?

    public init(calendar: Calendar? = nil) { self.calendar = calendar }

    public func dates(in text: String) -> [ReminderParser.Match] { dates(in: text, now: Platform.current.clock.now) }

    func dates(in text: String, now: Date) -> [ReminderParser.Match] {
        let calendar = calendar ?? ReminderParser.localCalendar
        let today = calendar.startOfDay(for: now)
        let days: [(ReminderPattern, (ReminderPattern.Found) -> Date?)] = [
            (Self.chinese, { chineseDay($0, today, calendar) }), (Self.english, { englishDay($0, today, calendar) }),
            (Self.numbers, { numberedDay($0, today, calendar) }), (Self.european, { europeanDay($0, today, calendar) }),
        ]
        let found = days.flatMap { pattern, read in
            pattern.all(in: text).compactMap { found in read(found).map { Day(date: $0, found: found) } }
        }.sorted { ($0.found.range.lowerBound, $1.found.range.upperBound) < ($1.found.range.lowerBound, $0.found.range.upperBound) }
        var matches: [ReminderParser.Match] = []
        for day in found where matches.last.map({ $0.range.upperBound <= day.found.range.lowerBound }) ?? true {
            let part = ["zhpart", "enpart", "ennight"].lazy.compactMap { day.found[$0] }.first
            var (range, hour, minute) = (day.found.range, part.flatMap(Self.hour) ?? 12, 0)
            if let (end, clock) = Self.chineseClock(after: range.upperBound, in: text),
                let written = part.map({ ReminderParser.hour(clock.hour, in: $0) }) ?? clock.hour, written < 24
            {
                (range, hour, minute) = (range.lowerBound..<end, written, clock.minute)
            }
            guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day.date) else { continue }
            matches.append(ReminderParser.Match(range: range, date: date))
        }
        return matches
    }

    private static let longestClock = 16

    private static func chineseClock(after day: String.Index, in text: String) -> (end: String.Index, clock: ReminderParser.Clock)? {
        let rest = String(text[day...].prefix(longestClock))
        guard let clock = ReminderParser.clocks(in: rest).first, rest[..<clock.range.lowerBound].allSatisfy(\.isWhitespace),
            rest[clock.range].contains(where: { "点點".contains($0) })
        else { return nil }
        return (text.index(day, offsetBy: rest.distance(from: rest.startIndex, to: clock.range.upperBound)), clock)
    }

    private func chineseDay(_ found: ReminderPattern.Found, _ today: Date, _ calendar: Calendar) -> Date? {
        if let month = found["month"].flatMap(Self.number), let day = found["day"].flatMap(Self.number) {
            return date(found["year"].flatMap(Self.number), month, day, today, calendar)
        }
        if let weekday = found["weekday"]?.first.flatMap({ Self.chineseWeekdays[$0] }) {
            let weeks = ["上上": -2, "上": -1, "下": 1, "下下": 2][found["week"] ?? ""]
            let from = (calendar.component(.weekday, from: today) + 5) % 7
            let days = weeks.map { 7 * $0 + weekday - from } ?? (found["week"] == nil ? (weekday - from + 7) % 7 : weekday - from)
            return calendar.date(byAdding: .day, value: days, to: today)
        }
        return calendar.date(byAdding: .day, value: found["name"].flatMap { Self.chineseDays[$0] } ?? 0, to: today)
    }

    private func englishDay(_ found: ReminderPattern.Found, _ today: Date, _ calendar: Calendar) -> Date? {
        if let month = (found["month"] ?? found["month2"]).flatMap({ Self.months.firstIndex(of: $0.prefix(3).lowercased()) }) {
            guard let day = (found["day"] ?? found["day2"]).flatMap({ Int($0) }) else { return nil }
            return date((found["year"] ?? found["year2"]).flatMap { Int($0) }, month + 1, day, today, calendar)
        }
        if let day = found["day3"].flatMap({ Int($0) }) {
            let months = found["which3"]?.lowercased() == "next" ? 1 : 0
            guard let month = calendar.date(byAdding: .month, value: months, to: today) else { return nil }
            return date(calendar.component(.year, from: month), calendar.component(.month, from: month), day, today, calendar)
        }
        if let weekday = found["weekday"].flatMap({ ReminderParser.weekdayIndex($0[...]) }) {
            return day(weekday, found["which"]?.lowercased(), today, calendar)
        }
        let name = (found["name"] ?? found["ennight"] ?? "").lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return calendar.date(byAdding: .day, value: Self.englishDays[name] ?? 0, to: today)
    }

    private func day(_ weekday: Int, _ which: String?, _ today: Date, _ calendar: Calendar) -> Date? {
        let from = (calendar.component(.weekday, from: today) + 5) % 7
        let days: Int =
            switch which {
            case "next": 7 + weekday - from
            case "last": weekday < from ? weekday - from : weekday - from - 7
            case "this": weekday - from
            default: (weekday - from + 7) % 7
            }
        return calendar.date(byAdding: .day, value: days, to: today)
    }

    private func numberedDay(_ found: ReminderPattern.Found, _ today: Date, _ calendar: Calendar) -> Date? {
        func number(_ name: String) -> Int? { found[name].flatMap { Int($0) } }
        if let year = number("year"), let month = number("month"), let day = number("day") {
            return date(year, month, day, today, calendar)
        }
        guard let first = number("first"), let second = number("second") else { return nil }
        let year = number("last").map { $0 < 100 ? 2000 + $0 : $0 }
        let dayFirst = Self.dayComesFirst(Locale.autoupdatingCurrent)
        let (month, day) = dayFirst ? (second, first) : (first, second)
        return date(year, month, day, today, calendar) ?? date(year, day, month, today, calendar)
    }

    private func europeanDay(_ found: ReminderPattern.Found, _ today: Date, _ calendar: Calendar) -> Date? {
        guard let name = found["word"]?.lowercased() else { return nil }
        if let days = Self.europeanDays[name] { return calendar.date(byAdding: .day, value: days, to: today) }
        return Self.europeanWeekdays[name].flatMap { day($0, nil, today, calendar) }
    }

    private func date(_ year: Int?, _ month: Int, _ day: Int, _ today: Date, _ calendar: Calendar) -> Date? {
        let written = DateComponents(year: year ?? calendar.component(.year, from: today), month: month, day: day)
        guard (1...12).contains(month), (1...31).contains(day), let date = calendar.date(from: written),
            calendar.component(.day, from: date) == day
        else { return nil }
        return date
    }

    static func dayComesFirst(_ locale: Locale) -> Bool {
        let order = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "M/d"
        guard let day = order.firstIndex(of: "d"), let month = order.firstIndex(of: "M") else { return false }
        return day < month
    }

    private static func number(_ written: String) -> Int? {
        if written.count == 4, Int(written) == nil {
            let digits = written.compactMap { ReminderParser.chineseNumber(String($0)) }
            return digits.count == 4 ? digits.reduce(0) { $0 * 10 + $1 } : nil
        }
        return Int(written) ?? ReminderParser.chineseNumber(written)
    }

    private static func hour(_ part: String) -> Int? {
        let part = part.lowercased()
        return hours.first { part.contains($0.word) }?.hour
    }
}

extension WrittenDates {
    private static let hours: [(word: String, hour: Int)] = [
        ("凌晨", 3), ("半夜", 0), ("午夜", 0), ("中午", 12), ("正午", 12), ("上午", 10), ("下午", 15), ("傍晚", 18), ("早", 9), ("晨", 9),
        ("晚", 20), ("夜", 20), ("afternoon", 15), ("morning", 9), ("evening", 20), ("night", 20),
    ]
    private static let chineseWeekdays: [Character: Int] = ["一": 0, "二": 1, "三": 2, "四": 3, "五": 4, "六": 5, "日": 6, "天": 6]
    private static let chineseDays = [
        "今天": 0, "今日": 0, "今": 0, "明天": 1, "明日": 1, "明": 1, "后天": 2, "後天": 2, "大后天": 3, "大後天": 3, "昨天": -1, "昨日": -1, "昨": -1,
        "前天": -2, "大前天": -3,
    ]
    private static let englishDays = [
        "today": 0, "tonight": 0, "tomorrow": 1, "the day after tomorrow": 2, "day after tomorrow": 2, "yesterday": -1, "last night": -1,
    ]
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let europeanDays = [
        "heute": 0, "morgen": 1, "übermorgen": 2, "hoy": 0, "mañana": 1, "pasado mañana": 2, "aujourd'hui": 0, "aujourd’hui": 0,
        "demain": 1,
        "après-demain": 2, "hoje": 0, "amanhã": 1, "depois de amanhã": 2,
    ]
    private static let europeanWeekdays: [String: Int] = {
        let names = [
            ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"],
            ["lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"],
            ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"],
            ["segunda-feira", "terça-feira", "quarta-feira", "quinta-feira", "sexta-feira"],
        ]
        return Dictionary(names.flatMap { $0.enumerated().map { ($0.element, $0.offset) } }) { first, _ in first }
    }()

    private static let chinese: ReminderPattern = {
        let part = "凌晨|早上|早晨|清晨|上午|中午|正午|下午|傍晚|晚上|夜里|夜间|半夜|午夜"
        let n = "[0-9]{1,2}|[一二三四五六七八九十]{1,3}"
        return ReminderPattern(
            "(?:(?<name>大[后後前]天|[今明昨]天|[今明昨]日|[后後前]天|[今明昨](?=[早晚晨夜]))"
                + "|(?<week>上上|下下|[上下这這本])?个?(?:周|週|星期|礼拜|禮拜)(?<weekday>[一二三四五六日天])(?!年|级|到周|次(?!日)|趟|遍)"
                + "|(?<![0-9])(?:(?<year>[0-9]{4}|[零〇一二三四五六七八九]{4})\\s*年\\s*)?"
                + "(?<![0-9零〇一二三四五六七八九十])(?<month>\(n))\\s*月\\s*(?<day>\(n))\\s*[日号號](?![楼樓线線])"
                + "|(?=(?:\(part))(?![好安茶])))的?\\s*(?<zhpart>\(part)|(?<=[今明昨])[早晚晨夜](?![饭飯餐点點会會]))?",
            groups: ["name", "week", "weekday", "year", "month", "day", "zhpart"])
    }()

    private static let english: ReminderPattern = {
        let month =
            "(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|(?-i:May)|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
        let follows = "at|by|in|from|to|and|with|morning|afternoon|evening|night|noon"
        let alsoWords =
            "(?-i:(?<=[^.!?\\n]\\s)(?:Mon|Tue))|(?<=\\b(?:on|this|next|last)\\s)(?:mon|tue)"
            + "|(?:mon|tue)(?=\\.?\\s*(?:$|[0-9,;:!?)]|\\b(?:\(follows))\\b))"
        let weekday = "monday|tues(?:day)?|\(alsoWords)|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|saturday|sunday|(?-i:Sat|Sun)"
        let part = "(?:\\s+(?:in\\s+the\\s+)?(?<enpart>morning|afternoon|evening|night)\\b)?"
        return ReminderPattern(
            "\\b(?:(?:on\\s+)?(?<month>\(month))\\.?\\s+(?<day>[0-9]{1,2})(?:st|nd|rd|th)?\\b(?![:%])(?:,?\\s+(?<year>20[0-9]{2})\\b)?"
                + "|(?:on\\s+)?(?:the\\s+)?(?<day2>[0-9]{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?(?<month2>\(month))\\b\\.?(?:,?\\s+(?<year2>20[0-9]{2})\\b)?"
                + "|(?:on\\s+)?(?:the\\s+)?(?<day3>[0-9]{1,2})(?:st|nd|rd|th)\\s+(?:of\\s+)?(?<which3>this|next)\\s+month\\b"
                + "|(?:(?:on\\s+)?(?:(?<which>this|next|last)\\s+)?(?<weekday>\(weekday))\\b\\.?"
                + "|(?<name>today|tomorrow|yesterday|(?:the\\s+)?day\\s+after\\s+tomorrow)\\b|this(?=\\s+(?:morning|afternoon|evening)))\(part)"
                + "|(?<ennight>tonight|last\\s+night)\\b)",
            groups: ["month", "day", "year", "day2", "month2", "year2", "day3", "which3", "which", "weekday", "name", "enpart", "ennight"])
    }()

    private static let numbers = ReminderPattern(
        "(?<![0-9/.\\-])(?!24/7(?![0-9/]))(?:(?<year>20[0-9]{2})([/.\\-])(?<month>[0-9]{1,2})\\2(?<day>[0-9]{1,2})"
            + "|(?<first>[0-9]{1,2})/(?<second>[0-9]{1,2})(?:/(?<last>20[0-9]{2}|[0-9]{2}))?)(?![0-9/\\-]|\\.[0-9]|\\s*(?:cups?|of|tsp|tbsp|lbs?|inch|%|杯|磅|斤|勺|[个個]))",
        groups: ["year", "month", "day", "first", "second", "last"])

    private static let european: ReminderPattern = {
        let mornings = [
            "morgen": "(?<!\\b(?:guten|heute|gestern|jeden|diesen|am)\\s)morgen", "mañana": "(?<!\\b(?:la|esta|cada)\\s)mañana",
        ]
        let words = (Array(europeanDays.keys) + Array(europeanWeekdays.keys)).sorted { ($0.count, $0) > ($1.count, $1) }
            .map { mornings[$0] ?? $0 }
        return ReminderPattern("(?<![\\p{L}-])(?<word>\(words.joined(separator: "|")))(?![\\p{L}-])", groups: ["word"])
    }()
}
