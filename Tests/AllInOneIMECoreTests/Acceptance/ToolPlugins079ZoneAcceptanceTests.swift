import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("ToolPlugins079: @zone", .enabled(if: Available.javaScript))
struct ToolPlugins079ZoneAcceptanceTests {
    static func todayAtThree(_ source: String, _ target: String) throws -> (time: String, days: Int) {
        var from = Calendar(identifier: .gregorian)
        from.timeZone = try #require(TimeZone(identifier: source))
        var to = from
        to.timeZone = try #require(TimeZone(identifier: target))
        var parts = from.dateComponents([.year, .month, .day], from: Date())
        parts.hour = 15
        let date = try #require(from.date(from: parts))
        let there = to.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        var plain = Calendar(identifier: .gregorian)
        plain.timeZone = try #require(TimeZone(identifier: "UTC"))
        let here = try #require(plain.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)))
        let day = try #require(plain.date(from: DateComponents(year: there.year, month: there.month, day: there.day)))
        return (String(format: "%02d:%02d", there.hour ?? 0, there.minute ?? 0), Int(day.timeIntervalSince(here) / 86400))
    }

    static func suffix(_ days: Int, _ language: Language) -> String {
        guard days != 0 else { return "" }
        let count = days > 0 ? "+\(days)" : "\(days)"
        return language == .chinese ? " (\(count)天)" : " (\(count) day)"
    }

    static let pairs: [(String, String, String, String)] = [
        ("Asia/Shanghai", "America/Los_Angeles", "Beijing", "Los Angeles"),
        ("America/Los_Angeles", "Asia/Shanghai", "Los Angeles", "Beijing"),
        ("Europe/London", "Asia/Tokyo", "London", "Tokyo"),
    ]
    static let chineseNames = ["Beijing": "北京", "Los Angeles": "洛杉矶", "London": "伦敦", "Tokyo": "东京"]

    @Test(arguments: pairs)
    func theExactLineInBothLanguages(_ source: String, _ target: String, _ from: String, _ to: String) throws {
        let there = try Self.todayAtThree(source, target)
        let fromZh = try #require(Self.chineseNames[from]), toZh = try #require(Self.chineseNames[to])
        let english = "15:00 \(from) = \(there.time) \(to)\(Self.suffix(there.days, .english))"
        let chinese = "15:00 \(fromZh) = \(there.time) \(toZh)\(Self.suffix(there.days, .chinese))"
        for input in ["3pm \(from.lowercased()) \(to.lowercased())", "15:00 \(from) \(to)", "下午3点 \(fromZh) \(toZh)"] {
            #expect(try Tool079.run("zone", input, language: .english) == english, "\(input)")
            #expect(try Tool079.run("zone", input, language: .chinese) == chinese, "\(input)")
        }
    }

    @Test(arguments: [("3pm beijing la", "15:00 Beijing"), ("9am beijing la", "09:00 Beijing"), ("3:30pm beijing la", "15:30 Beijing"),
                      ("12am beijing la", "00:00 Beijing"), ("12pm beijing la", "12:00 Beijing"), ("3PM Beijing LA", "15:00 Beijing"),
                      ("上午9点 北京 洛杉矶", "09:00 Beijing"), ("晚上8点 北京 洛杉矶", "20:00 Beijing")])
    func waysToWriteTheTime(_ input: String, _ start: String) throws {
        let text = try Tool079.run("zone", input)
        #expect(text.hasPrefix(start + " = "), "\(text)")
    }

