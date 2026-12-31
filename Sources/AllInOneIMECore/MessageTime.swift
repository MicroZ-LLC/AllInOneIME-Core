import Foundation

struct MessageTime: Equatable {
    enum Day: Equatable {
        case unstated
        case date(Int)
        case monthDay(Int)
        case relative(Int)
        case weekday(Int)
        case text(String)
    }

    var minutes: Int
    var hadMeridiem: Bool
    var day: Day

    init?(_ text: String) {
        var rest = text.lowercased()
        guard let clock = ClockReading.take(from: &rest) else { return nil }
        let meridiem = Meridiem.take(from: &rest)
        guard let hour = meridiem == nil ? clock.hour : meridiem?.hour(from: clock.hour) else { return nil }
        minutes = hour * 60 + clock.minute
        hadMeridiem = meridiem != nil
        day = Day(rest)
    }

    private static let hourAlone = LinePattern(#"(?<![\d:.])\d{1,2}(?= ?[ap](?:\.m\.|m(?![a-z])))"#)

    static func day(of text: String) -> Day {
        var rest = text.lowercased()
        if ClockReading.take(from: &rest) == nil { rest = hourAlone.blanked(in: rest) }
        _ = Meridiem.take(from: &rest)
        return Day(rest)
    }

    func pause(until later: MessageTime) -> Int? {
        guard hadMeridiem == later.hadMeridiem, let days = day.days(until: later.day) else { return nil }
        return days * 1440 + later.minutes - minutes
    }
}

private struct ClockReading {
    let hour: Int
    let minute: Int

    private static let shape = LinePattern(#"(?<!\d)(\d{1,2})[:：](\d{2})(?:[:：]\d{2})?(?!\d)"#)

    static func take(from text: inout String) -> ClockReading? {
        guard let found = TextMatch(shape, in: text),
            let hour = found.number(1), let minute = found.number(2), hour < 24, minute < 60
        else { return nil }
        text.replaceSubrange(found.range, with: " ")
        return ClockReading(hour: hour, minute: minute)
    }
}

private enum Meridiem {
    case morning, afternoon, noon, evening

