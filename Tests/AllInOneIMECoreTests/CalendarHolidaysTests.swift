import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct CalendarHolidaysTests {
    static let now = date(2026, 12, 31)

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    static func entry(_ title: String, _ month: Int, _ day: Int, through last: Int? = nil, year: Int = 2027, in calendar: String = "US")
        -> CalendarHolidays.Entry
    {
        .init(calendar: calendar, title: title, from: date(year, month, day), through: date(year, month, last ?? day), timeZone: .gmt)
    }

    func answer(_ typed: String, _ entries: [CalendarHolidays.Entry], now: Date = now, region: String = "US") -> String? {
        var setting = InlineAnswer.Setting(now: now, timeZone: .gmt, region: region, interfaceLanguage: "en", writesChinese: true)
        setting.holidays = CalendarHolidays(entries)
        return InlineAnswer.answer(before: typed, after: "", in: setting)?.text
    }

    @Test func namesOnlyACalendarKnows() {
        let days = [Self.entry("独立日", 7, 4), Self.entry("Juneteenth", 6, 19), Self.entry("天皇誕生日", 2, 23, in: "JP")]
        #expect(answer("离独立日还有", days) == " 185 天")
        #expect(answer("離獨立日還有", days) == " 185 天")
        #expect(answer("距离 天皇诞生日 还有", days) == " 54 天")
        #expect(answer("How many days until juneteenth", days) == " = 170")
        #expect(answer("离独立日还有", []) == nil)
        #expect(answer("days until June", days) == nil)
        #expect(answer("3 days until Juneteenth", days) == nil)
    }

    @Test func bothApostrophes() {
        let days = [Self.entry("St. Patrick’s Day", 3, 17)]
        #expect(answer("days until St. Patrick's Day", days) == " = 76")
        #expect(answer("days until st. patrick’s day", days) == " = 76")
    }

    @Test func aChineseNameWithOrWithoutItsEnding() {
        let days = [Self.entry("國慶日", 10, 10, in: "TW")]
        for name in ["国庆", "国庆节", "國慶日", "國慶"] { #expect(answer("离\(name)还有", days) == " 283 天", "\(name)") }
        #expect(answer("离母亲还有", [Self.entry("母亲节", 5, 9)]) == nil)
        #expect(answer("离元还有", [Self.entry("元日", 1, 1)]) == nil)
        #expect(answer("days until May", [Self.entry("May Day", 5, 1)]) == nil)
    }

    @Test func daysOffAreNotTheDayItself() {
        let days = [Self.entry("春节（休）", 2, 4, through: 12), Self.entry("春节（班）", 2, 20), Self.entry("Boxing Day (observed)", 12, 28)]
        #expect(answer("离春节还有", days) == " 37 天")
        #expect(answer("days until Boxing Day", days) == nil)
        #expect(answer("days until Boxing Day (observed)", days) == nil)
    }

    @Test func aNameWithBracketsOfItsOwnCountsAsItIsWritten() {
        let days = [Self.entry("Diwali (Deepavali)", 10, 29), Self.entry("Juneteenth (Substitute day)", 6, 18)]
        #expect(answer("days until Diwali (Deepavali)", days) == " = 302")
        #expect(answer("days until diwali", days) == nil)
        #expect(answer("days until Juneteenth (Substitute day)", days) == nil)
    }

    @Test func aCountryInBracketsIsNoNoteOfADayOff() {
        for country in ["西班牙", "台湾", "Spain"] {
            #expect(answer("离国庆日（\(country)）还有", [Self.entry("国庆日（\(country)）", 10, 12)]) == " 285 天", "\(country)")
        }
        for note in ["休", "班", "补休", "調休", "补班", "上班", "放假", "補假", "休3天", "休息日", "振替休日"] {
            #expect(answer("离植树节（\(note)）还有", [Self.entry("植树节（\(note)）", 3, 12)]) == nil, "\(note)")
        }
    }

    @Test func daysInARowCountToTheFirst() {
        let days = [Self.entry("Eid", 3, 10), Self.entry("Eid", 3, 11), Self.entry("Eid", 5, 1, through: 3)]
        #expect(answer("days until Eid", days) == " = 69")
        #expect(answer("days until Eid", days, now: Self.date(2027, 3, 11)) == nil)
        #expect(answer("days until Eid", days, now: Self.date(2027, 3, 12)) == " = 50")
        #expect(answer("days until Eid", days, now: Self.date(2027, 5, 2)) == nil)
    }

    @Test func calendarsThatDisagree() {
        let days = [Self.entry("父亲节", 8, 8, in: "TW"), Self.entry("父亲节", 6, 20, in: "US")]
        #expect(answer("离父亲节还有", days, region: "US") == " 171 天")
        #expect(answer("离父亲节还有", days, region: "TW") == " 220 天")
        #expect(answer("离父亲节还有", days, region: "PL") == nil)
        #expect(answer("离父亲节还有", [days[0]], region: "US") == " 220 天")
        let independence = [Self.entry("Independence Day", 7, 4), Self.entry("Independence Day", 8, 15, in: "IN")]
        #expect(answer("days until Independence Day", independence) == nil)
    }

    @Test(arguments: [("CN", 274), ("HK", 274), ("TW", 283), ("US", nil)])
    func theNationalDayIsTheRegionsOwn(_ region: String, _ days: Int?) {
        let both = [Self.entry("国庆节", 10, 1, through: 7, in: "CN"), Self.entry("國慶日", 10, 10, in: "TW")]
        #expect(answer("离国庆还有", both, region: region) == days.map { " \($0) 天" })
    }

    @Test(arguments: [("CN", 121), ("US", 249), ("NZ", nil)])
    func labourDayIsTheRegionsOwn(_ region: String, _ days: Int?) {
        let both = [Self.entry("劳动节", 5, 1, in: "CN"), Self.entry("劳动节", 9, 6, in: "US")]
        #expect(answer("离劳动节还有", both, region: region) == days.map { " \($0) 天" })
    }

    @Test func aVeryLongTitleAndAShortLine() {
        let days = [Self.entry(String(repeating: "Holiday ", count: 50_000), 7, 4), Self.entry("Juneteenth", 6, 19)]
        #expect(answer("还有", days) == nil && answer("days until", days) == nil)
        #expect(answer("days until Juneteenth", days) == " = 170")
    }

    @Test(arguments: [true, false]) func aTableHandedOverCountsOnlyWhileTheSettingIsOn(_ on: Bool) async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig(change: { $0.calendarHolidays = on }) {
                $0.inlineAnswerPlace = { .init(timeZone: .gmt, region: "US") }
                $0.calendarHolidays = {
                    let now = Platform.current.clock.now
                    let day = CalendarHolidays.Entry(
                        calendar: "US", title: "Juneteenth", from: now + 3 * 86400, through: now + 3 * 86400, timeZone: .gmt)
                    return CalendarHolidays([day])
                }
            }
            r.start()
            r.host.type("days until Juneteenth")
            #expect(r.host.ghost == (on ? " = 3" : nil))
        }
    }

    @Test func aCalendarWithNoLaterDayStillDisagrees() {
        let days = [Self.entry("Father's Day", 6, 20, in: "US"), Self.entry("Father's Day", 9, 5, in: "AU")]
        #expect(answer("days until Father's Day", days, now: Self.date(2027, 6, 1)) == " = 19")
        #expect(answer("days until Father's Day", days, now: Self.date(2027, 6, 21)) == nil)
        #expect(answer("days until Father's Day", days, now: Self.date(2027, 6, 21), region: "AU") == " = 76")
        #expect(answer("days until Father's Day", [days[1]], now: Self.date(2027, 6, 21)) == " = 76")
        #expect(answer("days until Father's Day", days, now: Self.date(2027, 9, 6)) == " = 286")
    }

    @Test func duringAHolidayThatOneCalendarMakesLonger() {
        let days = [
            Self.entry("春节", 2, 6, through: 8, in: "A"), Self.entry("春节", 1, 26, year: 2028, in: "A"),
            Self.entry("春节", 2, 6, in: "B"), Self.entry("春节", 1, 26, year: 2028, in: "B"),
        ]
        #expect(answer("离春节还有", days, now: Self.date(2027, 2, 5)) == " 1 天")
        #expect(answer("离春节还有", days, now: Self.date(2027, 2, 7)) == nil)
        #expect(answer("离春节还有", days, now: Self.date(2027, 2, 9)) == " 351 天")
    }

    @Test func builtInDaysStay() {
        let days = [Self.entry("Juneteenth", 6, 19), Self.entry("圣诞节", 12, 25, year: 2026)]
        #expect(answer("离圣诞节还有", days) == " 359 天")
        #expect(answer("days until Christmas", days) == " = 359")
        #expect(answer("离6月1日还有", days) == " 152 天")
    }

    @Test func calendarsAreToldByTheirNames() {
        var config = Config.default
        let (us, games) = (HolidayCalendar(id: "1", title: "US Holidays"), HolidayCalendar(id: "2", title: "Match days"))
        #expect(!config.readsHolidays(from: us))
        config.calendarHolidays = true
        #expect(config.readsHolidays(from: us) && !config.readsHolidays(from: games))
        config.holidayCalendars = ["1": false, "2": true]
        #expect(!config.readsHolidays(from: us) && config.readsHolidays(from: games))
        for title in ["中国大陆节假日", "台灣節日", "日本の祝日", "대한민국 공휴일", "Feiertage in Deutschland", "Jours fériés en France"] {
            #expect(HolidayCalendar(id: "", title: title).isNamedForHolidays, "\(title)")
        }
    }

    @Test(arguments: ["香港假期", "TÜRKİYE TATİLLERİ", "Festdagar i Sverige", "Jours feries", "JOURS FÉRIÉS"])
    func namesInCapitalsOrWithoutAccents(_ title: String) {
        #expect(HolidayCalendar(id: "a", title: title).isNamedForHolidays)
    }

    @Test func theChoicesAreKeptOnThisMac() throws {
        var config = Config.default
        #expect(try !String(decoding: JSONEncoder().encode(config), as: UTF8.self).contains("oliday"))
        (config.calendarHolidays, config.holidayCalendars) = (true, ["1": false])
        let read = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        #expect(read.calendarHolidays && read.holidayCalendars == ["1": false])
        #expect(ICloudSync.neverSynced.isSuperset(of: ["calendarHolidays", "holidayCalendars"]))
    }
}