    static let dated: [(String, String)] = [
        ("2026-01-15 12:00 utc new york", "07:00 New York"), ("2026-07-15 12:00 utc new york", "08:00 New York"),
        ("2026-01-15 12:00 utc london", "12:00 London"), ("2026-07-15 12:00 utc london", "13:00 London"),
        ("2026-01-15 12:00 utc paris", "13:00 Paris"), ("2026-07-15 12:00 utc paris", "14:00 Paris"),
        ("2026-01-15 12:00 utc sydney", "23:00 Sydney"), ("2026-07-15 12:00 utc sydney", "22:00 Sydney"),
        ("2026-01-15 09:00 utc auckland", "22:00 Auckland"), ("2026-07-15 09:00 utc auckland", "21:00 Auckland"),
        ("2026-01-15 12:00 utc santiago", "09:00 Santiago"), ("2026-07-15 12:00 utc santiago", "08:00 Santiago"),
        ("2026-01-15 12:00 utc beijing", "20:00 Beijing"), ("2026-07-15 12:00 utc beijing", "20:00 Beijing"),
        ("2026-01-15 12:00 utc tokyo", "21:00 Tokyo"), ("2026-07-15 12:00 utc tokyo", "21:00 Tokyo"),
        ("2026-01-15 12:00 utc delhi", "17:30"), ("2026-07-15 12:00 utc delhi", "17:30"),
        ("2026-03-07 12:00 utc new york", "07:00 New York"), ("2026-03-09 12:00 utc new york", "08:00 New York"),
        ("2026-10-31 12:00 utc new york", "08:00 New York"), ("2026-11-02 12:00 utc new york", "07:00 New York"),
        ("2026-03-28 12:00 utc london", "12:00 London"), ("2026-03-30 12:00 utc london", "13:00 London"),
        ("2026-03-09 12:00 utc london", "12:00 London"), ("2026-10-26 12:00 utc london", "12:00 London"),
    ]

    static let edges: [(String, String)] = [
        ("2026-03-08 06:59 utc new york", "01:59 New York"), ("2026-03-08 07:00 utc new york", "03:00 New York"),
        ("2026-11-01 05:59 utc new york", "01:59 New York"), ("2026-11-01 06:00 utc new york", "01:00 New York"),
        ("2027-03-14 06:59 utc new york", "01:59 New York"), ("2027-03-14 07:00 utc new york", "03:00 New York"),
        ("2027-11-07 05:59 utc new york", "01:59 New York"), ("2027-11-07 06:00 utc new york", "01:00 New York"),
        ("2026-03-08 09:59 utc la", "01:59 Los Angeles"), ("2026-03-08 10:00 utc la", "03:00 Los Angeles"),
        ("2026-03-29 00:59 utc london", "00:59 London"), ("2026-03-29 01:00 utc london", "02:00 London"),
        ("2026-10-25 00:59 utc london", "01:59 London"), ("2026-10-25 01:00 utc london", "01:00 London"),
        ("2027-03-28 00:59 utc london", "00:59 London"), ("2027-03-28 01:00 utc london", "02:00 London"),
        ("2026-03-29 00:59 utc paris", "01:59 Paris"), ("2026-03-29 01:00 utc paris", "03:00 Paris"),
        ("2026-10-25 00:59 utc paris", "02:59 Paris"), ("2026-10-25 01:00 utc paris", "02:00 Paris"),
        ("2026-04-04 15:59 utc sydney", "02:59 Sydney"), ("2026-04-04 16:00 utc sydney", "02:00 Sydney"),
        ("2026-10-03 15:59 utc sydney", "01:59 Sydney"), ("2026-10-03 16:00 utc sydney", "03:00 Sydney"),
        ("2027-04-03 15:59 utc sydney", "02:59 Sydney"), ("2027-04-03 16:00 utc sydney", "02:00 Sydney"),
        ("2026-04-04 13:59 utc auckland", "02:59 Auckland"), ("2026-04-04 14:00 utc auckland", "02:00 Auckland"),
        ("2026-09-26 13:59 utc auckland", "01:59 Auckland"), ("2026-09-26 14:00 utc auckland", "03:00 Auckland"),
        ("2026-04-05 02:59 utc santiago", "23:59 Santiago"), ("2026-04-05 03:00 utc santiago", "23:00 Santiago"),
        ("2026-09-06 03:59 utc santiago", "23:59 Santiago"), ("2026-09-06 04:00 utc santiago", "01:00 Santiago"),
        ("2027-09-05 03:59 utc santiago", "23:59 Santiago"), ("2027-09-05 04:00 utc santiago", "01:00 Santiago"),
    ]

    @Test(arguments: dated + edges)
    func summerTimeOfTheDateAsked(_ input: String, _ there: String) throws {
        let text = try Tool079.run("zone", input)
        #expect(text.contains("= " + there), "\(text)")
    }

    @Test(arguments: [("pst", "04:00"), ("est", "07:00"), ("jst", "21:00"), ("cet", "13:00"), ("ist", "17:30"),
                      ("gmt", "12:00"), ("aest", "22:00")])
    func abbreviations(_ name: String, _ time: String) throws {
        let text = try Tool079.run("zone", "2026-01-15 12:00 utc \(name)")
        #expect(text.contains("= " + time), "\(text)")
    }

