import Foundation

public struct HolidayCalendar: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    public var isNamedForHolidays: Bool {
        let title = title.lowercased()
        return Self.wordsForHolidays.contains { title.contains($0) }
    }

    private static let wordsForHolidays = [
        "holiday", "节假日", "節假日", "节日", "節日", "節慶", "节庆", "假日", "公众假期", "公眾假期", "祝日", "休日", "공휴일", "휴일",
        "feiertag", "fériés", "festivos", "feriados", "festività", "festivi", "feestdagen", "helgdag", "helligdag", "pyhäpäiv", "juhlapyh",
        "święta", "svátky", "sviatky", "ünnepnap", "sărbători", "праздник", "свята", "αργίες", "tatil", "hari libur", "cuti umum",
        "วันหยุด", "ngày lễ", "छुट्टियाँ", "अवकाश", "חגים", "العطل", "praznici", "blagdani",
    ]
}

extension Config {
    public func readsHolidays(from calendar: HolidayCalendar) -> Bool {
        calendarHolidays && (holidayCalendars[calendar.id] ?? calendar.isNamedForHolidays)
    }
}
