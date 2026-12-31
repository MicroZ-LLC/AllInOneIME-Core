import Foundation
import Testing
@testable import AllInOneIMECore

enum InlineAnswerFestivals {
    typealias Answers = InlineAnswer082
    typealias Day = (year: Int, month: Int, day: Int, shownTheDayAfter: Int)

    static let mothers = Festival(chinese: "离母亲节还有", english: "days until Mother's Day")
    static let fathers = Festival(chinese: "离父亲节还有", english: "days until Father's Day")
    static let thanksgiving = Festival(chinese: "离感恩节还有", english: "days until Thanksgiving")

    struct Festival {
        let chinese: String
        let english: String

        func shows(_ days: Int?, _ now: Date, _ region: String, sourceLocation: SourceLocation = #_sourceLocation) {
            let setting = Answers.setting(now: now, region: region), told: Comment = "\(region.debugDescription) \(now)"
            #expect(Answers.answer(chinese, setting)?.text == days.map { " \($0) 天" }, told, sourceLocation: sourceLocation)
            #expect(Answers.answer(english, setting)?.text == days.map { " = \($0)" }, told, sourceLocation: sourceLocation)
        }

        func falls(on days: [Day], _ region: String, sourceLocation: SourceLocation = #_sourceLocation) {
            for day in days {
                shows(1, InlineAnswerFestivals.date(day, -1, 23), region, sourceLocation: sourceLocation)
                shows(nil, InlineAnswerFestivals.date(day, 0, 0), region, sourceLocation: sourceLocation)
                shows(nil, InlineAnswerFestivals.date(day, 0, 23), region, sourceLocation: sourceLocation)
                shows(day.shownTheDayAfter, InlineAnswerFestivals.date(day, 1, 0), region, sourceLocation: sourceLocation)
            }
        }

        func neverShows(_ region: String, sourceLocation: SourceLocation = #_sourceLocation) {
            for year in [2026, 2027, 2033] {
                for month in 1...12 {
                    shows(nil, InlineAnswer079.date(year, month, 15), region, sourceLocation: sourceLocation)
                }
            }
        }
    }

    static func date(_ day: Day, _ later: Int, _ hour: Int) -> Date {
        InlineAnswer079.date(day.year, day.month, day.day + later, hour)
    }
}

@Suite struct InlineAnswerFestivalNamesAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let simplified: [(String, Int)] = [
        ("清明", 97), ("清明节", 97), ("母亲节", 131), ("父亲节", 173), ("感恩节", 331),
    ]
    static let traditional: [(String, Int)] = [
        ("清明", 97), ("清明節", 97), ("母親節", 131), ("父親節", 173), ("感恩節", 331),
    ]

    @Test(arguments: simplified)
    func inSimplifiedCharacters(_ name: String, _ days: Int) {
        for words in ["离\(name)还有", "距离\(name)还有", "距\(name)还有", "今天离\(name)还有"] {
            for ui in ["en", "zh-Hans", "zh-Hant"] {
                Answers.expect(words, .countdown, " \(days) 天", Answers.knowingAll(ui: ui))
            }
        }
    }

    @Test(arguments: traditional)
    func inTraditionalCharacters(_ name: String, _ days: Int) {
        for words in ["離\(name)還有", "距離\(name)還有"] {
            for ui in ["en", "zh-Hans", "zh-Hant"] {
                Answers.expect(words, .countdown, " \(days) 天", Answers.knowingAll(region: "HK", ui: ui))
            }
        }
    }

    static let english: [(String, Int)] = [
        ("Mother's Day", 131), ("Mother\u{2019}s Day", 131), ("Father's Day", 173), ("Father\u{2019}s Day", 173),
        ("Thanksgiving", 331), ("Thanksgiving Day", 331),
    ]

    @Test(arguments: english)
    func inEnglish(_ name: String, _ days: Int) {
        for region in ["US", "CN"] {
            Answers.expect("days until \(name)", .countdown, " = \(days)", Answers.knowingAll(region: region))
            Answers.expect("How many days until \(name)", .countdown, " = \(days)", Answers.knowingAll(region: region))
        }
    }

    @Test(arguments: [
        "清明", "清明节", "离清明", "离清明节", "清明还有", "清明放假", "清明时节雨纷纷", "离清明还有一个月", "离清明节还有一个月", "離清明還有一個月",
        "母亲节", "离母亲节", "母亲节还有", "母亲节快乐", "离母亲节还有一个月", "離母親節還有一個月", "离母亲还有", "父亲节快乐", "离父亲节", "离父亲节还有一个月",
        "离父亲还有", "感恩节", "感恩节快乐", "离感恩节", "离感恩节还有一个月",
        "Mother's Day", "Happy Mother's Day", "until Mother's Day", "days until Mother's Day dinner", "days until Mother\u{2019}s Day dinner",
        "days until Father's Day lunch", "Happy Father's Day", "Thanksgiving", "until Thanksgiving", "Happy Thanksgiving",
        "days until Thanksgiving dinner", "days until Thanksgiving Day dinner", "3 days until Mother's Day", "a few days until Thanksgiving",
        "days until Qingming", "days until Qingming Festival",
    ])
    func nothingForOtherWords(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherText() {
        Answers.nothingInAnySetting("离清明还有", after: "97 天")
        Answers.nothingInAnySetting("离母亲节还有", after: "131 天")
        Answers.nothingInAnySetting("days until Mother's Day", after: " = 131")
        Answers.nothingInAnySetting("days until Thanksgiving", after: " = 331")
    }
}

@Suite struct InlineAnswerQingmingAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let days: [InlineAnswerFestivals.Day] = [
        (2026, 4, 5, 364), (2027, 4, 5, 364), (2028, 4, 4, 364), (2029, 4, 4, 365), (2030, 4, 5, 364), (2031, 4, 5, 364),
        (2032, 4, 4, 364), (2033, 4, 4, 365), (2034, 4, 5, 364), (2035, 4, 5, 364), (2036, 4, 4, 364), (2037, 4, 4, 365),
        (2038, 4, 5, 364), (2039, 4, 5, 364), (2040, 4, 4, 364), (2041, 4, 4, 364), (2042, 4, 4, 365), (2043, 4, 5, 364),
        (2044, 4, 4, 364), (2045, 4, 4, 364), (2046, 4, 4, 365), (2047, 4, 5, 364), (2048, 4, 4, 364), (2049, 4, 4, 364),
    ]

    static let daysAfter2050: [InlineAnswerFestivals.Day] = [
        (2050, 4, 4, 365), (2051, 4, 5, 364), (2052, 4, 4, 364), (2053, 4, 4, 364), (2054, 4, 4, 365), (2055, 4, 5, 364),
        (2056, 4, 4, 364), (2057, 4, 4, 364), (2058, 4, 4, 365), (2059, 4, 5, 364), (2060, 4, 4, 364), (2061, 4, 4, 364),
        (2062, 4, 4, 365), (2063, 4, 5, 364), (2064, 4, 4, 364), (2065, 4, 4, 364), (2066, 4, 4, 365), (2067, 4, 5, 364),
        (2068, 4, 4, 364), (2069, 4, 4, 364), (2070, 4, 4, 365), (2071, 4, 5, 364), (2072, 4, 4, 364), (2073, 4, 4, 364),
        (2074, 4, 4, 364), (2075, 4, 4, 365), (2076, 4, 4, 364), (2077, 4, 4, 364), (2078, 4, 4, 364), (2079, 4, 4, 365),
        (2080, 4, 4, 364), (2081, 4, 4, 364), (2082, 4, 4, 364), (2083, 4, 4, 365), (2084, 4, 4, 364), (2085, 4, 4, 364),
        (2086, 4, 4, 364), (2087, 4, 4, 365), (2088, 4, 4, 364), (2089, 4, 4, 364), (2090, 4, 4, 364), (2091, 4, 4, 365),
        (2092, 4, 4, 364), (2093, 4, 4, 364), (2094, 4, 4, 364), (2095, 4, 4, 365), (2096, 4, 4, 364), (2097, 4, 4, 364),
        (2098, 4, 4, 364),
    ]

    static func shown(_ day: InlineAnswerFestivals.Day, _ later: Int, _ hour: Int, _ region: String = "CN") -> String? {
        let now = InlineAnswerFestivals.date(day, later, hour)
        return Answers.answer("离清明还有", Answers.setting(now: now, region: region))?.text
    }

    @Test func theDayOfTheSolarTermEveryYear() { Self.falls(on: Self.days) }

    @Test func theDayOfTheSolarTermToTheEndOfTheCentury() { Self.falls(on: Self.daysAfter2050) }

    static func falls(on days: [InlineAnswerFestivals.Day]) {
        for day in days {
            let told: Comment = "\(day.year)"
            #expect(shown(day, -1, 23) == " 1 天", told)
            #expect(shown(day, 0, 0) == nil, told)
            #expect(shown(day, 0, 23) == nil, told)
            #expect(shown(day, 1, 0) == " \(day.shownTheDayAfter) 天", told)
        }
    }

    @Test(arguments: ["CN", "TW", "HK", "MO", "SG", "MY", "US", "GB", "DE", "LR", "tw", "", "ZZ"])
    func theSameEverywhere(_ region: String) {
        for day in [(2027, 4, 5, 364), (2028, 4, 4, 364), (2029, 4, 4, 365)] as [InlineAnswerFestivals.Day] {
            #expect(Self.shown(day, -1, 12, region) == " 1 天", "\(day.year)")
            #expect(Self.shown(day, 0, 12, region) == nil, "\(day.year)")
            #expect(Self.shown(day, 1, 12, region) == " \(day.shownTheDayAfter) 天", "\(day.year)")
        }
    }
}

