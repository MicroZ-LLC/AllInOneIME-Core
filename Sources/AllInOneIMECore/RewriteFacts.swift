import Foundation

struct RewriteValue {
    enum Meaning: Equatable {
        case time(hour: Int, minute: Int, half: Bool?)
        case date(year: Int?, month: Int?, day: Int?)
        case weekday(Int, week: String?)
        case relativeDay(Int, evening: Bool?)
        case number(String, percent: Bool, currency: String?, unit: RewriteUnits.Measure?)
        case address(String)
        case name(String, latin: Bool)
    }

    var kind: RewriteCheck.Kind
    var meaning: Meaning
    var written: String
    var range: Range<Int>
    var isGuess = false

    var isRelativeDay: Bool {
        if case .relativeDay = meaning { return true }
        return false
    }

    var isShortRange: Bool {
        if case let .number(value, _, _, _) = meaning { return value.dropFirst().contains("-") }
        return false
    }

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
            return day == otherDay && week == otherWeek
        case let (.relativeDay(day, evening), .relativeDay(otherDay, otherEvening)):
            return day == otherDay && Self.agree(evening, otherEvening)
        case let (.number(value, percent, currency, unit), .number(otherValue, otherPercent, otherCurrency, otherUnit)):
            return percent == otherPercent && Self.sameCurrency(currency, otherCurrency)
                && Self.sameAmount((value, unit), (otherValue, otherUnit))
        case let (.date(nil, nil, day?), .number(value, false, nil, nil)):
            return value == String(day)
        case let (.time(hour, minute, half), .number(value, false, nil, nil)):
            return minute == 0 && (value == String(hour % 24) || half == true && value == String(hour % 12))
        case (.number, .time), (.number, .date):
            return other.isKept(by: self)
        case let (.address(value), .address(otherValue)):
            return value == otherValue
        case let (.name(value, _), .name(otherValue, _)):
            return value.caseInsensitiveCompare(otherValue) == .orderedSame
        default:
            return false
        }
    }

    private func isSpelled(in text: String) -> Bool {
        if case .date(nil, _, nil) = meaning, written.allSatisfy(\.isASCII) {
            return text.range(of: "\\b" + NSRegularExpression.escapedPattern(for: written) + "\\b", options: .regularExpression) != nil
        }
        guard case let .number(value, false, nil, unit) = meaning, let number = Int(value), (1...10).contains(number) else { return false }
        let english = number == 1 && text.range(of: "(?i)\\bone\\b", options: .regularExpression) != nil
        let numeral = ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"][number - 1]
        let alone = "(?<![零〇一二两兩三四五六七八九十百千万亿第])" + numeral + "(?![零〇一二两兩三四五六七八九十百千万亿个個些下起样定直般边次点])"
        return english || unit == nil && text.range(of: alone, options: .regularExpression) != nil
    }

    func isWritten(in text: String) -> Bool {
        guard case let .name(name, latin) = meaning else { return isSpelled(in: text) }
        guard latin else { return text.contains(name) }
        let pattern = "(?<![A-Za-z])" + NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func sameCurrency(_ first: String?, _ second: String?) -> Bool {
        let yen: Set<String?> = [RewriteUnits.yenSign, "CNY", "JPY"]
        if first == RewriteUnits.yenSign { return second == nil || yen.contains(second) }
        if second == RewriteUnits.yenSign { return first == nil || yen.contains(first) }
        return agree(first, second)
    }

    private static func sameAmount(_ first: (String, RewriteUnits.Measure?), _ second: (String, RewriteUnits.Measure?)) -> Bool {
        guard let unit = first.1, let other = second.1 else { return first.0 == second.0 }
        if first.0 == second.0, unit == other { return true }
        guard unit.name == other.name, let value = Double(first.0), let otherValue = Double(second.0) else { return false }
        return value * unit.factor == otherValue * other.factor
    }

    func countsAs(_ other: RewriteValue) -> Bool {
        guard case let .number(_, _, _, unit) = meaning, case let .number(_, _, _, otherUnit) = other.meaning else { return true }
        return !isGuess && !other.isGuess || unit?.name == otherUnit?.name
    }

    private static func agree<Value: Equatable>(_ first: Value?, _ second: Value?) -> Bool {
        first == nil || second == nil || first == second
    }
}

extension RewriteCheck {
    public static func facts(in text: String) -> [Fact] {
        extracted(text).filter { !$0.isGuess && !$0.isRelativeDay }.map { Fact(kind: $0.kind, written: $0.written, range: $0.range) }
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
