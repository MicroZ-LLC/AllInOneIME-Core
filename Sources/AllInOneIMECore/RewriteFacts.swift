import Foundation

struct RewriteValue {
    enum Meaning: Equatable {
        case time(hour: Int, minute: Int, half: Bool?)
        case date(year: Int?, month: Int?, day: Int?)
        case weekday(Int, week: String?)
        case number(String, percent: Bool, currency: String?, unit: String?)
        case address(String)
        case name(String, latin: Bool)
    }

    var kind: RewriteCheck.Kind
    var meaning: Meaning
    var written: String
    var range: Range<Int>
    var isGuess = false

    var isLatinName: Bool {
        if case .name(_, true) = meaning { return true }
        return false
    }

    func isKept(by other: RewriteValue) -> Bool {
        switch (meaning, other.meaning) {
        case let (.time(hour, minute, half), .time(otherHour, otherMinute, otherHalf)):
            let sameHalf = half == nil || otherHalf == nil || half == otherHalf
            return hour % 12 == otherHour % 12 && minute == otherMinute && sameHalf
        case let (.date(year, month, day), .date(otherYear, otherMonth, otherDay)):
            return Self.agree(year, otherYear) && Self.agree(month, otherMonth) && day == otherDay
        case let (.weekday(day, week), .weekday(otherDay, otherWeek)):
            return day == otherDay && Self.agree(week, otherWeek)
        case let (.number(value, percent, currency, unit), .number(otherValue, otherPercent, otherCurrency, otherUnit)):
            return value == otherValue && percent == otherPercent && Self.agree(currency, otherCurrency) && Self.agree(unit, otherUnit)
        case let (.time(hour, minute, _), .number(value, false, nil, _)):
            return minute == 0 && value == String(hour % 24)
        case (.number, .time):
            return other.isKept(by: self)
        case let (.address(value), .address(otherValue)):
            return value == otherValue
        case let (.name(value, _), .name(otherValue, _)):
            return value.caseInsensitiveCompare(otherValue) == .orderedSame
        default:
            return false
        }
    }

    func isWritten(in text: String) -> Bool {
        guard case let .name(name, latin) = meaning else { return false }
        guard latin else { return text.contains(name) }
        let pattern = "(?<![A-Za-z])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func agree<Value: Equatable>(_ first: Value?, _ second: Value?) -> Bool {
        first == nil || second == nil || first == second
    }
}

extension RewriteCheck {
    public static func facts(in text: String) -> [Fact] {
        extracted(text).filter { !$0.isGuess }.map { Fact(kind: $0.kind, written: $0.written, range: $0.range) }
    }

    static func extracted(_ text: String, only: Set<Kind> = Set(Kind.allCases)) -> [RewriteValue] {
        var reading = RewriteText(text), found: [RewriteValue] = []
        func take(_ values: [RewriteValue]) {
            for value in values where !found.contains(where: { $0.range.overlaps(value.range) }) {
                found.append(value)
                reading.mask(value.range)
            }
        }
        take(RewriteAddresses.values(in: reading))
        if only == [.address] { return found }
        take(RewriteDates.values(in: reading))
        take(RewriteTimes.values(in: reading))
        take(RewriteNumbers.values(in: reading))
        take(RewriteNames.values(in: reading))
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }
}

func rewritePattern(_ pattern: String, ignoringCase: Bool = false) -> NSRegularExpression? {
    try? NSRegularExpression(pattern: pattern, options: ignoringCase ? .caseInsensitive : [])
}
