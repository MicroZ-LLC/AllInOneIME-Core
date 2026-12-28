import Foundation
import Testing
@testable import AllInOneIMECore

struct ReminderTimesRig: Sendable {
    typealias Detected = [(phrases: [String], date: Date)]

    struct Case: Sendable, CustomTestStringConvertible {
        let text: String, title: String, due: DateComponents

        var testDescription: String { text }

        static func at(_ text: String, _ title: String, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Case {
            Case(text: text, title: title, due: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))
        }

        static func day(_ text: String, _ title: String, _ month: Int, _ day: Int, year: Int = 2026) -> Case {
            Case(text: text, title: title, due: DateComponents(year: year, month: month, day: day))
        }
    }

    let calendar: Calendar
    let now: Date

    init(zone: String, hour: Int = 10) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        self.calendar = calendar
        now = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 14, hour: hour)))
        try #require(calendar.component(.weekday, from: now) == 4, "October 14, 2026 is a Wednesday")
    }

    func date(day: Int, hour: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour)))
    }

    func read(_ text: String, detected: Detected = []) -> ReminderDraft {
        ReminderParser(calendar: calendar) { written in
            detected.compactMap { found in
                found.phrases.lazy.compactMap { written.range(of: $0) }.first.map { ReminderParser.Match(range: $0, date: found.date) }
            }.sorted { $0.range.lowerBound < $1.range.lowerBound }
        }.parse(text, now: now)
    }

    func expect(_ wanted: Case, detected: Detected = [], sourceLocation: SourceLocation = #_sourceLocation) throws {
        let timed = wanted.due.hour != nil
        let date = timed ? try #require(calendar.date(from: wanted.due)) : nil
        let expected = ReminderDraft(title: wanted.title, due: wanted.due, hasTime: timed, date: date)
        let draft = read(wanted.text, detected: detected)
        #expect(draft == expected, "\(wanted.text), the detector finds \(detected.map(\.phrases))", sourceLocation: sourceLocation)
    }

    func expectUndated(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(read(text) == ReminderDraft(title: text), "\(text)", sourceLocation: sourceLocation)
    }
}
