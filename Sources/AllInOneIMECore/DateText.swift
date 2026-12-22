import Foundation

public enum DateText {
    private static let words = [
        "今天": 0, "今日": 0, "明天": 1, "明日": 1, "后天": 2, "後天": 2, "大后天": 3, "大後天": 3, "昨天": -1, "昨日": -1, "前天": -2,
        "today": 0, "tomorrow": 1, "yesterday": -1,
    ]
    private static let years = 1900...2100
    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September",
                                 "October", "November", "December"]
    private static let weekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let chineseWeekdays = ["日", "一", "二", "三", "四", "五", "六"]

    static func word(_ text: String) -> String { AmountText.halfWidth(text.trimmingCharacters(in: .whitespaces)).lowercased() }

    static func isChinese(_ text: String) -> Bool? {
        let word = word(text)
        if words[word] != nil { return word.containsHan }
        return word.containsHan ? true : nil
    }

    public static func day(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let word = word(text)
        if let offset = words[word] { return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) }
        guard let parts = parts(word, thisYear: calendar.component(.year, from: now)), years.contains(parts.year),
              let day = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) else { return nil }
        let read = calendar.dateComponents([.year, .month, .day], from: day)
        return read.year == parts.year && read.month == parts.month && read.day == parts.day ? day : nil
    }

    private static func parts(_ text: String, thisYear: Int) -> (year: Int, month: Int, day: Int)? {
        func number(_ part: Substring, _ length: ClosedRange<Int>) -> Int? {
            guard length.contains(part.count), part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(part)
        }
        func made(_ year: Substring?, _ month: Substring, _ day: Substring) -> (Int, Int, Int)? {
            guard let month = number(month, 1...2), let day = number(day, 1...2) else { return nil }
            guard let year else { return (thisYear, month, day) }
            return number(year, 4...4).map { ($0, month, day) }
        }
        if text.hasSuffix("日"), let month = text.firstIndex(of: "月") {
            let day = text[text.index(after: month)..<text.index(before: text.endIndex)]
            guard let year = text.firstIndex(of: "年") else { return made(nil, text[..<month], day) }
            guard year < month else { return nil }
            return made(text[..<year], text[text.index(after: year)..<month], day)
        }
        if text.count == 8, number(text[...], 8...8) != nil {
            return made(text.prefix(4), text.dropFirst(4).prefix(2), text.suffix(2))
        }
        for separator: Character in ["-", "/", "."] {
            let parts = text.split(separator: separator, omittingEmptySubsequences: false)
            if parts.count == 3 { return made(parts[0], parts[1], parts[2]) }
        }
        return nil
    }

    public static func forms(_ day: Date, chinese: Bool, calendar: Calendar) -> [String] {
        let read = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let year = read.year, let month = read.month, let date = read.day, let weekday = read.weekday,
              months.indices.contains(month - 1), weekdays.indices.contains(weekday - 1) else { return [] }
        func two(_ value: Int) -> String { (value < 10 ? "0" : "") + String(value) }
        let numbers = "\(year)-\(two(month))-\(two(date))"
        if chinese {
            return [numbers, "\(year)年\(month)月\(date)日", "\(month)月\(date)日星期\(chineseWeekdays[weekday - 1])",
                    "\(year)/\(two(month))/\(two(date))"]
        }
        let name = months[month - 1]
        return [numbers, "\(name) \(date), \(year)", "\(weekdays[weekday - 1]), \(name) \(date), \(year)",
                "\(name.prefix(3)) \(date), \(year)"]
    }
}
