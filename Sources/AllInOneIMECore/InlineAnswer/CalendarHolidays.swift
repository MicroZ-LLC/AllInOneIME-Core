import Foundation

public struct CalendarHolidays: Equatable, Sendable {
    public struct Day: Hashable, Comparable, Sendable {
        let number: Int

        public init(of date: Date, in timeZone: TimeZone) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let read = calendar.dateComponents([.year, .month, .day], from: date)
            calendar.timeZone = .gmt
            number = Int(((calendar.date(from: read) ?? date).timeIntervalSince1970 / 86400).rounded(.down))
        }

        public static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    }

    public struct Entry: Sendable {
        var calendar: String
        var title: String
        var days: ClosedRange<Day>

        public init(calendar: String, title: String, from first: Date, through last: Date, timeZone: TimeZone) {
            self.calendar = calendar
            self.title = title
            let (first, last) = (Day(of: first, in: timeZone), Day(of: last, in: timeZone))
            days = first...max(first, last)
        }
    }

    private var spans: [String: [String: [ClosedRange<Day>]]] = [:]
    private var shortNames: Set<String> = []
    private(set) var longestTypedName = 0

    public init(_ entries: [Entry]) {
        for entry in entries.sorted(by: { $0.days.lowerBound < $1.days.lowerBound }) {
            guard let name = Self.name(ofTheDayItself: entry.title) else { continue }
            if Self.isShort(entry.title) { shortNames.insert(name) }
            longestTypedName = max(longestTypedName, entry.title.count + 1)
            Self.add(entry.days, to: &spans[name, default: [:]][entry.calendar, default: []])
        }
    }

    public var isEmpty: Bool { spans.isEmpty }

    func names(_ typed: String) -> Bool {
        let key = Self.key(typed)
        return spans[key] != nil && (!Self.isShort(typed) || shortNames.contains(key) || InlineAnswer.chineseDays[typed] != nil)
    }

    func starts(of typed: String, from today: Day) -> (days: Set<Day>, calendarsAgree: Bool) {
        let starts = (spans[Self.key(typed)] ?? [:]).values.map { days in days.first { $0.upperBound >= today }?.lowerBound }
        return (Set(starts.compactMap { $0 }), Set(starts).count <= 1)
    }

    private static func add(_ days: ClosedRange<Day>, to spans: inout [ClosedRange<Day>]) {
        guard let last = spans.last, days.lowerBound.number <= last.upperBound.number + 1 else { return spans.append(days) }
        spans[spans.count - 1] = last.lowerBound...max(last.upperBound, days.upperBound)
    }

    private static func name(ofTheDayItself title: String) -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = title.last else { return nil }
        guard ")）]］】".contains(last) else { return key(title) }
        let note = title.dropLast().split(whereSeparator: { "(（[［【".contains($0) }).last.map { simplified(String($0)) } ?? ""
        return isOfAnotherDay(note) ? nil : key(title)
    }

    private static func isOfAnotherDay(_ note: String) -> Bool {
        ["休", "班"].contains(where: note.hasPrefix) || ["休", "班", "假", "休日", "假日", "工作日"].contains(where: note.hasSuffix)
            || ["observed", "substitute", "lieu", "day off", "振替", "대체"].contains(where: note.contains)
    }

    private static let endingsOfFestivals: Set<Character> = ["节", "日"]

    private static func isShort(_ name: String) -> Bool { simplified(name) == key(name) && name.containsHan }

    static func key(_ name: String) -> String {
        let simplified = simplified(name)
        guard simplified.count > 2, let last = simplified.last, endingsOfFestivals.contains(last),
            simplified.allSatisfy({ String($0).containsHan })
        else { return simplified }
        return String(simplified.dropLast())
    }

    private static func simplified(_ name: String) -> String {
        let plain = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "’", with: "'")
        guard plain.containsHan else { return plain }
        return plain.applyingTransform(StringTransform(rawValue: "Hant-Hans"), reverse: false) ?? plain
    }
}
