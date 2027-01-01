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

@Suite struct InlineAnswer082DaysLeftAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let asked = [
        "离春节还有", "距离国庆还有", "距中秋还有", "离6月1日还有", "离12月30日还有", "离清明还有", "离母亲节还有", "离父亲节还有", "离感恩节还有",
        "离元旦还有", "离除夕还有", "离圣诞节还有", "离年底还有", "今天距离春节还有",
        "離春節還有", "距離國慶還有", "距離中秋節還有", "離6月1日還有", "離清明還有", "離母親節還有", "離父親節還有", "離感恩節還有", "離聖誕節還有", "離年底還有",
        "days until Christmas", "Days until Christmas", "how many days until Halloween", "How many days until Christmas",
        "How many more days until Christmas", "Number of days until Christmas", "days until New Year's Day",
        "days until Mother's Day", "days until Father\u{2019}s Day", "days until Thanksgiving", "days until Thanksgiving Day",
    ]

    @Test(arguments: asked)
    func nothingAfterWordsAskingForTheDaysLeft(_ words: String) {
        let days = [(2026, 2, 10), (2026, 12, 24), (2026, 12, 25), (2026, 12, 29), (2027, 6, 1), (2028, 4, 3)]
        for before in [words, words + " ", words + "\u{A0}", words + "\u{3000}"] {
            Answers.nothingInAnySetting(before)
            for (year, month, day) in days {
                for region in ["CN", "TW", "US", "CA", "GB", ""] {
                    let setting = Answers.setting(now: InlineAnswer079.date(year, month, day), region: region)
                    #expect(Answers.answer(before, setting) == nil, "\(before.debugDescription) \(region) \(year)-\(month)-\(day)")
                }
            }
        }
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