    @Test func ambiguousCSTSaysWhichItTook() throws {
        let english = try Tool079.run("zone", "2026-01-15 12:00 utc cst", language: .english)
        #expect(english.contains("= 06:00"), "\(english)")
        #expect(english.contains("Central") || english.contains("US") || english.contains("Chicago"), "\(english)")
        let chinese = try Tool079.run("zone", "2026-01-15 12:00 utc cst", language: .chinese)
        #expect(chinese.contains("= 20:00"), "\(chinese)")
        #expect(chinese.contains("中国") || chinese.contains("北京"), "\(chinese)")
    }

    static let cities: [(String, String, String)] = [
        ("beijing", "北京", "Asia/Shanghai"), ("shanghai", "上海", "Asia/Shanghai"), ("hong kong", "香港", "Asia/Hong_Kong"),
        ("taipei", "台北", "Asia/Taipei"), ("tokyo", "东京", "Asia/Tokyo"), ("seoul", "首尔", "Asia/Seoul"),
        ("singapore", "新加坡", "Asia/Singapore"), ("bangkok", "曼谷", "Asia/Bangkok"), ("delhi", "德里", "Asia/Kolkata"),
        ("mumbai", "孟买", "Asia/Kolkata"), ("dubai", "迪拜", "Asia/Dubai"), ("moscow", "莫斯科", "Europe/Moscow"),
        ("london", "伦敦", "Europe/London"), ("paris", "巴黎", "Europe/Paris"), ("berlin", "柏林", "Europe/Berlin"),
        ("new york", "纽约", "America/New_York"), ("chicago", "芝加哥", "America/Chicago"), ("denver", "丹佛", "America/Denver"),
        ("los angeles", "洛杉矶", "America/Los_Angeles"), ("san francisco", "旧金山", "America/Los_Angeles"),
        ("seattle", "西雅图", "America/Los_Angeles"), ("toronto", "多伦多", "America/Toronto"),
        ("vancouver", "温哥华", "America/Vancouver"), ("sydney", "悉尼", "Australia/Sydney"),
        ("melbourne", "墨尔本", "Australia/Melbourne"), ("auckland", "奥克兰", "Pacific/Auckland"),
        ("santiago", "圣地亚哥", "America/Santiago"),
    ]

    static func clock(_ zone: TimeZone, _ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    @Test(arguments: cities)
    func citiesByEitherName(_ english: String, _ chinese: String, _ identifier: String) throws {
        let there = try #require(TimeZone(identifier: identifier))
        let utc = try #require(TimeZone(identifier: "UTC"))
        for name in [english, chinese] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = utc
            let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))
            let text = try Tool079.run("zone", "2026-01-15 12:00 utc \(name)")
            #expect(text.contains("= " + Self.clock(there, date)), "\(name): \(text)")
        }
    }

    @Test func onePlaceIsFromLocalTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        var parts = calendar.dateComponents([.year, .month, .day], from: Date())
        parts.hour = 15
        let date = try #require(calendar.date(from: parts))
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        for (input, language, name) in [("3pm tokyo", Language.english, "Tokyo"), ("下午3点 东京", .chinese, "东京")] {
            let text = try Tool079.run("zone", input, language: language)
            #expect(text.hasPrefix("15:00 "), "\(text)")
            #expect(text.contains("= \(Self.clock(tokyo, date)) \(name)"), "\(text)")
        }
    }

    @Test(arguments: [("tokyo", Language.english, "Tokyo"), ("东京", .chinese, "东京")])
    func noTimeIsNowThere(_ input: String, _ language: Language, _ name: String) throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let before = Self.clock(tokyo, Date())
        let text = try Tool079.run("zone", input, language: language)
        let after = Self.clock(tokyo, Date())
        #expect(text.contains(name) && (text.contains(before) || text.contains(after)), "\(text)")
    }

    @Test(arguments: ["", "  ", "3pm atlantis beijing", "3pm beijing atlantis", "25:00 beijing la", "13pm beijing la",
                      "15:60 beijing la", "下午3点 北京 亚特兰蒂斯", "2026-02-30 15:00 beijing la", "atlantis"])
    func refuses(_ input: String) {
        Tool079.expectError("zone", input)
        Tool079.expectError("zone", input, language: .chinese)
    }
}
