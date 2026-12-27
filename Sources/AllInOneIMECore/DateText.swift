import Foundation

public enum DateText {
    private static let years = 1900...2100

    static func word(_ text: String) -> String { AmountText.halfWidth(text.trimmingCharacters(in: .whitespaces)).lowercased() }

    static func language(of text: String) -> DateLanguage? {
        let word = word(text)
        return DateLanguage.all.first { $0.days[word] != nil || $0.weekday(word) != nil || $0.isWritten(word) }
    }

    public static func day(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let word = word(text)
        if let offset = DateLanguage.all.lazy.compactMap({ $0.days[word] }).first {
            return calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now))
        }
        guard let parts = parts(word, thisYear: calendar.component(.year, from: now)), years.contains(parts.year),
            let day = calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day))
        else { return nil }
        let read = calendar.dateComponents([.year, .month, .day], from: day)
        return read.year == parts.year && read.month == parts.month && read.day == parts.day ? day : nil
    }

    static func weekday(_ text: String, now: Date, calendar: Calendar) -> Date? {
        let word = word(text)
        guard let named = DateLanguage.all.lazy.compactMap({ $0.weekday(word) }).first else { return nil }
        let today = calendar.startOfDay(for: now)
        let sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        let ahead = named.day - sinceMonday
        return calendar.date(byAdding: .day, value: named.week.map { ahead + 7 * $0 } ?? (ahead + 7) % 7, to: today)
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
        for language in DateLanguage.all {
            if let read = language.parts(text) { return made(read.year, read.month, read.day) }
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
        forms(day, in: chinese ? .chinese : .english, calendar: calendar)
    }

    static func forms(_ day: Date, in language: DateLanguage, calendar: Calendar) -> [String] {
        let read = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
        guard let year = read.year, let month = read.month, let date = read.day, let weekday = read.weekday,
            (1...12).contains(month), (1...7).contains(weekday)
        else { return [] }
        let written = DateLanguage.Day(year: year, month: month, day: date, weekday: weekday)
        return ["\(year)-\(written.month2)-\(written.day2)"] + language.forms(written)
    }
}