@Suite struct InlineAnswerMothersDayAcceptanceTests {
    typealias Festivals = InlineAnswerFestivals

    static let secondSundayOfMay: [Festivals.Day] = [
        (2026, 5, 10, 363), (2027, 5, 9, 370), (2028, 5, 14, 363), (2029, 5, 13, 363), (2030, 5, 12, 363), (2031, 5, 11, 363),
        (2032, 5, 9, 363), (2033, 5, 8, 370), (2034, 5, 14, 363),
    ]
    static let firstSundayOfMay: [Festivals.Day] = [
        (2026, 5, 3, 363), (2027, 5, 2, 370), (2028, 5, 7, 363), (2029, 5, 6, 363), (2030, 5, 5, 363), (2031, 5, 4, 363),
        (2032, 5, 2, 363), (2033, 5, 1, 370), (2034, 5, 7, 363),
    ]
    static let lastSundayOfMay: [Festivals.Day] = [
        (2026, 5, 31, 363), (2027, 5, 30, 363), (2028, 5, 28, 363), (2029, 5, 27, 363), (2030, 5, 26, 363), (2031, 5, 25, 370),
        (2032, 5, 30, 363), (2033, 5, 29, 363), (2034, 5, 28, 363),
    ]
    static let secondSundayOfFebruary: [Festivals.Day] = [
        (2026, 2, 8, 370), (2027, 2, 14, 363), (2028, 2, 13, 363), (2029, 2, 11, 363), (2030, 2, 10, 363), (2031, 2, 9, 363),
        (2032, 2, 8, 370), (2033, 2, 13, 363), (2034, 2, 12, 363),
    ]
    static let tenthOfMay: [Festivals.Day] = [
        (2026, 5, 10, 364), (2027, 5, 10, 365), (2028, 5, 10, 364), (2029, 5, 10, 364), (2030, 5, 10, 364), (2031, 5, 10, 365),
        (2032, 5, 10, 364), (2033, 5, 10, 364), (2034, 5, 10, 364),
    ]

