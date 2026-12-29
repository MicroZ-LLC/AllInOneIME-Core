import Foundation

extension InlineAnswer {
    static let date = Finder(kind: .date) { line, setting in
        let calendar = setting.calendar(), today = calendar.startOfDay(for: setting.now)
        return dayPhrases.compactMap { phrase in
            var line = line
            guard let days = phrase.days(&line, today, calendar),
                let day = calendar.date(byAdding: .day, value: days, to: today)
            else { return nil }
            return Match(length: line.length) { $0.written(written(day, in: $0, thisYear: today, calendar)) }
        }
    }

    struct DayPhrase: Sendable {
        var days: @Sendable (inout InlineAnswerLine, _ today: Date, Calendar) -> Int?
    }

    static let dayPhrases = [chineseWeekday, chineseDaysLater, englishDaysAfterIn, englishDaysFromNow]

    private static let farthest = 1...3660

    private static let chineseWeeks: [String: Int] = [
        "这": 0, "這": 0, "这个": 0, "這個": 0, "本": 0, "下": 1, "下个": 1, "下個": 1, "下下": 2, "下下个": 2, "下下個": 2,
    ]

    private static let endsAWordWithNext: Set<Character> = Set("一线線楼樓私当當")

    private static func endsInOne(_ line: InlineAnswerLine) -> Bool {
        ["万一", "萬一", "统一", "統一", "唯一", "单一", "單一", "专一", "專一", "之一", "周一", "週一", "期一", "拜一", "第一", "十一"]
            .contains(where: line.rest.hasSuffix)
    }

    private static let chineseWeekday = DayPhrase { line, today, calendar in
        guard let named = line.take(longestOf: DateLanguage.chinese.weekdays.keys), let day = DateLanguage.chinese.weekdays[named]
        else { return nil }
        line.skipSpaces()
        guard let named = line.take(longestOf: chineseWeeks.keys), var week = chineseWeeks[named], line.last != "下", line.last != "上"
        else { return nil }
        if named.hasPrefix("下"), let last = line.last, endsAWordWithNext.contains(last), !endsInOne(line) {
            guard week > 1 else { return nil }
            week -= 1
        }
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return day - sinceMonday + 7 * week
    }

    private static let chineseLater = ["后", "後", "之后", "之後", "以后", "以後"]
    private static let chineseSpans: [String: Int] = [
        "天": 1, "周": 7, "週": 7, "星期": 7, "礼拜": 7, "禮拜": 7, "个星期": 7, "個星期": 7, "个礼拜": 7, "個禮拜": 7,
    ]

    private static let chineseDaysLater = DayPhrase { line, _, _ in
        guard line.take(longestOf: chineseLater) != nil else { return nil }
        line.skipSpaces()
        guard let span = line.take(longestOf: chineseSpans.keys).flatMap({ chineseSpans[$0] }) else { return nil }
        line.skipSpaces()
        return line.takeWhole(farthest).map { $0 * span }
    }

    private static let englishOneSpan = ["day": 1, "week": 7]
    private static let englishSpans = ["days": 1, "weeks": 7]

    private static let englishDaysAfterIn = DayPhrase { line, _, _ in
        guard let days = takeEnglishSpan(&line), line.skipSpaces(), line.take(longestOf: ["in"]) != nil, line.startsWord else { return nil }
        return days
    }

    private static let englishDaysFromNow = DayPhrase { line, _, _ in
        guard line.take(longestOf: ["from now"]) != nil, line.skipSpaces() else { return nil }
        return takeEnglishSpan(&line)
    }

    private static func takeEnglishSpan(_ line: inout InlineAnswerLine) -> Int? {
        let isPlural = line.last?.lowercased() == "s"
        let spans = isPlural ? englishSpans : englishOneSpan
        guard let span = line.take(longestOf: spans.keys).flatMap({ spans[$0] }), line.skipSpaces(),
            let count = line.takeWhole(farthest), isPlural == (count > 1)
        else { return nil }
        return count * span
    }

    private static func written(_ day: Date, in wording: Wording, thisYear today: Date, _ calendar: Calendar) -> String {
        let year = calendar.component(.year, from: day), isThisYear = year == calendar.component(.year, from: today)
        let forms = DateText.forms(day, in: wording.isChinese ? .chinese : .english, calendar: calendar)
        let form = wording.isChinese ? forms.dropFirst().first : forms.last
        guard let form else { return "" }
        guard isThisYear else { return form }
        return form.replacingOccurrences(of: wording.isChinese ? "\(year)年" : ", \(year)", with: "")
    }
}