    private static let patterns: [(LinePattern, Meridiem)] = [
        (LinePattern(#"(?<![a-z])a(?:\.m\.|m(?![a-z]))"#), .morning),
        (LinePattern(#"(?<![a-z])p(?:\.m\.|m(?![a-z]))"#), .afternoon),
        (LinePattern("上午|早上|凌晨|午前"), .morning),
        (LinePattern("下午|傍晚|午後"), .afternoon),
        (LinePattern("晚上"), .evening),
        (LinePattern("中午"), .noon),
    ]

    static func take(from text: inout String) -> Meridiem? {
        for (pattern, meridiem) in patterns {
            guard let range = pattern.range(in: text) else { continue }
            text.replaceSubrange(range, with: " ")
            return meridiem
        }
        return nil
    }

    func hour(from hour: Int) -> Int? {
        switch self {
        case .morning: return hour == 12 ? 0 : hour
        case .afternoon: return hour < 12 ? hour + 12 : hour
        case .evening where hour == 12: return nil
        case .evening: return hour < 12 ? hour + 12 : hour
        case .noon: return hour == 1 || hour == 2 ? hour + 12 : hour
        }
    }
}

extension MessageTime.Day {
    private static let bracketedWeekday = LinePattern("[(（][月火水木金土日][)）]")

    fileprivate init(_ text: String) {
        let words = Self.bracketedWeekday.blanked(in: text)
            .split { $0.isWhitespace || ",，、·[]()（）".contains($0) }.filter { $0 != "at" }
        let normalised = words.joined(separator: " ")
        if normalised.isEmpty {
            self = .unstated
        } else if let day = Self.named(normalised) ?? Self.calendarDay(normalised) {
            self = day
        } else {
            self = Self.calendarDay(Self.withoutWeekday(words)) ?? .text(normalised)
        }
    }

    fileprivate func days(until later: MessageTime.Day) -> Int? {
        switch (self, later) {
        case (.unstated, .unstated): return 0
        case let (.date(first), .date(second)): return second - first
        case let (.monthDay(first), .monthDay(second)): return second - first
        case let (.relative(first), .relative(second)): return second - first
        case let (.weekday(first), .weekday(second)): return (second - first + 7) % 7
        case let (.text(first), .text(second)): return first == second ? 0 : nil
        default: return nil
        }
    }

    private static let relativeDays = ["前天": -2, "一昨日": -2, "昨天": -1, "昨日": -1, "yesterday": -1, "今天": 0, "今日": 0, "today": 0]

    private static let weekdays: [String: Int] = {
        let names = [
            ["monday", "mon"], ["tuesday", "tue", "tues"], ["wednesday", "wed"], ["thursday", "thu", "thur", "thurs"],
            ["friday", "fri"], ["saturday", "sat"], ["sunday", "sun"],
        ]
        var days: [String: Int] = ["周天": 6, "週天": 6, "星期天": 6]
        for (day, forms) in names.enumerated() { for form in forms { days[form] = day } }
        for (day, numeral) in ["一", "二", "三", "四", "五", "六", "日"].enumerated() {
            for week in ["周", "週", "星期"] { days[week + numeral] = day }
        }
        for (day, name) in ["月", "火", "水", "木", "金", "土", "日"].enumerated() {
            for form in ["曜日", "曜"] { days[name + form] = day }
        }
        return days
    }()

    private static func named(_ text: String) -> MessageTime.Day? {
        if let offset = relativeDays[text] { return .relative(offset) }
        return weekdays[text].map { .weekday($0) }
    }

    private static func withoutWeekday(_ words: [Substring]) -> String {
        words.filter { weekdays[String($0)] == nil }.joined(separator: " ")
    }

    private static let monthName =
        "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|"
        + "sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\\.?"
    private static let dayNumber = "(\\d{1,2})(?:st|nd|rd|th)?"
    private static let yearFirst = LinePattern(#"^(\d{4})(?:[-/.]|年 ?)(\d{1,2})(?:[-/.]|月 ?)(\d{1,2})[日号]?$"#)
    private static let monthFirst = LinePattern("^\(monthName) ?\(dayNumber)(?: (\\d{4}))?$")
    private static let dayFirst = LinePattern("^\(dayNumber) \(monthName)(?: (\\d{4}))?$")
    private static let chineseDay = LinePattern(#"^(\d{1,2})月 ?(\d{1,2})[日号]$"#)

    private static func calendarDay(_ text: String) -> MessageTime.Day? {
        if let found = TextMatch(yearFirst, in: text) {
            return dated(year: found.number(1), month: found.number(2), day: found.number(3))
        }
        if let found = TextMatch(monthFirst, in: text) {
            return dated(year: found.number(3), month: monthNumber(found.text(1)), day: found.number(2))
        }
        if let found = TextMatch(dayFirst, in: text) {
            return dated(year: found.number(3), month: monthNumber(found.text(2)), day: found.number(1))
        }
        if let found = TextMatch(chineseDay, in: text) {
            return dated(year: nil, month: found.number(1), day: found.number(2))
        }
        return nil
    }

    private static func monthNumber(_ name: String?) -> Int? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return name.flatMap { months.firstIndex(of: String($0.prefix(3))) }.map { $0 + 1 }
    }

    private static func dated(year: Int?, month: Int?, day: Int?) -> MessageTime.Day? {
        let lengths = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard let month, let day, (1...12).contains(month), day >= 1 else { return nil }
        let leap = year.map { $0 % 4 == 0 && ($0 % 100 != 0 || $0 % 400 == 0) } ?? false
        guard day <= lengths[month - 1] + (leap && month == 2 ? 1 : 0) else { return nil }
        let ordinal = lengths[..<(month - 1)].reduce(0, +) + day
        guard let year else { return .monthDay(ordinal) }
        let earlier = year - 1
        let yearStart = earlier * 365 + earlier / 4 - earlier / 100 + earlier / 400
        return .date(yearStart + ordinal + (leap && month > 2 ? 1 : 0))
    }
}

private struct TextMatch {
    let range: Range<String.Index>
    private let groups: [String?]

    init?(_ pattern: LinePattern, in text: String) {
        guard let result = pattern.match(in: text), let range = Range(result.range, in: text) else { return nil }
        self.range = range
        groups = (0..<result.numberOfRanges).map { Range(result.range(at: $0), in: text).map { String(text[$0]) } }
    }

    func text(_ group: Int) -> String? { groups[group] }

    func number(_ group: Int) -> Int? { groups[group].flatMap { Int($0.compactMap { $0.wholeNumberValue.map(String.init) }.joined()) } }
}
