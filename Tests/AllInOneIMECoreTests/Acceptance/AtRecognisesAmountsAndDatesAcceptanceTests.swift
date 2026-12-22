import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum AtRecognises {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static let now = date(2026, 12, 22, hour: 10)

    static func day(_ text: String) -> [Int]? {
        DateText.day(text, now: now, calendar: calendar).map {
            let parts = calendar.dateComponents([.year, .month, .day], from: $0)
            return [parts.year!, parts.month!, parts.day!]
        }
    }

    static func query(_ text: String, letters: String? = nil, composing: Bool = false, chineseFirst: Bool = true,
                      traditional: Bool = false, app: String? = nil, usage: CommandUsage = CommandUsage()) -> OneAtInserts.Query {
        OneAtInserts.Query(text: text, letters: letters, composing: composing, chineseFirst: chineseFirst, traditional: traditional,
                           now: now, calendar: calendar, app: app, usage: usage)
    }
}

@Suite struct AtRecognisesAmountsAndDatesAcceptanceTests {
    static let amounts: [(String, Int64)] = [
        ("12345.6", 1_234_560), ("１２３４５．６", 1_234_560), ("12,345.60", 1_234_560), ("99元", 9_900), ("100", 10_000),
        ("2000", 200_000), ("10005", 1_000_500), ("¥1010", 101_000), ("￥3.5", 350), ("107000.53", 10_700_053),
        ("16409.02", 1_640_902), ("1680.32", 168_032), ("0.6", 60), ("0.06", 6), ("1,234,567", 123_456_700),
        ("105000元", 10_500_000), ("100010000元", 10_001_000_000), ("9999999", 999_999_900), ("999999999999.99", 99_999_999_999_999),
        ("¥5", 500), ("42元", 4_200), ("¥13800138000", 1_380_013_800_000), ("12,345", 1_234_500), (" 100 ", 10_000),
        ("¥12,345.60", 1_234_560),
    ]

    @Test(arguments: amounts)
    func anAmount(_ text: String, _ cents: Int64) {
        #expect(AmountText.cents(text) == cents)
    }

    @Test(arguments: [
        "5", "42", "00123", "000000", "1,23", "1,2345", "12,34,567", "123.1769", "-5", "+100", "1e5", "1.2.3", "192.168.1.1",
        "13800138000", "138 0013 8000", "+8613800138000", "010-62781234", "62781234", "400-800-8820", "4155550100",
        "415-555-0100", "+1 415 555 0100", "(415)555-0100", "12345678", "202612221234567890", "6222021234567890123",
        "SF1234567890", "20261222", "20261322", "2026-13-01", "1000000000000", "¥", "元", "元99", "99元钱", "100块", "$99",
        "100%", "100+1", "100 200", "一百", "abc", "", "100.", ".5", "12,345.601",
    ])
    func notAnAmount(_ text: String) {
        #expect(AmountText.cents(text) == nil, "\(text)")
    }

    static let capitals: [(Int64, String)] = [
        (1_234_560, "壹万贰仟叁佰肆拾伍元陆角"), (10_000, "壹佰元整"), (200_000, "贰仟元整"), (1_000_500, "壹万零伍元整"),
        (101_000, "壹仟零壹拾元整"), (10_700_053, "壹拾万柒仟元伍角叁分"), (1_640_902, "壹万陆仟肆佰零玖元零贰分"),
        (168_032, "壹仟陆佰捌拾元叁角贰分"), (60, "陆角"), (6, "陆分"), (9_900, "玖拾玖元整"), (350, "叁元伍角"),
        (123_456_700, "壹佰贰拾叁万肆仟伍佰陆拾柒元整"), (10_500_000, "壹拾万伍仟元整"), (1_200_300_000, "壹仟贰佰万叁仟元整"),
        (10_001_000_000, "壹亿零壹万元整"), (999_999_900, "玖佰玖拾玖万玖仟玖佰玖拾玖元整"),
        (99_999_999_999_999, "玖仟玖佰玖拾玖亿玖仟玖佰玖拾玖万玖仟玖佰玖拾玖元玖角玖分"),
    ]

