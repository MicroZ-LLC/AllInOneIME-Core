import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswerLunarFestivalsAcceptanceTests {
    typealias Answers = InlineAnswer082
    typealias Festival = SystemLunarFestival

    static func answer(_ name: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12,
                       zone: String = InlineAnswer079.shanghai) -> String? {
        let now = InlineAnswer079.date(year, month, day, hour, in: zone)
        return Answers.answer("离\(name)还有", Answers.setting(now: now, zone: zone))?.text
    }

    @Test(arguments: Festival.all, [2026, 2027, 2028, 2029, 2031, 2033, 2034, 2044, 2050, 2051, 2052, 2071, 2098, 2120])
    func theSystemsDayEveryYear(_ festival: Festival, _ year: Int) {
        let days = festival.days(from: year, 1, 1), next = festival.days(from: year, 1, 2 + days)
        #expect(days > 0 && next > 300)
        for name in festival.names {
            let told: Comment = "\(name) \(year)"
            #expect(Self.answer(name, year, 1, 1) == Festival.shown(days), told)
            #expect(Self.answer(name, year, 1, days, 23) == " 1 天", told)
            #expect(Self.answer(name, year, 1, 1 + days, 0) == nil, told)
            #expect(Self.answer(name, year, 1, 1 + days, 23) == nil, told)
            #expect(Self.answer(name, year, 1, 2 + days, 0) == Festival.shown(next), told)
        }
    }

    static let seasons: [(String, [Int], [Int])] = [
        ("春节", [1, 20], [2, 22]), ("除夕", [1, 19], [2, 21]), ("元宵", [2, 3], [3, 8]), ("端午", [5, 26], [6, 27]),
        ("七夕", [7, 29], [8, 31]), ("中秋", [9, 6], [10, 9]), ("重阳", [9, 30], [11, 2]),
    ]

    @Test(arguments: seasons)
    func eachInItsSeason(_ name: String, _ from: [Int], _ to: [Int]) {
        for year in [2027, 2028, 2030, 2031, 2033, 2044, 2051, 2052, 2090] {
            let newYearsDay = InlineAnswer079.date(year, 1, 1)
            let first = InlineAnswer079.date(year, from[0], from[1]).timeIntervalSince(newYearsDay) / Festival.oneDay
            let last = InlineAnswer079.date(year, to[0], to[1]).timeIntervalSince(newYearsDay) / Festival.oneDay
            let inSeason = (Int(first)...Int(last)).map { " \($0) 天" }
            let shown = Self.answer(name, year, 1, 1)
            #expect(inSeason.contains { $0 == shown }, "\(name) \(year) gave \(shown.debugDescription)")
        }
    }

    static let monthsThatComeTwice: [(Festival, Int)] = [
        (.dragonBoat, 2028), (.dragonBoat, 2047), (.seventh, 2044), (.midAutumn, 2052), (.midAutumn, 2071),
    ]

    @Test(arguments: monthsThatComeTwice)
    func notAgainInTheLeapMonth(_ festival: Festival, _ year: Int) throws {
        let days = festival.days(from: year, 1, 1)
        let day = InlineAnswer079.date(year, 1, 1 + days)
        let again = try #require((29...30).first { festival.hasItsNumbers(day + Double($0) * Festival.oneDay) })
        for later in [1, again - 1, again, again + 1] {
            let next = festival.days(from: year, 1, 1 + days + later)
            #expect(next > 300)
            for name in festival.names {
                #expect(Self.answer(name, year, 1, 1 + days + later) == Festival.shown(next), "\(name) \(year), \(later) days after it")
            }
        }
    }

    @Test func theEveIsTheDayBeforeTheSpringFestival() {
        for year in [2027, 2028, 2031, 2033, 2034, 2051, 2060] {
            let days = Festival.spring.days(from: year, 1, 1)
            #expect(Self.answer("春节", year, 1, 1) == Festival.shown(days), "\(year)")
            #expect(Self.answer("除夕", year, 1, 1) == Festival.shown(days - 1), "\(year)")
            #expect(Self.answer("元宵节", year, 1, 1) == Festival.shown(days + 14), "\(year)")
        }
    }
}

@Suite struct InlineAnswerLunarFestivalsTimeZoneAcceptanceTests {
    typealias Answers = InlineAnswer082
    typealias Festival = SystemLunarFestival
    typealias Lunar = InlineAnswerLunarFestivalsAcceptanceTests

    static let zones = [
        "Pacific/Kiritimati", InlineAnswer079.shanghai, "Asia/Kolkata", "UTC", InlineAnswer079.newYork, InlineAnswer079.losAngeles,
        "Pacific/Pago_Pago",
    ]

    @Test(arguments: zones)
    func fromTheMacsTodayToChinasDate(_ zone: String) {
        for festival in Festival.all {
            for (year, month, day) in [(2026, 12, 29), (2028, 3, 1), (2051, 5, 20)] {
                let days = Festival.shown(festival.days(from: year, month, day))
                for hour in [0, 12, 23] {
                    #expect(Lunar.answer(festival.names[0], year, month, day, hour, zone: zone) == days,
                            "\(festival.names[0]) \(year)-\(month)-\(day) \(hour):00")
                }
            }
        }
    }

    @Test(arguments: zones)
    func nothingOnChinasDateWhereverTheMacIs(_ zone: String) {
        for festival in Festival.all {
            let days = festival.days(from: 2027, 1, 1), next = Festival.shown(festival.days(from: 2027, 1, 2 + days))
            let name = festival.names[0], told: Comment = "\(name)"
            #expect(Lunar.answer(name, 2027, 1, days, 23, zone: zone) == " 1 天", told)
            #expect(Lunar.answer(name, 2027, 1, 1 + days, 0, zone: zone) == nil, told)
            #expect(Lunar.answer(name, 2027, 1, 1 + days, 23, zone: zone) == nil, told)
            #expect(Lunar.answer(name, 2027, 1, 2 + days, 0, zone: zone) == next, told)
        }
    }

    @Test func theSameMomentOnTwoDates() {
        let now = InlineAnswer079.date(2026, 12, 29, 20, in: "UTC"), days = Festival.spring.daysFromTuesday
        let shanghai = Answers.setting(now: now), losAngeles = Answers.setting(now: now, zone: InlineAnswer079.losAngeles)
        #expect(Answers.answer("离春节还有", shanghai)?.text == Festival.shown(days - 1))
        #expect(Answers.answer("离春节还有", losAngeles)?.text == Festival.shown(days))
    }
}
