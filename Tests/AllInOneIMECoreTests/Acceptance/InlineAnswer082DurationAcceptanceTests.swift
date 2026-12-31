import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082DurationAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let chinese: [(String, String)] = [
        ("9:30 到 11:15", "1 小时 45 分钟"), ("9:30到11:15", "1 小时 45 分钟"), ("14:00 至 15:30", "1 小时 30 分钟"), ("下午3点到5点半", "2 小时 30 分钟"),
        ("上午9点到下午5点", "8 小时"), ("10:15 到 11:00", "45 分钟"), ("11:00 到 1:00", "2 小时"), ("22:00 到 6:30", "8 小时 30 分钟"),
        ("开会 9:30 到 11:15", "1 小时 45 分钟"), ("开会 9:30-11:15", "1 小时 45 分钟"), ("会议 9:30~11:15", "1 小时 45 分钟"),
        ("会议 9:30–11:15", "1 小时 45 分钟"), ("9:30 到 8:00", "10 小时 30 分钟"), ("12:00 到 1:00", "1 小时"), ("13:00 到 1:00", "12 小时"),
        ("23:59 到 0:00", "1 分钟"), ("下午3点到下午2点", "23 小时"),
    ]

    @Test(arguments: chinese)
    func inChinese(_ before: String, _ written: String) {
        for ui in ["en", "zh-Hans"] {
            Answers.expect(before, .duration, "（\(written)）", Answers.knowingAll(ui: ui))
        }
    }

    @Test func inTraditionalCharacters() {
        let traditional = Answers.knowingAll(region: "TW", ui: "zh-Hant")
        Answers.expect("9:30 到 11:15", .duration, "（1 小時 45 分鐘）", traditional)
        Answers.expect("下午3點到5點半", .duration, "（2 小時 30 分鐘）", traditional)
    }

    static let english: [(String, String)] = [
        ("9am to 5pm", "8 h"), ("9:30-11:15", "1 h 45 min"), ("9:30 - 11:15", "1 h 45 min"), ("9:30–11:15", "1 h 45 min"),
        ("9:30~11:15", "1 h 45 min"), ("10:15 to 11:00", "45 min"), ("9am until 5pm", "8 h"), ("9:30am to 5pm", "7 h 30 min"),
        ("9 am to 5 pm", "8 h"), ("9am-5pm", "8 h"), ("Open 9am to 5pm", "8 h"), ("11:00 to 1:00", "2 h"), ("22:00 to 6:30", "8 h 30 min"),
        ("10pm to 6am", "8 h"), ("3pm to 2pm", "23 h"), ("11am to 12pm", "1 h"), ("11pm to 12am", "1 h"),
    ]

    @Test(arguments: english)
    func inEnglish(_ before: String, _ written: String) {
        Answers.expect(before, .duration, " (\(written))")
    }

    @Test(arguments: [
        "3-5", "3 到 5", "3 to 5", "从 3 到 5", "9:30", "9:30 到", "9:30-", "到 11:15", "9:30 到 9:30", "9am to 9am", "22:00 to 22:00",
        "25:00 到 26:00", "9:75 到 11:15", "9:30 11:15", "比分 3-5", "Score: 3-5", "John 3:16-18", "pages 9 to 11", "第3章到第5章",
        "2026-12-29", "138-0013-8000", "010-62781234", "9:30 to the end", "a9:30-11:15", "https://example.com/9:30-11:15",
        "从早到晚", "9:30 到 11:15 开会", "3点", "下午3点",
    ])
    func nothingWithoutTwoTimes(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherTextOrInAnotherLanguage() {
        Answers.nothingInAnySetting("9:30 到 11:15", after: " 开会")
        Answers.nothingInAnySetting("会議は 9:30-11:15")
    }
}

@Suite struct InlineAnswer082CountdownAcceptanceTests {
    typealias Answers = InlineAnswer082

    static func on(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, ui: String = "en") -> InlineAnswer.Setting {
        Answers.setting(now: InlineAnswer079.date(year, month, day, hour), ui: ui)
    }

