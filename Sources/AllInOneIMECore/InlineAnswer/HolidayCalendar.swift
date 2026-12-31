import Foundation

public struct HolidayCalendar: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    public var isNamedForHolidays: Bool {
        Self.wordsForHolidays.contains { title.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    private static let wordsForHolidays = [
        "holiday", "节假日", "節假日", "节日", "節日", "節慶", "节庆", "假日", "假期", "祝日", "休日", "공휴일", "휴일",
        "feiertag", "fériés", "festivos", "feriados", "festività", "festivi", "feestdag", "festdag", "helgdag", "helligdag", "pyhäpäiv",
        "juhlapyh",
        "święta", "svátky", "sviatky", "ünnepnap", "sărbători", "праздник", "свята", "αργίες", "tatil", "hari libur", "cuti umum",
        "วันหยุด", "ngày lễ", "छुट्टियाँ", "अवकाश", "חגים", "العطل", "praznici", "blagdani",
    ]
}

extension Config {
    public func readsHolidays(from calendar: HolidayCalendar) -> Bool {
        calendarHolidays && (holidayCalendars[calendar.id] ?? calendar.isNamedForHolidays)
    }
}
