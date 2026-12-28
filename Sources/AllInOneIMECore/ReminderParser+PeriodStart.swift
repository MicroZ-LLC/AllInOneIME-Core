import Foundation

extension SpokenTimes {
    private static let weekStarts = [
        "이번주": 0, "금주": 0, "다음주": 1, "내주": 1, "차주": 1, "다다음주": 2, "다음다음주": 2, "今週": 0, "来週": 1, "翌週": 1, "再来週": 2, "さ来週": 2, "週明け": 1,
    ]
    private static let monthStarts = [
        "이번달": 0, "이달": 0, "다음달": 1, "내달": 1, "익월": 1, "다다음달": 2, "다음다음달": 2, "今月": 0, "来月": 1, "翌月": 1, "再来月": 2,
    ]
    private static let yearStarts = years.merging(["이번해": 0, "새해": 1, "다음해": 1, "翌年": 1]) { year, _ in year }
    private static let next = "(?<![가-힣])(?:다음\\s*다음|다다음|다음|이번)\\s*"

    static let periodStart = ReminderPattern(
        "(?:(?<weeks>\(next)주|(?<![가-힣])[금내차]주|再来週|さ来週|[今来翌]週|週明け)|(?<months>\(next)달|(?<![가-힣])(?:[이내]달|익월)|再来月|[今来翌]月)"
            + "|(?<years>\(next)해|(?<![가-힣])(?:내후년|내년|올해|새해)|再来年|[今来翌]年)(?:の?\\s*(?<number>[0-9]{1,2})[월月])?"
            + "|(?<![0-9])(?<month>[0-9]{1,2})[월月])(?:\\s*(?:부터|から)|[의の]?\\s*(?=매[일주달월]|격[일주월]|[毎隔][日週月朝晩]))",
        groups: ["weeks", "months", "years", "number", "month"])

    struct PeriodStart {
        var weeks: Int?
        var months: Int?
        var years: Int?
        var month: Int?
    }

    func start(_ found: ReminderPattern.Found) -> PeriodStart {
        func written(_ name: String) -> String? { found[name]?.filter { !$0.isWhitespace } }
        return PeriodStart(
            weeks: written("weeks").flatMap { Self.weekStarts[$0] }, months: written("months").flatMap { Self.monthStarts[$0] },
            years: written("years").flatMap { Self.yearStarts[$0] }, month: (found["number"] ?? found["month"]).flatMap(Int.init))
    }
}

extension ReminderParser {
    func periodStart(in source: String, _ words: SpokenTimes, now: Date) -> (day: Date, found: ReminderPattern.Found)? {
        guard let found = SpokenTimes.periodStart.all(in: source).first else { return nil }
        let start = words.start(found), today = calendar.startOfDay(for: now)
        if let weeks = start.weeks {
            let index = Self.mondayFirst(calendar.component(.weekday, from: today))
            return calendar.date(byAdding: .day, value: 7 * weeks - index, to: today).map { ($0, found) }
        }
        var first = calendar.dateComponents([.year, .month], from: today)
        first.day = 1
        if let months = start.months {
            return calendar.date(from: first).flatMap { calendar.date(byAdding: .month, value: months, to: $0) }.map { ($0, found) }
        }
        first.month = start.month ?? 1
        first.year = first.year.map { $0 + (start.years ?? 0) }
        guard let day = valid(first) else { return nil }
        let nearest = start.years == nil ? nearestStart(day, notPast(day, now: now), now: now) : day
        return calendar.date(from: nearest).map { ($0, found) }
    }
}