    @Test(arguments: [
        ("离春节还有", SystemLunarFestival.spring.daysFromTuesday), ("距离国庆还有", 276),
        ("距中秋还有", SystemLunarFestival.midAutumn.daysFromTuesday), ("离6月1日还有", 154),
        ("離春節還有", SystemLunarFestival.spring.daysFromTuesday),
        ("距離中秋節還有", SystemLunarFestival.midAutumn.daysFromTuesday), ("離聖誕節還有", 361),
        ("今天距离春节还有", SystemLunarFestival.spring.daysFromTuesday),
        ("離6月1日還有", 154), ("离12月30日还有", 1), ("距12月28日还有", 364),
    ])
    func theSpecsOwnWords(_ before: String, _ days: Int) {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            Answers.expect(before, .countdown, " \(days) 天", Answers.knowingAll(ui: ui))
        }
    }

    static let named: [([String], Int)] = [
        (["元旦"], 3), (["春节"], SystemLunarFestival.spring.daysFromTuesday),
        (["除夕"], SystemLunarFestival.eve.daysFromTuesday), (["元宵节", "元宵"], SystemLunarFestival.lanterns.daysFromTuesday),
        (["情人节"], 47), (["劳动节", "五一"], 123), (["儿童节"], 154),
        (["端午节", "端午"], SystemLunarFestival.dragonBoat.daysFromTuesday), (["七夕"], SystemLunarFestival.seventh.daysFromTuesday),
        (["中秋节", "中秋"], SystemLunarFestival.midAutumn.daysFromTuesday), (["国庆节", "国庆", "十一"], 276),
        (["重阳节", "重阳"], SystemLunarFestival.ninth.daysFromTuesday),
        (["平安夜"], 360), (["圣诞节", "圣诞"], 361), (["年底"], 2),
    ]

    @Test(arguments: named)
    func theDaysWithAName(_ names: [String], _ days: Int) {
        for name in names {
            for words in ["离\(name)还有", "距离\(name)还有", "距\(name)还有"] {
                Answers.expect(words, .countdown, " \(days) 天")
            }
        }
    }

    @Test(arguments: [
        ("days until Christmas", 361), ("How many days until Christmas", 361), ("days until New Year's Day", 3),
        ("days until Valentine's Day", 47), ("days until Halloween", 306),
    ])
    func inEnglish(_ before: String, _ days: Int) {
        Answers.expect(before, .countdown, " = \(days)")
    }

    @Test func theNextOneFromTodayOnAndNothingOnTheDay() {
        #expect(Answers.answer("离圣诞节还有", Self.on(2026, 12, 24, 23))?.text == " 1 天")
        #expect(Answers.answer("离圣诞节还有", Self.on(2026, 12, 25, 0)) == nil)
        #expect(Answers.answer("离圣诞节还有", Self.on(2026, 12, 25, 23)) == nil)
        #expect(Answers.answer("days until Christmas", Self.on(2026, 12, 25)) == nil)
        #expect(Answers.answer("离圣诞节还有", Self.on(2026, 12, 26, 0))?.text == " 364 天")
        #expect(Answers.answer("离12月29日还有") == nil)
        #expect(Answers.answer("离年底还有", Self.on(2026, 12, 31)) == nil)
        #expect(Answers.answer("离元旦还有", Self.on(2026, 12, 31, 23))?.text == " 1 天")
        #expect(Answers.answer("离元旦还有", Self.on(2027, 1, 1)) == nil)
    }

    @Test func theLunarNewYearOfTheYearAfter() {
        let spring = SystemLunarFestival.spring, days = spring.days(from: 2027, 1, 1)
        #expect(Answers.answer("离春节还有", Self.on(2027, 1, days))?.text == " 1 天")
        #expect(Answers.answer("离除夕还有", Self.on(2027, 1, days)) == nil)
        #expect(Answers.answer("离春节还有", Self.on(2027, 1, 1 + days)) == nil)
        #expect(Answers.answer("离春节还有", Self.on(2027, 1, 2 + days))?.text == " \(spring.days(from: 2027, 1, 2 + days)) 天")
        #expect(Answers.answer("离春节还有", Self.on(2026, 2, 10))?.text == " \(spring.days(from: 2026, 2, 10)) 天")
    }

    @Test func todayIsTheDayInTheMacsZone() {
        let now = InlineAnswer079.date(2026, 12, 29, 20, in: "UTC")
        #expect(Answers.answer("离元旦还有", Answers.setting(now: now))?.text == " 2 天")
        #expect(Answers.answer("离元旦还有", Answers.setting(now: now, zone: InlineAnswer079.losAngeles))?.text == " 3 天")
    }

    @Test(arguments: [
        "离春节", "春节还有", "还有", "离家还有", "离下班还有", "距离公司还有", "离13月1日还有", "离2月30日还有", "离6月还有", "离春节还有一个月", "离开春节还有",
        "春节快乐", "国庆放假", "我们离得很近", "days until", "days until Friday", "days until the launch", "until Christmas", "Merry Christmas",
        "days until Christmas Eve dinner",
    ])
    func nothingForOtherWords(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherText() {
        Answers.nothingInAnySetting("离春节还有", after: "39 天")
        Answers.nothingInAnySetting("days until Christmas", after: " = 361")
    }
}
