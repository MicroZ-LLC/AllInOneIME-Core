import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079TimeZoneAcceptanceTests {
    static let fromShanghai: [(String, String)] = [
        ("3pm PST", "7:00 AM next day"), ("3 pm PST", "7:00 AM next day"), ("3:30 pm PST", "7:30 AM next day"),
        ("15:00 PST", "7:00 AM next day"), ("12am PST", "4:00 PM"), ("12pm PST", "4:00 AM next day"),
        ("3pm PDT", "6:00 AM next day"), ("3pm PT", "7:00 AM next day"), ("3pm EST", "4:00 AM next day"),
        ("3pm EDT", "3:00 AM next day"), ("3pm ET", "4:00 AM next day"), ("3pm CST", "5:00 AM next day"),
        ("3pm CDT", "4:00 AM next day"), ("3pm CT", "5:00 AM next day"), ("3pm MST", "6:00 AM next day"),
        ("3pm MDT", "5:00 AM next day"), ("3pm MT", "6:00 AM next day"), ("3pm GMT", "11:00 PM"), ("3pm UTC", "11:00 PM"),
        ("3pm BST", "10:00 PM"), ("3pm CET", "10:00 PM"), ("3pm CEST", "9:00 PM"), ("3pm JST", "2:00 PM"),
        ("3pm KST", "2:00 PM"), ("3pm IST", "5:30 PM"), ("3pm AEST", "1:00 PM"), ("3pm AEDT", "12:00 PM"),
    ]

    @Test(arguments: fromShanghai)
    func anEnglishTimeInBeijing(_ before: String, _ there: String) {
        InlineAnswer079.expect(before, .timeZone, " (\(there) in Beijing)")
    }

    @Test func theSpecsOwnRows() {
        InlineAnswer079.expect("3pm PST", .timeZone, "（北京时间次日 7:00）", InlineAnswer079.setting(ui: "zh-Hans"))
        InlineAnswer079.expect("3pm PST", .timeZone, " (7:00 AM next day in Beijing)")
        InlineAnswer079.expect("Call at 3pm PST", .timeZone, " (7:00 AM next day in Beijing)", InlineAnswer079.setting(ui: "zh-Hans"))
    }

    @Test(arguments: [
        ("我们 3pm PST", "（北京时间次日 7:00）"), ("美西时间下午3点", "（北京时间次日 7:00）"),
        ("开会是美西时间下午3点", "（北京时间次日 7:00）"), ("美东时间下午3点", "（北京时间次日 4:00）"),
        ("美东时间 15:00", "（北京时间次日 4:00）"),
    ])
    func aChineseTimeInBeijing(_ before: String, _ text: String) {
        InlineAnswer079.expect(before, .timeZone, text)
    }

    @Test func beijingTimeElsewhere() throws {
        let setting = InlineAnswer079.setting(zone: InlineAnswer079.newYork, region: "US")
        let answer = try #require(InlineAnswer079.answer("北京时间 15:00", setting))
        #expect(answer.kind == .timeZone && answer.text.hasPrefix("（") && answer.text.hasSuffix("）"))
        #expect(answer.text.contains("2:00") && !answer.text.contains("次日") && !answer.text.contains("前一"), "\(answer.text)")
    }

    @Test(arguments: [
        ("3pm PST", InlineAnswer079.newYork, "6:00 PM"), ("3pm EST", InlineAnswer079.losAngeles, "12:00 PM"),
        ("3pm UTC", "Europe/Paris", "4:00 PM"), ("3pm PST", "Asia/Kolkata", "4:30 AM next day"),
        ("9am JST", InlineAnswer079.losAngeles, "4:00 PM previous day"),
    ])
    func theTargetIsTheMacsZone(_ before: String, _ zone: String, _ there: String) throws {
        let answer = try #require(InlineAnswer079.answer(before, InlineAnswer079.setting(zone: zone, region: "US")))
        #expect(answer.kind == .timeZone && answer.text.hasPrefix(" (\(there)") && answer.text.hasSuffix(")"), "\(answer.text)")
        #expect(!answer.text.contains("Beijing"), "\(answer.text)")
    }

    @Test func inTheSourcesOwnZoneItIsBeijingForThoseWhoWriteChinese() {
        let writes = InlineAnswer079.setting(zone: InlineAnswer079.losAngeles, region: "US")
        InlineAnswer079.expect("3pm PST", .timeZone, " (7:00 AM next day in Beijing)", writes)
        let not = InlineAnswer079.setting(zone: InlineAnswer079.losAngeles, region: "US", writesChinese: false)
        InlineAnswer079.nothing("3pm PST", not)
        InlineAnswer079.nothing("3pm PT", not)
    }

    @Test(arguments: ["北京时间 15:00", "3pm HKT", "3pm SGT"])
    func nothingWhereTheMacAndBeijingAreTheSourcesOffset(_ before: String) {
        InlineAnswer079.nothing(before)
        InlineAnswer079.nothing(before, InlineAnswer079.setting(ui: "zh-Hans"))
    }

    static let daylight: [(Int, Int, String, String)] = [
        (3, 6, "3pm PT", "7:00 AM next day"), (3, 10, "3pm PT", "6:00 AM next day"), (7, 15, "3pm PT", "6:00 AM next day"),
        (7, 15, "3pm ET", "3:00 AM next day"), (7, 15, "3pm CT", "4:00 AM next day"), (7, 15, "3pm MT", "5:00 AM next day"),
        (10, 30, "3pm PT", "6:00 AM next day"), (11, 3, "3pm PT", "7:00 AM next day"), (7, 15, "3pm PST", "7:00 AM next day"),
        (7, 15, "3pm EST", "4:00 AM next day"), (7, 15, "3pm CET", "10:00 PM"),
    ]

    @Test(arguments: daylight)
    func theShortNamesFollowTodaysDaylightSaving(_ month: Int, _ day: Int, _ before: String, _ there: String) {
        let now = InlineAnswer079.date(2026, month, day, 17)
        InlineAnswer079.expect(before, .timeZone, " (\(there) in Beijing)", InlineAnswer079.setting(now: now))
    }

    @Test func theMacsOwnDaylightSaving() {
        let summer = InlineAnswer079.date(2026, 7, 15, 12, in: "Europe/London")
        let answer = InlineAnswer079.answer("3pm UTC", InlineAnswer079.setting(now: summer, zone: "Europe/London"))
        #expect(answer?.text.hasPrefix(" (4:00 PM") == true, "\(answer?.text ?? "nil")")
    }

    @Test func cstInAChineseLineIsAmbiguous() {
        InlineAnswer079.nothing("我们 3pm CST")
        InlineAnswer079.nothing("开会时间 15:00 CST", InlineAnswer079.setting(zone: InlineAnswer079.newYork))
        InlineAnswer079.nothing("3pm CST", InlineAnswer079.setting(ui: "zh-Hans"))
    }

    @Test(arguments: [
        "3pm", "Meet at 3pm", "15:00", "下午3点", "美东时间", "北京时间", "PST", "He is a PT", "I love my PT", "3 PT",
        "Chapter 3 ET", "25:00 PST", "15:75 PST", "13pm PST", "3pm PSTX", "3pm pasta", "3pm ETA", "a3pm PST", "3pm PST!x",
        "ratio 3:2", "see John 15:13", "https://example.com/3pm-PST", "3pm PST meeting moved",
    ])
    func nothingWithoutATimeAndAZone(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }
}
