import Foundation
import Testing
@testable import AllInOneIMECore

struct InlineAnswerTests {
    static func setting(zone: String = "Asia/Shanghai", region: String = "CN", language: String = "en", chinese: Bool = true,
                        now: String = "2026-12-22T04:00:00Z") -> InlineAnswer.Setting {
        InlineAnswer.Setting(now: ISO8601DateFormatter().date(from: now)!, timeZone: TimeZone(identifier: zone)!, region: region,
                             interfaceLanguage: language, writesChinese: chinese)
    }

    static func text(_ before: String, after: String = "", in setting: InlineAnswer.Setting = setting()) -> String? {
        InlineAnswer.answer(before: before, after: after, in: setting)?.text
    }

    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "ja"])
    func aLineInAnotherLanguageGetsOnlyWhatHasNoLanguage(_ interface: String) {
        let setting = Self.setting(language: interface)
        for line in ["身長は5 feet", "会議は下周三", "키는 5 feet", "締め切りは3天後", "회의 in 3 days"] {
            #expect(Self.text(line, in: setting) == nil, "\(line)")
        }
        #expect(Self.text("合計は3+5=", in: setting) == "8" && Self.text("합계 3+5=", in: setting) == "8")
    }

    @Test(arguments: [
        ("帮我看一下周三", nil), ("统一下周三", "（12月30日）"), ("确认一下周五", nil), ("我们线下周一", nil), ("看一下下周三", "（12月30日）"), ("我们下周三", "（12月30日）"),
        ("零下10华氏度", nil), ("零下华氏10度", nil), ("负10华氏度", nil), ("minus 10°F", nil), ("-10°F", " (-23.3°C)"),
        ("I'm 5 feet 10 inches", nil), ("5 feet and 10 inches", nil), ("5英尺10英寸", nil), ("6 lbs 8 oz", nil), ("I'm 10 inches", " (25.4 cm)"),
        ("QQ 1766462400", nil), ("订单1766462400", nil), ("订单号：1766462400", nil), ("tel:1555123456", nil), ("call 1555123456", nil),
        ("at 1766462400", " (2025-12-23 12:00)"),
    ] as [(String, String?)])
    func wordsBeforeAnAmountAreReadWithIt(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test(arguments: [
        ("3+5=", "8"), ("23 * 17 =", " 391"), ("3+5＝", "8"), ("一共3+5=", "8"), ("total 3+5=", "8"), ("（1+2）×3=", "9"),
        ("50%=", "0.5"), ("2^10=", "1024"), ("- 3+5=", "8"), ("1. 3+5=", "8"), ("-3+5=", "2"), ("10÷4=", "2.5"), ("first\n3+5=", "8"),
        ("note, 3+5=", "8"), ("3+5= ", "8"), ("23 * 17 = ", "391"),
    ])
    func aSumIsAnsweredAfterItsEqualsSign(_ typed: String, _ answer: String) {
        #expect(Self.text(typed) == answer)
        #expect(InlineAnswer.answer(before: typed, after: "", in: Self.setting())?.kind == .sum)
    }

    @Test(arguments: [
        "3+5", "5=", "a=", "3+5==", "3!=", "x=3=", "x=3+5=", "1/0=", "3+=", "https://a.com/3/5=", "https://a.com?q&3+5=", "x + 3 =",
        "a3+5=", "f(3+5)=", "1,000+5=", "$3+5=", "room 12 3+5=", "2026-12-23=", "12:30+5=", "3+5=  ", "=", "",
    ])
    func noSumElsewhere(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test(arguments: [
        ("下周三", "（12月30日）"), ("下下周一", "（2027年1月4日）"), ("本周五", "（12月25日）"), ("这周日", "（12月27日）"), ("下星期天", "（2027年1月3日）"),
        ("下礼拜二", "（12月29日）"), ("下週三", "（12月30日）"), ("我们下个星期三", "（12月30日）"), ("3天后", "（12月25日）"), ("三天后", "（12月25日）"),
        ("两周后", "（2027年1月5日）"), ("兩週後", "（2027年1月5日）"), ("十天之后", "（2027年1月1日）"), ("in 3 days", " (Dec 25)"),
        ("Let's meet in 2 weeks", " (Jan 5, 2027)"), ("5 days from now", " (Dec 27)"), ("in 1 day", " (Dec 23)"), ("In 2 days", " (Dec 24)"),
    ])
    func aDayIsAnswered(_ typed: String, _ answer: String) { #expect(Self.text(typed) == answer) }

    @Test(arguments: [
        "今天", "明天", "tomorrow", "next Friday", "周三", "上周三", "下下下周三", "第三天后", "三四天后", "几天后", "within 3 days", "check-in 3 days",
        "in 3 day", "in 0 days", "1.5天后", "in a few days",
    ])
    func noDayElsewhere(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test(arguments: [
        ("Call at 3pm PST", " (7:00 AM next day in Beijing)"), ("3:30 pm EST", " (4:30 AM next day in Beijing)"),
        ("15:00 UTC", " (11:00 PM in Beijing)"), ("3PM ET", " (4:00 AM next day in Beijing)"), ("3pm cst", " (5:00 AM next day in Beijing)"),
        ("12am GMT", " (8:00 AM in Beijing)"), ("明天3pm PST", "（北京时间次日 7:00）"), ("美西时间下午3点", "（北京时间次日 7:00）"),
        ("美东时间 9:30", "（北京时间 22:30）"), ("9点半美东时间", "（北京时间 22:30）"), ("东京时间下午三点", "（北京时间 14:00）"),
        ("9:00 IST", " (11:30 AM in Beijing)"),
    ])
    func aTimeElsewhereIsAnswered(_ typed: String, _ answer: String) { #expect(Self.text(typed) == answer) }

    @Test func aTimeGoesToTheMacsZoneElseToBeijing() {
        let west = Self.setting(zone: "America/Los_Angeles", region: "US"), english = Self.setting(zone: "America/Los_Angeles", chinese: false)
        #expect(Self.text("3pm PST", in: west) == " (7:00 AM next day in Beijing)")
        #expect(Self.text("3pm PST", in: english) == nil)
        #expect(Self.text("15:00 HKT", in: west) == " (11:00 PM previous day in Los Angeles)")
        #expect(Self.text("北京时间 15:00", in: west) == "（美西时间前一天 23:00）")
        #expect(Self.text("北京时间 15:00") == nil)
        #expect(Self.text("3pm PST", in: Self.setting(language: "zh-Hans")) == "（北京时间次日 7:00）")
        #expect(Self.text("3pm PST", in: Self.setting(language: "zh-Hant")) == "（北京時間次日 7:00）")
        #expect(Self.text("3pm PT", in: Self.setting(now: "2026-07-01T04:00:00Z")) == " (6:00 AM next day in Beijing)")
        #expect(Self.text("3pm PST", in: Self.setting(now: "2026-07-01T04:00:00Z")) == " (7:00 AM next day in Beijing)")
    }

    @Test(arguments: ["会议3pm CST", "3 PST", "15:00 West", "13pm PST", "25:00 UTC", "PST", "3pm", "15:00 est", "v3.15:00 UTC", "晚上12点北京时间"])
    func noTimeElsewhere(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test(arguments: [
        ("5 miles", " (8 km)"), ("5英里", "（8 公里）"), ("五英里", "（8 公里）"), ("I ran 10 miles", " (16.1 km)"), ("6 feet", " (1.83 m)"),
        ("5 inches", " (12.7 cm)"), ("5 inch", " (12.7 cm)"), ("100 lbs", " (45.4 kg)"), ("3 oz", " (85 g)"), ("60 mph", " (96.6 km/h)"),
        ("72°F", " (22.2°C)"), ("-40 °F", " (-40°C)"), ("华氏 72 度", "（22.2°C）"), ("500 sq ft", " (46.5 m²)"), ("1,000 miles", " (1610 km)"),
        ("100平方英尺", "（9.29 平方米）"), ("跑了5 miles", "（8 公里）"), ("5加仑", "（18.9 升）"),
    ])
    func aMeasureIsAnswered(_ typed: String, _ answer: String) { #expect(Self.text(typed) == answer) }

    @Test func metricGoesToUSUnitsOnlyInEnglishInTheUS() {
        let us = Self.setting(zone: "America/New_York", region: "US")
        for (typed, answer) in [("10 km", " (6.21 miles)"), ("5 m", " (16.4 ft)"), ("70 kg", " (154 lb)"), ("20°C", " (68°F)"), ("2 L", " (0.528 gal)")] {
            #expect(Self.text(typed, in: us) == answer)
            #expect(Self.text(typed) == nil)
            #expect(Self.text("跑了" + typed, in: us) == nil)
        }
        #expect(Self.text("5m", in: us) == nil)
        #expect(Self.text("5英里", in: Self.setting(language: "zh-Hant")) == "（8 公里）")
        #expect(Self.text("6英尺", in: Self.setting(language: "zh-Hant")) == "（1.83 公尺）")
    }

    @Test(arguments: ["5 in", "miles", "A5 miles", "3-5 miles", "1/2 mile", "$100", "¥100", "100 USD", "0 miles", "1,5 miles", "5 smiles", "5\""])
    func noMeasureElsewhere(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test func aTimestampIsAnswered() {
        #expect(Self.text("1766448000") == " (2025-12-23 08:00)")
        #expect(Self.text("1766448000123") == " (2025-12-23 08:00)")
        #expect(Self.text("时间1766448000") == "（2025-12-23 08:00）")
        #expect(Self.text("at: 1766448000", in: Self.setting(zone: "UTC")) == " (2025-12-23 00:00)")
        for typed in ["+1766448000", "-1766448000", "1 1766448000", "a1766448000", "2766448000", "17664480001", "https://a.com/1766448000",
                      "0.1766448000", "0999999999", "https://a.com?t=1766448000"] {
            #expect(Self.text(typed) == nil, "\(typed)")
        }
    }

    @Test func onlyAtTheEndOfTheLine() {
        #expect(Self.text("3+5=", after: "8") == nil)
        #expect(Self.text("3+5=", after: "  \nmore") == "8")
        #expect(Self.text("你好\n5 miles") == " (8 km)")
        #expect(Self.text(String(repeating: "长", count: 400) + "5 miles") == "（8 公里）")
        #expect(Self.text(String(repeating: "1+", count: 400) + "1=") == nil)
    }
}
