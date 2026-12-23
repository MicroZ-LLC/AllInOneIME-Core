import Foundation
import Testing
@testable import AllInOneIMECore

enum PromiseReminder079 {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    static func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static let now = date(12, 22, 10)

    static let vocabulary: [String: Date] = chinese.merging(traditional) { first, _ in first }
        .merging(english) { first, _ in first }

    static let chinese: [String: Date] = [
        "明天下午3点": date(12, 23, 15), "明天下午三点": date(12, 23, 15), "明天上午10点": date(12, 23, 10),
        "明天早上9点": date(12, 23, 9), "明天下午": date(12, 23, 15), "明天上午": date(12, 23, 10),
        "明天晚上": date(12, 23, 20), "明天": date(12, 23), "后天下午": date(12, 24, 15), "后天": date(12, 24),
        "今天下午5点": date(12, 22, 17), "今天下午": date(12, 22, 15), "下午3点": date(12, 22, 15),
        "下午5点": date(12, 22, 17), "今天晚上": date(12, 22, 20), "今晚": date(12, 22, 20),
        "晚上8点": date(12, 22, 20), "今天早上9点": date(12, 22, 9), "今天": date(12, 22),
        "周五下午": date(12, 25, 15), "周五": date(12, 25), "周三": date(12, 23), "下周三": date(12, 30),
        "下周一": date(12, 28), "周末": date(12, 26), "下周": date(12, 28), "1月5号": date(1, 5, year: 2027),
        "昨天下午3点": date(12, 21, 15), "昨天": date(12, 21), "上周五": date(12, 18), "前天": date(12, 20),
    ]

    static let traditional: [String: Date] = [
        "明天下午3點": date(12, 23, 15), "明天上午10點": date(12, 23, 10), "明天下午": date(12, 23, 15),
        "明天早上": date(12, 23, 9), "後天": date(12, 24), "下午3點": date(12, 22, 15), "今晚": date(12, 22, 20),
        "週五": date(12, 25), "下週三": date(12, 30), "下週一": date(12, 28), "週末": date(12, 26),
        "昨天下午3點": date(12, 21, 15), "上週五": date(12, 18),
    ]

    static let english: [String: Date] = [
        "tomorrow at 3pm": date(12, 23, 15), "tomorrow at 10am": date(12, 23, 10),
        "tomorrow morning": date(12, 23, 9), "tomorrow afternoon": date(12, 23, 15), "tomorrow": date(12, 23),
        "tonight": date(12, 22, 20), "this afternoon": date(12, 22, 15), "at 5pm": date(12, 22, 17),
        "at 9am": date(12, 22, 9), "today": date(12, 22), "on Friday": date(12, 25), "Friday": date(12, 25),
        "on Monday": date(12, 28), "Monday": date(12, 28), "next Tuesday": date(12, 29),
        "next week": date(12, 28), "yesterday": date(12, 21), "last Friday": date(12, 18),
    ]

    static func matches(in text: String, from vocabulary: [String: Date]) -> [ReminderParser.Match] {
        var found: [ReminderParser.Match] = []
        for phrase in vocabulary.keys.sorted(by: { ($0.count, $0) > ($1.count, $1) }) {
            var start = text.startIndex
            while let range = text.range(of: phrase, options: .caseInsensitive, range: start..<text.endIndex) {
                if !found.contains(where: { $0.range.overlaps(range) }) {
                    found.append(ReminderParser.Match(range: range, date: vocabulary[phrase]!))
                }
                start = range.upperBound
            }
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    static func parse(_ text: String) -> ReminderDraft {
        ReminderParser(calendar: calendar) { matches(in: $0, from: vocabulary) }.parse(text, now: now)
    }

    static func offer(_ before: String, after: String = "") -> PromiseReminder.Offer? {
        PromiseReminder.offer(before: before, after: after, now: now, calendar: calendar, parse: parse)
    }

    static func written(_ due: DateComponents?) -> String {
        guard let due, let year = due.year, let month = due.month, let day = due.day else { return "none" }
        let date = String(format: "%04d-%02d-%02d", year, month, day)
        guard let hour = due.hour else { return date }
        return date + String(format: " %02d:%02d", hour, due.minute ?? 0)
    }

    struct Promise: Sendable, CustomTestStringConvertible {
        var text: String
        var titles: [String]
        var due: String

        init(_ text: String, _ title: String, _ due: String, or others: [String] = []) {
            (self.text, titles, self.due) = (text, [title] + others, due)
        }

        var testDescription: String { text.debugDescription }
    }

    static func expect(_ promise: Promise, sourceLocation: SourceLocation = #_sourceLocation) {
        guard let offer = offer(promise.text) else {
            Issue.record("nothing offered for \(promise.text.debugDescription)", sourceLocation: sourceLocation)
            return
        }
        #expect(promise.titles.contains(offer.title), "title \(offer.title.debugDescription)", sourceLocation: sourceLocation)
        #expect(offer.draft.title == offer.title, "what Tab adds is what is shown", sourceLocation: sourceLocation)
        #expect(written(offer.draft.due) == promise.due, sourceLocation: sourceLocation)
        #expect(offer.draft.hasTime == promise.due.contains(":"), sourceLocation: sourceLocation)
    }

    static func nothing(_ before: String, after: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
        let offer = offer(before, after: after)
        #expect(offer == nil, "\(before.debugDescription) offered \(offer?.title.debugDescription ?? "")",
                sourceLocation: sourceLocation)
    }
}