    @Test(arguments: ["US", "CN", "TW", "HK", "MO", "JP", "SG", "MY", "CA", "AU", "NZ", "DE", "IT"])
    func theSecondSundayOfMay(_ region: String) { Festivals.mothers.falls(on: Self.secondSundayOfMay, region) }

    @Test(arguments: ["ES", "PT"])
    func theFirstSundayOfMay(_ region: String) { Festivals.mothers.falls(on: Self.firstSundayOfMay, region) }

    @Test func theLastSundayOfMayInSweden() { Festivals.mothers.falls(on: Self.lastSundayOfMay, "SE") }

    @Test func theSecondSundayOfFebruaryInNorway() { Festivals.mothers.falls(on: Self.secondSundayOfFebruary, "NO") }

    @Test func theTenthOfMayInMexico() { Festivals.mothers.falls(on: Self.tenthOfMay, "MX") }

    @Test(arguments: ["GB", "IE", "FR", "gb", "fr", "", "ZZ"])
    func nothingWhereTheDayIsNotKnown(_ region: String) { Festivals.mothers.neverShows(region) }
}

@Suite struct InlineAnswerFathersDayAcceptanceTests {
    typealias Festivals = InlineAnswerFestivals

    static let thirdSundayOfJune: [Festivals.Day] = [
        (2026, 6, 21, 363), (2027, 6, 20, 363), (2028, 6, 18, 363), (2029, 6, 17, 363), (2030, 6, 16, 363), (2031, 6, 15, 370),
        (2032, 6, 20, 363), (2033, 6, 19, 363), (2034, 6, 18, 363),
    ]
    static let eighthOfAugust: [Festivals.Day] = [
        (2026, 8, 8, 364), (2027, 8, 8, 365), (2028, 8, 8, 364), (2029, 8, 8, 364), (2030, 8, 8, 364), (2031, 8, 8, 365),
        (2032, 8, 8, 364), (2033, 8, 8, 364), (2034, 8, 8, 364),
    ]
    static let firstSundayOfSeptember: [Festivals.Day] = [
        (2026, 9, 6, 363), (2027, 9, 5, 363), (2028, 9, 3, 363), (2029, 9, 2, 363), (2030, 9, 1, 370), (2031, 9, 7, 363),
        (2032, 9, 5, 363), (2033, 9, 4, 363), (2034, 9, 3, 363),
    ]
    static let secondSundayOfAugust: [Festivals.Day] = [
        (2026, 8, 9, 363), (2027, 8, 8, 370), (2028, 8, 13, 363), (2029, 8, 12, 363), (2030, 8, 11, 363), (2031, 8, 10, 363),
        (2032, 8, 8, 370), (2033, 8, 14, 363), (2034, 8, 13, 363),
    ]
    static let nineteenthOfMarch: [Festivals.Day] = [
        (2026, 3, 19, 364), (2027, 3, 19, 365), (2028, 3, 19, 364), (2029, 3, 19, 364), (2030, 3, 19, 364), (2031, 3, 19, 365),
        (2032, 3, 19, 364), (2033, 3, 19, 364), (2034, 3, 19, 364),
    ]

    @Test(arguments: ["US", "CN", "HK", "MO", "JP", "SG", "MY", "CA", "GB", "IE", "FR"])
    func theThirdSundayOfJune(_ region: String) { Festivals.fathers.falls(on: Self.thirdSundayOfJune, region) }

    @Test func theEighthOfAugustInTaiwan() { Festivals.fathers.falls(on: Self.eighthOfAugust, "TW") }

    @Test(arguments: ["AU", "NZ"])
    func theFirstSundayOfSeptember(_ region: String) { Festivals.fathers.falls(on: Self.firstSundayOfSeptember, region) }

