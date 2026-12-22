import Foundation

struct DateLanguage: Sendable {
    struct Day {
        var year: Int
        var month: Int
        var day: Int
        var weekday: Int

        var month2: String { Self.two(month) }
        var day2: String { Self.two(day) }

        private static func two(_ value: Int) -> String { (value < 10 ? "0" : "") + String(value) }
    }

    typealias Parts = (year: Substring?, month: Substring, day: Substring)

    var days: [String: Int]
    var isWritten: @Sendable (String) -> Bool = { _ in false }
    var parts: @Sendable (String) -> Parts? = { _ in nil }
    var forms: @Sendable (Day) -> [String]

    static let all = [chinese, english]

    static let chinese = DateLanguage(
        days: ["今天": 0, "今日": 0, "明天": 1, "明日": 1, "后天": 2, "後天": 2, "大后天": 3, "大後天": 3, "昨天": -1, "昨日": -1,
               "前天": -2],
        isWritten: { $0.containsHan },
        parts: { text in
            guard text.hasSuffix("日"), let month = text.firstIndex(of: "月") else { return nil }
            let day = text[text.index(after: month)..<text.index(before: text.endIndex)]
            guard let year = text.firstIndex(of: "年") else { return (nil, text[..<month], day) }
            return year < month ? (text[..<year], text[text.index(after: year)..<month], day) : nil
        },
        forms: { day in
            let weekday = ["日", "一", "二", "三", "四", "五", "六"][day.weekday - 1]
            return ["\(day.year)年\(day.month)月\(day.day)日", "\(day.month)月\(day.day)日星期\(weekday)",
                    "\(day.year)/\(day.month2)/\(day.day2)"]
        })

    static let english = DateLanguage(
        days: ["today": 0, "tomorrow": 1, "yesterday": -1],
        forms: { day in
            let month = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                         "November", "December"][day.month - 1]
            let weekday = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day.weekday - 1]
            return ["\(month) \(day.day), \(day.year)", "\(weekday), \(month) \(day.day), \(day.year)",
                    "\(month.prefix(3)) \(day.day), \(day.year)"]
        })
}