    @Test(arguments: capitals)
    func inCapitals(_ cents: Int64, _ words: String) {
        #expect(AmountText.capitals(cents) == words)
    }

    @Test func inTraditionalCapitals() {
        #expect(AmountText.capitals(1_234_560, traditional: true) == "壹萬貳仟參佰肆拾伍元陸角")
    }

    @Test(arguments: [(Int64(1_234_560), "12,345.60"), (6, "0.06"), (100_000_000, "1,000,000.00"), (10_000, "100.00"),
                      (99_999_999_999_999, "999,999,999,999.99")])
    func grouped(_ cents: Int64, _ text: String) {
        #expect(AmountText.grouped(cents) == text)
    }

    static let dates: [(String, [Int])] = [
        ("今天", [2026, 12, 22]), ("今日", [2026, 12, 22]), ("明天", [2026, 12, 23]), ("明日", [2026, 12, 23]),
        ("后天", [2026, 12, 24]), ("後天", [2026, 12, 24]), ("大后天", [2026, 12, 25]), ("大後天", [2026, 12, 25]),
        ("昨天", [2026, 12, 21]), ("昨日", [2026, 12, 21]), ("前天", [2026, 12, 20]), ("today", [2026, 12, 22]),
        ("Tomorrow", [2026, 12, 23]), ("yesterday", [2026, 12, 21]), (" today ", [2026, 12, 22]), ("2026-12-22", [2026, 12, 22]),
        ("2026/1/5", [2026, 1, 5]), ("2026.12.22", [2026, 12, 22]), ("20261222", [2026, 12, 22]), ("2026年1月5日", [2026, 1, 5]),
        ("12月22日", [2026, 12, 22]), ("２０２６－１２－２２", [2026, 12, 22]), ("2028-02-29", [2028, 2, 29]),
        ("1900-01-01", [1900, 1, 1]), ("2100-12-31", [2100, 12, 31]),
    ]

    @Test(arguments: dates)
    func aDay(_ text: String, _ parts: [Int]) {
        #expect(AtRecognises.day(text) == parts)
    }

    @Test(arguments: [
        "2026-13-01", "20261322", "2026-02-29", "2026-04-31", "2月30日", "13月1日", "1899-12-31", "2101-01-01", "11/5", "12-22",
        "12.22", "今天开会", "今天吃什么", "明天的天气", "明天下午3点开会", "today at 3", "see you tomorrow", "todays", "1.2.3",
        "192.168.1.1", "123.1769", "12345", "13800138000", "62781234", "2026-12", "2026年12月", "2026-12-22 开会", "22/12/2026",
        "周五", "monday", "now", "",
    ])
    func notADay(_ text: String) {
        #expect(AtRecognises.day(text) == nil, "\(text)")
    }

    @Test func theFormsOfADay() {
        let day = AtRecognises.date(2026, 12, 22)
        #expect(DateText.forms(day, chinese: true, calendar: AtRecognises.calendar)
            == ["2026-12-22", "2026年12月22日", "12月22日星期二", "2026/12/22"])
        #expect(DateText.forms(day, chinese: false, calendar: AtRecognises.calendar)
            == ["2026-12-22", "December 22, 2026", "Tuesday, December 22, 2026", "Dec 22, 2026"])
        let january = AtRecognises.date(2026, 1, 5)
        #expect(DateText.forms(january, chinese: true, calendar: AtRecognises.calendar).prefix(3)
            == ["2026-01-05", "2026年1月5日", "1月5日星期一"])
        #expect(DateText.forms(january, chinese: false, calendar: AtRecognises.calendar).prefix(3)
            == ["2026-01-05", "January 5, 2026", "Monday, January 5, 2026"])
    }
}
