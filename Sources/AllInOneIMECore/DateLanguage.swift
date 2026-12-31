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
    var weekdays: [String: Int]
    var weeks: [String: Int]
    var onlyWithAWeek: Set<String> = []
    var isWritten: @Sendable (String) -> Bool = { _ in false }
    var parts: @Sendable (String) -> Parts? = { _ in nil }
    var forms: @Sendable (Day) -> [String]

    static let all = [chinese, english]

    func weekday(_ word: String) -> (day: Int, week: Int?)? {
        if let day = weekdays[word], !onlyWithAWeek.contains(word) { return (day, nil) }
        for (name, week) in weeks where word.hasPrefix(name) {
            if let day = weekdays[word.dropFirst(name.count).trimmingCharacters(in: .whitespaces)] { return (day, week) }
        }
        return nil
    }

    private static func named(_ days: [String], after names: [String], from first: Int = 0) -> [String: Int] {
        var weekdays: [String: Int] = [:]
        for name in names {
            for (index, day) in days.enumerated() { weekdays[name + day] = first + index }
        }
        return weekdays
    }

    static let chinese = DateLanguage(
        days: [
            "今天": 0, "今日": 0, "明天": 1, "明日": 1, "后天": 2, "後天": 2, "大后天": 3, "大後天": 3, "昨天": -1, "昨日": -1,
            "前天": -2,
        ],
        weekdays: named(["一", "二", "三", "四", "五", "六", "日"], after: ["周", "週", "星期", "礼拜", "禮拜"])
            .merging(named(["天"], after: ["周", "週", "星期", "礼拜", "禮拜"], from: 6)) { first, _ in first },
        weeks: ["这": 0, "這": 0, "这个": 0, "這個": 0, "本": 0, "下": 1, "下个": 1, "下個": 1, "上": -1, "上个": -1, "上個": -1],
        isWritten: { $0.containsHan },
        parts: { text in
            guard text.hasSuffix("日"), let month = text.firstIndex(of: "月") else { return nil }
            let day = text[text.index(after: month)..<text.index(before: text.endIndex)]
            guard let year = text.firstIndex(of: "年") else { return (nil, text[..<month], day) }
            return year < month ? (text[..<year], text[text.index(after: year)..<month], day) : nil
        },
        forms: { day in
            let weekday = ["日", "一", "二", "三", "四", "五", "六"][day.weekday - 1]
            return [
                "\(day.year)年\(day.month)月\(day.day)日", "\(day.month)月\(day.day)日星期\(weekday)",
                "\(day.year)/\(day.month2)/\(day.day2)",
            ]
        })

    static let english = DateLanguage(
        days: ["today": 0, "tomorrow": 1, "yesterday": -1],
        weekdays: [
            "monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3, "friday": 4, "saturday": 5, "sunday": 6,
            "mon": 0, "tue": 1, "tues": 1, "wed": 2, "thu": 3, "thur": 3, "thurs": 3, "fri": 4, "sat": 5, "sun": 6,
        ],
        weeks: ["this ": 0, "next ": 1, "last ": -1],
        onlyWithAWeek: ["mon", "wed", "sat", "sun"],
        forms: { day in
            let month = [
                "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
                "November", "December",
            ][day.month - 1]
            let weekday = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][day.weekday - 1]
            return [
                "\(month) \(day.day), \(day.year)", "\(weekday), \(month) \(day.day), \(day.year)",
                "\(month.prefix(3)) \(day.day), \(day.year)",
            ]
        })
}
