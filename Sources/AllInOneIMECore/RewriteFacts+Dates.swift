import Foundation

enum RewriteDates {
    private static let chineseCount = "[0-9]{1,2}|[一二三四五六七八九十]{1,3}"
    private static let month =
        "(?:January|February|March|April|May|June|July|August|September|October|November|December"
        + "|Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sept|Sep|Oct|Nov|Dec)\\b\\.?"
    private static let iso = rewritePattern("(?<![0-9])([0-9]{4})-([0-9]{1,2})-([0-9]{1,2})(?![0-9])")
    private static let chinese = rewritePattern("(?:([0-9]{4})\\s*年\\s*)?(?<![0-9])(\(chineseCount))\\s*月\\s*(\(chineseCount))\\s*[日号號]")
    private static let slash = rewritePattern("(?<![0-9/.])([0-9]{1,2})/([0-9]{1,2})(?![0-9/])")
    private static let monthDay = rewritePattern("\\b(\(month))\\s*([0-9]{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s*([0-9]{4})\\b)?")
    private static let dayMonth = rewritePattern("\\b([0-9]{1,2})(?:st|nd|rd|th)?\\s+(?:of\\s+)?(\(month))")
    private static let monthAlone = rewritePattern(
        "\\b(?:in|by|since|until|next|last|this|of|In|By|Since|Until|Next|Last|This)\\s+(\(month))")
    private static let ordinal = rewritePattern("\\b(?:the)\\s+([0-9]{1,2})(?:st|nd|rd|th)\\b")
    private static let year = rewritePattern("(?<![0-9])((?:19|20)[0-9]{2})\\s*年")
    private static let chineseMonth = rewritePattern("(?<![0-9])(\(chineseCount))\\s*月(?![0-9一二三四五六七八九十])")
    private static let chineseDay = rewritePattern("(?<![0-9第])([0-9]{1,2}|[二三四五六七八九十]{1,3})\\s*[号號日](?![线線楼樓房码碼院门門桌机機厅版车車馆子])")
    private static let chineseWeekday = rewritePattern(
        "(?!(?<=[每一两兩])(?:周|星期|礼拜|週|禮拜)[一二三四五六日天][次天节節课課个個回遍场場])"
            + "(下下|下|上上|上|这|這|本)?个?(?:周|星期|礼拜|週|禮拜)([一二三四五六日天]|[1-6](?![0-9:：.]|\\s?\(RewriteUnits.han)))(?!次)")
    private static let englishWeekday = rewritePattern(
        "\\b(?:((?i:next|last|this))\\s+)?((?i:monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
            + "|(?:Mon|Tues|Tue|Wed|Thurs|Thur|Thu|Fri)\\b\\.?)(?![A-Za-z])")

    private typealias Read = (RewriteText.Match) -> RewriteValue.Meaning?

    static func values(in text: RewriteText) -> [RewriteValue] {
        var reading = text, out: [RewriteValue] = []
        let rules: [(NSRegularExpression?, Read, Int)] = [
            (iso, { date(number($0.groups[1]), number($0.groups[2]), number($0.groups[3])) }, 0),
            (chinese, { date(number($0.groups[1]), number($0.groups[2]), number($0.groups[3])) }, 0),
            (slash, { date(nil, number($0.groups[1]), number($0.groups[2])) }, 0),
            (monthDay, { date(number($0.groups[3]), monthNumber($0.groups[1]), number($0.groups[2])) }, 0),
            (dayMonth, { date(nil, monthNumber($0.groups[2]), number($0.groups[1])) }, 0),
            (monthAlone, { monthNumber($0.groups[1]).map { .date(year: nil, month: $0, day: nil) } }, 1),
            (ordinal, { date(nil, nil, number($0.groups[1])) }, 0),
            (year, { number($0.groups[1]).map { .date(year: $0, month: nil, day: nil) } }, 0),
            (chineseMonth, { number($0.groups[1]).flatMap { (1...12).contains($0) ? .date(year: nil, month: $0, day: nil) : nil } }, 0),
            (chineseDay, { date(nil, nil, number($0.groups[1])) }, 0),
            (RewriteRelativeDays.chinese, { $0.groups[0].map(RewriteRelativeDays.meaning(chinese:)) }, 0),
            (RewriteRelativeDays.english, { $0.groups[0].map(RewriteRelativeDays.meaning(english:)) }, 0),
            (chineseWeekday, { weekday($0.groups[2], week: $0.groups[1]) }, 0),
            (englishWeekday, { weekday($0.groups[2], week: $0.groups[1]) }, 0),
            (RewriteDayTypos.pattern, { $0.groups[0].flatMap(RewriteDayTypos.meaning) }, 0),
        ]
        for (regex, read, group) in rules {
            for match in regex.map({ reading.matches($0) }) ?? [] {
                guard let meaning = read(match) else { continue }
                var range = match.range
                if group == 1, let name = match.groups[1] { range = range.upperBound - name.count..<range.upperBound }
                while range.count > 1, reading.masked[range.upperBound - 1] == "." { range = range.dropLast() }
                var found = RewriteValue(kind: .date, meaning: meaning, written: reading.written(range), range: range)
                found.isGuess = regex === RewriteDayTypos.pattern
                out.append(found)
                reading.mask(range)
            }
        }
        return out
    }

    private static func date(_ year: Int?, _ month: Int?, _ day: Int?) -> RewriteValue.Meaning? {
        guard let day, (1...31).contains(day), month.map({ (1...12).contains($0) }) ?? true else { return nil }
        return .date(year: year, month: month, day: day)
    }

    private static func number(_ written: String?) -> Int? {
        written.flatMap { Int($0) ?? RewriteNumbers.chineseValue($0).flatMap { Int(exactly: $0) } }
    }

    private static func monthNumber(_ name: String?) -> Int? {
        guard let prefix = name?.prefix(3).lowercased() else { return nil }
        return ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].firstIndex(of: prefix).map { $0 + 1 }
    }

    private static func weekday(_ name: String?, week: String?) -> RewriteValue.Meaning? {
        let digits = ["1": "一", "2": "二", "3": "三", "4": "四", "5": "五", "6": "六"]
        guard let name, let day = ReminderParser.weekdayIndex(Substring(digits[name] ?? name)) else { return nil }
        let weeks = ["next": "下", "last": "上"]
        let other = week.map { weeks[$0.lowercased()] ?? $0 }.flatMap { ["本", "这", "這", "this"].contains($0.lowercased()) ? nil : $0 }
        return .weekday(day, week: other)
    }
}