    @Test func theSecondSundayOfAugustInBrazil() { Festivals.fathers.falls(on: Self.secondSundayOfAugust, "BR") }

    @Test(arguments: ["ES", "IT", "PT"])
    func theNineteenthOfMarch(_ region: String) { Festivals.fathers.falls(on: Self.nineteenthOfMarch, region) }

    @Test(arguments: ["DE", "de", "", "ZZ"])
    func nothingWhereTheDayIsNotKnown(_ region: String) { Festivals.fathers.neverShows(region) }
}

@Suite struct InlineAnswerThanksgivingAcceptanceTests {
    typealias Festivals = InlineAnswerFestivals

    static let fourthThursdayOfNovember: [Festivals.Day] = [
        (2026, 11, 26, 363), (2027, 11, 25, 363), (2028, 11, 23, 363), (2029, 11, 22, 370), (2030, 11, 28, 363), (2031, 11, 27, 363),
        (2032, 11, 25, 363), (2033, 11, 24, 363), (2034, 11, 23, 363),
    ]
    static let secondMondayOfOctober: [Festivals.Day] = [
        (2026, 10, 12, 363), (2027, 10, 11, 363), (2028, 10, 9, 363), (2029, 10, 8, 370), (2030, 10, 14, 363), (2031, 10, 13, 363),
        (2032, 10, 11, 363), (2033, 10, 10, 363), (2034, 10, 9, 363),
    ]

    @Test(arguments: ["US", "CN", "TW", "HK", "JP", "GB"])
    func theFourthThursdayOfNovember(_ region: String) {
        Festivals.thanksgiving.falls(on: Self.fourthThursdayOfNovember, region)
    }

    @Test func theSecondMondayOfOctoberInCanada() { Festivals.thanksgiving.falls(on: Self.secondMondayOfOctober, "CA") }

    @Test(arguments: ["LR", "lr"])
    func nothingInLiberia(_ region: String) { Festivals.thanksgiving.neverShows(region) }
}

@Suite struct InlineAnswerFestivalRegionAcceptanceTests {
    typealias Answers = InlineAnswer082
    typealias Festivals = InlineAnswerFestivals

    @Test func theRegionInAnyLetterCase() {
        for (region, days) in [("us", 131), ("Tw", 131), ("es", 124), ("Se", 152), ("no", 47), ("mx", 132)] {
            Festivals.mothers.shows(days, Answers.tuesday, region)
        }
        for (region, days) in [("us", 173), ("tw", 222), ("Tw", 222), ("au", 250), ("br", 222), ("it", 80)] {
            Festivals.fathers.shows(days, Answers.tuesday, region)
        }
        for (region, days) in [("us", 331), ("ca", 286), ("Ca", 286), ("cn", 331)] {
            Festivals.thanksgiving.shows(days, Answers.tuesday, region)
        }
    }

    @Test func theRegionAndNotTheInterfaceLanguageOrTheScript() {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            Answers.expect("離父親節還有", .countdown, " 222 天", Answers.knowingAll(region: "TW", ui: ui))
            Answers.expect("离父亲节还有", .countdown, " 222 天", Answers.knowingAll(region: "TW", ui: ui))
            Answers.expect("離父親節還有", .countdown, " 173 天", Answers.knowingAll(region: "CN", ui: ui))
            Answers.expect("離感恩節還有", .countdown, " 286 天", Answers.knowingAll(region: "CA", ui: ui))
        }
    }

    @Test func todayIsTheDayInTheMacsZone() {
        let now = InlineAnswer079.date(2026, 11, 26, 20, in: "UTC")
        let shanghai = Answers.setting(now: now, region: "US")
        let losAngeles = Answers.setting(now: now, zone: InlineAnswer079.losAngeles, region: "US")
        #expect(Answers.answer("days until Thanksgiving", shanghai)?.text == " = 363")
        #expect(Answers.answer("days until Thanksgiving", losAngeles) == nil)
    }
}
