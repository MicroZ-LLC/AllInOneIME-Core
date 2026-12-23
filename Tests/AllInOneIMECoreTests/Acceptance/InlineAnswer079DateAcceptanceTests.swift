import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079DateAcceptanceTests {
    static let chinese: [(String, String)] = [
        ("下周三", "（12月30日）"), ("我们下周三", "（12月30日）"), ("下周一", "（12月28日）"), ("下周四", "（12月31日）"),
        ("下周五", "（2027年1月1日）"), ("下周日", "（2027年1月3日）"), ("下周天", "（2027年1月3日）"),
        ("下下周三", "（2027年1月6日）"), ("我们下下周一", "（2027年1月4日）"), ("这周三", "（12月23日）"), ("本周三", "（12月23日）"),
        ("这周一", "（12月21日）"), ("这周六", "（12月26日）"), ("本周日", "（12月27日）"), ("下星期三", "（12月30日）"),
        ("下礼拜三", "（12月30日）"), ("3天后", "（12月25日）"), ("9天后", "（12月31日）"), ("10天后", "（2027年1月1日）"),
        ("30天后", "（2027年1月21日）"), ("1周后", "（12月29日）"), ("2周后", "（2027年1月5日）"), ("下週三", "（12月30日）"),
        ("下下週三", "（2027年1月6日）"), ("這週三", "（12月23日）"), ("本週五", "（12月25日）"), ("下禮拜三", "（12月30日）"),
        ("3天後", "（12月25日）"), ("2週後", "（2027年1月5日）"), ("Sarah 下周三", "（12月30日）"),
    ]

    @Test(arguments: chinese)
    func aChineseDate(_ before: String, _ text: String) {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            InlineAnswer079.expect(before, .date, text, InlineAnswer079.setting(ui: ui))
        }
    }

    static func names(_ text: String?, month: String, day: Int) -> Bool {
        guard let text, text.hasPrefix(" ("), text.hasSuffix(")") else { return false }
        return text.range(of: "\\b(\(month)[a-z]*\\.? \(day)|\(day) \(month)[a-z]*)\\b", options: .regularExpression) != nil
    }

    @Test(arguments: [
        ("in 3 days", "Dec", 25), ("See you in 3 days", "Dec", 25), ("3 days from now", "Dec", 25), ("in 1 week", "Dec", 29),
        ("in 9 days", "Dec", 31),
    ])
    func anEnglishDateThisYear(_ before: String, _ month: String, _ day: Int) {
        let answer = InlineAnswer079.answer(before)
        #expect(answer?.kind == .date)
        #expect(Self.names(answer?.text, month: month, day: day), "\(answer?.text ?? "nil")")
        #expect(answer?.text.contains("202") == false, "no year within the year: \(answer?.text ?? "nil")")
    }

    @Test(arguments: [("in 2 weeks", "Jan", 5), ("in 10 days", "Jan", 1), ("2 weeks from now", "Jan", 5)])
    func anEnglishDateNextYearSaysTheYear(_ before: String, _ month: String, _ day: Int) {
        let english = InlineAnswer079.answer("Let's meet " + before, InlineAnswer079.setting(ui: "zh-Hans"))
        #expect(english?.kind == .date)
        #expect(Self.names(english?.text, month: month, day: day), "\(english?.text ?? "nil")")
        #expect(english?.text.contains("2027") == true, "\(english?.text ?? "nil")")
    }

    @Test func todayIsTheDayInTheMacsZone() {
        let now = InlineAnswer079.date(2026, 12, 22, 20, in: "UTC")
        InlineAnswer079.expect("3天后", .date, "（12月26日）", InlineAnswer079.setting(now: now))
        InlineAnswer079.expect("3天后", .date, "（12月25日）", InlineAnswer079.setting(now: now, zone: InlineAnswer079.losAngeles))
    }

    static let boundaries: [(Int, Int, Int, Int, String, String, String)] = [
        (2026, 3, 7, 23, InlineAnswer079.losAngeles, "1天后", "（3月8日）"),
        (2026, 3, 7, 23, InlineAnswer079.losAngeles, "2天后", "（3月9日）"),
        (2026, 3, 8, 0, InlineAnswer079.losAngeles, "1天后", "（3月9日）"),
        (2026, 10, 31, 23, InlineAnswer079.losAngeles, "1天后", "（11月1日）"),
        (2026, 11, 1, 0, InlineAnswer079.losAngeles, "1天后", "（11月2日）"),
        (2026, 1, 31, 12, InlineAnswer079.shanghai, "1天后", "（2月1日）"),
        (2028, 2, 28, 12, InlineAnswer079.shanghai, "1天后", "（2月29日）"),
        (2026, 2, 28, 12, InlineAnswer079.shanghai, "1天后", "（3月1日）"),
        (2026, 12, 31, 23, InlineAnswer079.shanghai, "1天后", "（2027年1月1日）"),
        (2027, 1, 1, 0, InlineAnswer079.shanghai, "这周一", "（2026年12月28日）"),
        (2026, 12, 27, 23, InlineAnswer079.shanghai, "下周一", "（12月28日）"),
        (2026, 12, 27, 23, InlineAnswer079.shanghai, "这周一", "（12月21日）"),
        (2026, 12, 28, 0, InlineAnswer079.shanghai, "下周一", "（2027年1月4日）"),
    ]

    @Test(arguments: boundaries)
    func monthsYearsWeeksAndDaylightSaving(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ zone: String, _ typed: String,
                                           _ text: String) {
        let now = InlineAnswer079.date(year, month, day, hour, 30, in: zone)
        InlineAnswer079.expect(typed, .date, text, InlineAnswer079.setting(now: now, zone: zone))
    }

    @Test(arguments: [
        "今天", "明天", "后天", "昨天", "tomorrow", "See you tomorrow", "today", "next Friday", "see you next week", "周三",
        "星期三", "上周三", "下周", "这周", "下周末", "下个月", "我们下周见", "下周三开会", "3天前", "3天", "两周", "第3天", "周后",
        "天后", "她是歌坛天后", "一周三次，每周三", "下周三。", "下周三，", "下周三（12月30日）", "下周三 12月30日", "within 3 days",
        "Join 3 days", "3 days", "3 days ago", "in three days", "in 2019", "in 3 daysx", "bin 3 days", "in 3 days we leave",
        "the next 2 weeks", "https://example.com/in 3 days/",
    ])
    func nothingForOtherWordsAboutDays(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test(arguments: ["（12月30日）", "(12/30)", " 12月30日", "开会"])
    func nothingWhereSomethingAlreadyFollows(_ after: String) {
        InlineAnswer079.nothing("下周三", after: after)
    }
}
