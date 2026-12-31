import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum InlineAnswerHolidays {
    typealias Answers = InlineAnswer082
    typealias Entry = CalendarHolidays.Entry

    static func day(_ title: String, _ year: Int, _ month: Int, _ day: Int, lasting days: Int = 1, in calendar: String = "one",
                    zone: String = InlineAnswer079.shanghai) -> Entry {
        Entry(calendar: calendar, title: title, from: InlineAnswer079.date(year, month, day, 0, in: zone),
              through: InlineAnswer079.date(year, month, day + days - 1, 23, 59, in: zone),
              timeZone: TimeZone(identifier: zone) ?? .gmt)
    }

    static func knowing(_ entries: [Entry], now: Date = Answers.tuesday, zone: String = InlineAnswer079.shanghai,
                        region: String = "CN", ui: String = "en") -> InlineAnswer.Setting {
        var setting = Answers.setting(now: now, zone: zone, region: region, ui: ui)
        setting.holidays = CalendarHolidays(entries)
        return setting
    }

    static func on(_ year: Int, _ month: Int, _ day: Int, _ entries: [Entry], at hour: Int = 12) -> InlineAnswer.Setting {
        knowing(entries, now: InlineAnswer079.date(year, month, day, hour))
    }

    static func chinese(_ name: String, _ days: Int?, _ setting: InlineAnswer.Setting, sourceLocation: SourceLocation = #_sourceLocation) {
        for words in ["离\(name)还有", "距离\(name)还有", "距\(name)还有"] {
            shown(words, days.map { " \($0) 天" }, setting, sourceLocation: sourceLocation)
        }
    }

    static func english(_ name: String, _ days: Int?, _ setting: InlineAnswer.Setting, sourceLocation: SourceLocation = #_sourceLocation) {
        shown("days until \(name)", days.map { " = \($0)" }, setting, sourceLocation: sourceLocation)
    }

    static func both(_ name: String, _ days: Int?, _ setting: InlineAnswer.Setting, sourceLocation: SourceLocation = #_sourceLocation) {
        chinese(name, days, setting, sourceLocation: sourceLocation)
        english(name, days, setting, sourceLocation: sourceLocation)
    }

    static func shown(_ before: String, _ text: String?, _ setting: InlineAnswer.Setting, sourceLocation: SourceLocation) {
        let answer = Answers.answer(before, setting), told: Comment = "\(before.debugDescription) \(setting.region) \(setting.now)"
        #expect(answer?.text == text, told, sourceLocation: sourceLocation)
        #expect(answer?.kind == text.map { _ in InlineAnswer.Kind.countdown }, told, sourceLocation: sourceLocation)
    }
}

@Suite struct InlineAnswerCalendarHolidayNamesAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    static var world: [Holidays.Entry] { [
        Holidays.day("元日", 2027, 1, 1, in: "jp"), Holidays.day("成人の日", 2027, 1, 11, in: "jp"),
        Holidays.day("海の日", 2027, 7, 19, in: "jp"), Holidays.day("Martin Luther King Jr. Day", 2027, 1, 18, in: "us"),
        Holidays.day("Juneteenth", 2027, 6, 19, in: "us"), Holidays.day("Boxing Day", 2027, 12, 26, in: "gb"),
        Holidays.day("Diwali", 2027, 10, 29, in: "in"), Holidays.day("Tag der Deutschen Einheit", 2027, 10, 3, in: "de"),
        Holidays.day("Fête nationale", 2027, 7, 14, in: "fr"), Holidays.day("和平紀念日", 2027, 2, 28, in: "tw"),
        Holidays.day("烈士纪念日", 2027, 9, 30, in: "cn"),
    ] }

    @Test(arguments: [
        ("元日", 3), ("成人の日", 13), ("海の日", 202), ("Martin Luther King Jr. Day", 20), ("Juneteenth", 172), ("Boxing Day", 362),
        ("Diwali", 304), ("Tag der Deutschen Einheit", 278), ("Fête nationale", 197), ("和平紀念日", 61), ("烈士纪念日", 275),
    ])
    func namesOnlyACalendarKnows(_ name: String, _ days: Int) {
        for (region, ui) in [("CN", "zh-Hans"), ("US", "en"), ("TW", "zh-Hant"), ("CN", "en")] {
            Holidays.both(name, days, Holidays.knowing(Self.world, region: region, ui: ui))
        }
        Holidays.both(name, nil, Holidays.Answers.setting())
    }

    @Test(arguments: ["Presidents' Day", "Presidents\u{2019} Day", "presidents' day", "PRESIDENTS\u{2019} DAY"])
    func inAnyLetterCaseAndWithEitherApostrophe(_ typed: String) {
        for title in ["Presidents' Day", "Presidents\u{2019} Day", "PRESIDENTS' DAY", "presidents\u{2019} day"] {
            Holidays.both(typed, 48, Holidays.knowing([Holidays.day(title, 2027, 2, 15)]))
        }
    }

    @Test func inALongerSentenceAndWithSpacesAroundTheName() {
        Holidays.Answers.expect("今天离元日还有", .countdown, " 3 天", Holidays.knowing(Self.world))
        Holidays.Answers.expect("How many days until Juneteenth", .countdown, " = 172", Holidays.knowing(Self.world))
        Holidays.both("Juneteenth", 172, Holidays.knowing([Holidays.day("  Juneteenth ", 2027, 6, 19)]))
        Holidays.chinese(" Juneteenth ", 172, Holidays.knowing([Holidays.day("Juneteenth", 2027, 6, 19)]))
    }

    @Test(arguments: [("和平纪念日", "和平紀念日"), ("烈士纪念日", "烈士紀念日"), ("开国纪念日", "開國紀念日")])
    func inSimplifiedAndTraditionalCharacters(_ simplified: String, _ traditional: String) {
        for title in [simplified, traditional] {
            let setting = Holidays.knowing([Holidays.day(title, 2027, 2, 28)])
            for typed in [simplified, traditional] {
                Holidays.both(typed, 61, setting)
                Holidays.Answers.expect("離\(typed)還有", .countdown, " 61 天", setting)
                Holidays.Answers.expect("距離\(typed)還有", .countdown, " 61 天", setting)
            }
        }
    }

    @Test(arguments: ["国庆", "国庆节", "国庆日", "國慶", "國慶節", "國慶日"])
    func withOrWithoutTheWordForADay(_ typed: String) {
        for title in ["国庆", "国庆节", "国庆日", "國慶", "國慶節", "國慶日"] {
            Holidays.both(typed, 285, Holidays.knowing([Holidays.day(title, 2027, 10, 10)]))
        }
    }

    @Test func aShortNameNeedsTheBuiltInListOrATitleOfItsOwn() {
        for title in ["母亲节", "劳动节", "植树节", "教师节", "独立日", "元日", "春日"] {
            let short = String(title.dropLast()), setting = Holidays.knowing([Holidays.day(title, 2027, 3, 12)])
            for typed in [title, short + "節", short + "日"] where short.count > 1 { Holidays.both(typed, 73, setting) }
            Holidays.both(title, 73, setting)
            Holidays.both(short, nil, setting)
            if short.count > 1 { Holidays.both(short, 73, Holidays.knowing([Holidays.day(short, 2027, 3, 12)])) }
        }
        for short in ["圣诞", "清明", "端午", "中秋", "元宵", "重阳"] {
            Holidays.both(short, 73, Holidays.knowing([Holidays.day(short + "节", 2027, 3, 12)]))
        }
    }

    @Test func anEnglishNameIsNotShortened() {
        let mayDay = Holidays.knowing([Holidays.day("May Day", 2027, 5, 1)])
        Holidays.both("May Day", 123, mayDay)
        for typed in ["May", "may"] { Holidays.english(typed, nil, mayDay) }
        let king = Holidays.knowing(Self.world)
        for typed in ["Martin Luther King Jr.", "Boxing", "Juneteenth Day"] { Holidays.both(typed, nil, king) }
    }

    @Test(arguments: [
        "3 days until Juneteenth", "a few days until Juneteenth", "until Juneteenth", "Juneteenth", "Happy Juneteenth",
        "days until Juneteenth dinner", "离元日", "元日还有", "元日快乐", "离元日还有一个月", "離元日還有一個月", "离还有", "离植树还有",
    ])
    func nothingForOtherWordsOrBeforeOtherText(_ before: String) {
        for (region, ui) in [("CN", "zh-Hans"), ("US", "en"), ("TW", "zh-Hant"), ("CN", "en")] {
            let answer = Holidays.Answers.answer(before, Holidays.knowing(Self.world, region: region, ui: ui))
            #expect(answer == nil, "\(before.debugDescription) gave \(answer?.text.debugDescription ?? "")")
        }
        for (typed, after) in [("离元日还有", "3 天"), ("days until Juneteenth", " = 172")] {
            #expect(Holidays.Answers.answer(typed, after: after, Holidays.knowing(Self.world)) == nil)
        }
    }
}

@Suite struct InlineAnswerCalendarHolidayBracketsAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    @Test(arguments: ["（休）", "(休)", " (休)", "（班）", "(班)", "（补休）"])
    func theBuiltInDayStillAnswers(_ brackets: String) {
        let setting = Holidays.knowing([
            Holidays.day("国庆节" + brackets, 2027, 9, 26), Holidays.day("元旦" + brackets, 2026, 12, 31, lasting: 4),
        ])
        for name in ["国庆", "国庆节", "國慶節"] { Holidays.chinese(name, 276, setting) }
        Holidays.chinese("元旦", 3, setting)
    }

    @Test func theDayObservedIsNotTheDay() {
        let observed = Holidays.day("Juneteenth (observed)", 2027, 6, 18), day = Holidays.day("Juneteenth", 2027, 6, 19)
        Holidays.both("Juneteenth", nil, Holidays.knowing([observed]))
        for days in [[observed, day], [day, observed]] { Holidays.both("Juneteenth", 172, Holidays.knowing(days)) }
        Holidays.both("Juneteenth (observed)", nil, Holidays.knowing([observed, day]))
        Holidays.english("Christmas", 361, Holidays.knowing([Holidays.day("Christmas (observed)", 2027, 12, 27)]))
    }

    @Test func theOneWithoutBracketsCounts() {
        let days = [Holidays.day("植树节（休）", 2027, 3, 10, lasting: 5), Holidays.day("植树节", 2027, 3, 12)]
        Holidays.both("植树节", 73, Holidays.knowing(days))
        for (day, left) in [(10, 2), (11, 1), (12, nil), (13, nil)] as [(Int, Int?)] {
            Holidays.both("植树节", left, Holidays.on(2027, 3, day, days))
        }
    }
}

@Suite struct InlineAnswerCalendarHolidayRunsAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    @Test func toTheFirstDayAndNothingUntilTheRunIsOver() {
        let together = [Holidays.day("春节", 2027, 2, 6, lasting: 3), Holidays.day("春节", 2028, 1, 26, lasting: 2)]
        let dates: [(Int, Int, Int)] = [(2027, 2, 8), (2027, 2, 6), (2027, 2, 7), (2028, 1, 27), (2028, 1, 26)]
        let separately = dates.map { Holidays.day("春节", $0.0, $0.1, $0.2) }
        for days in [separately, together] {
            Holidays.both("春节", 39, Holidays.knowing(days))
            Holidays.both("春节", 1, Holidays.on(2027, 2, 5, days, at: 23))
            for day in 6...8 {
                for hour in [0, 12, 23] { Holidays.both("春节", nil, Holidays.on(2027, 2, day, days, at: hour)) }
            }
            Holidays.both("春节", 351, Holidays.on(2027, 2, 9, days, at: 0))
        }
    }

    @Test func insideARunThatBeganLastYear() {
        let days = [Holidays.day("寒假", 2026, 12, 26, lasting: 10), Holidays.day("寒假", 2027, 12, 26, lasting: 10)]
        for (year, month, day) in [(2026, 12, 29), (2026, 12, 31), (2027, 1, 1), (2027, 1, 4)] {
            Holidays.both("寒假", nil, Holidays.on(year, month, day, days))
        }
        Holidays.both("寒假", 355, Holidays.on(2027, 1, 5, days))
    }

    @Test func theNearestOfSeveralInAYear() {
        let days = [(8, 30), (5, 3), (5, 31)].map { Holidays.day("Bank Holiday", 2027, $0.0, $0.1) }
        Holidays.both("Bank Holiday", 125, Holidays.knowing(days))
        for (month, day, left) in [(5, 3, nil), (5, 4, 27), (5, 31, nil), (6, 1, 90), (8, 30, nil), (8, 31, nil)] as [(Int, Int, Int?)] {
            Holidays.both("Bank Holiday", left, Holidays.on(2027, month, day, days))
        }
        Holidays.both("振替休日", 83, Holidays.knowing([Holidays.day("振替休日", 2028, 2, 14), Holidays.day("振替休日", 2027, 3, 22)]))
        let apart = [Holidays.day("振替休日", 2027, 5, 3), Holidays.day("振替休日", 2027, 5, 5)]
        for (day, left) in [(3, nil), (4, 1), (5, nil)] as [(Int, Int?)] {
            Holidays.both("振替休日", left, Holidays.on(2027, 5, day, apart))
        }
    }
}

@Suite struct InlineAnswerCalendarHolidayDisagreementAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    static func fathers(_ title: String) -> [Holidays.Entry] {
        [Holidays.day(title, 2027, 9, 5, in: "au"), Holidays.day(title, 2027, 6, 20, in: "us")]
    }

    static let regions: [(String, Int?)] = [
        ("US", 173), ("CN", 173), ("AU", 250), ("NZ", 250), ("BR", nil), ("TW", nil), ("DE", nil), ("", nil),
    ]

    @Test(arguments: regions)
    func theOneThatIsTheRegionsOwnWins(_ region: String, _ days: Int?) {
        Holidays.english("Father's Day", days, Holidays.knowing(Self.fathers("Father\u{2019}s Day"), region: region))
        Holidays.chinese("父亲节", days, Holidays.knowing(Self.fathers("父亲节"), region: region))
        Holidays.chinese("父亲节", days, Holidays.knowing(Self.fathers("父親節").reversed(), region: region))
    }

    @Test func theRegionsOwnWinsOverMoreCalendarsAndAnotherSpelling() {
        let national = [Holidays.day("國慶日", 2027, 10, 10, in: "tw"), Holidays.day("国庆节", 2027, 10, 1, in: "cn")]
        for name in ["国庆", "国庆节", "國慶日"] { Holidays.chinese(name, 276, Holidays.knowing(national)) }
        let days = Self.fathers("Father's Day") + [Holidays.day("Father's Day", 2027, 9, 5, in: "nz")]
        Holidays.english("Father's Day", 173, Holidays.knowing(days, region: "US"))
        Holidays.english("Father's Day", nil, Holidays.knowing(days, region: "BR"))
    }

    @Test func aNameWithNoBuiltInDayNeedsCalendarsThatAgree() {
        let first = Holidays.day("Heroes' Day", 2027, 6, 19, in: "a")
        Holidays.both("Heroes' Day", 172, Holidays.knowing([first, Holidays.day("heroes\u{2019} day", 2027, 6, 19, in: "b")]))
        Holidays.both("Heroes' Day", nil, Holidays.knowing([first, Holidays.day("Heroes' Day", 2027, 3, 12, in: "b")]))
    }

    @Test func theOnlyDateThereIsEvenWhereTheBuiltInDayDiffers() {
        let taiwan = [Holidays.day("國慶日", 2027, 10, 10, in: "tw"), Holidays.day("Juneteenth", 2027, 6, 19, in: "us")]
        Holidays.chinese("国庆", 285, Holidays.knowing(taiwan))
        Holidays.chinese("国庆", 9, Holidays.on(2027, 10, 1, taiwan))
        Holidays.chinese("国庆", nil, Holidays.on(2027, 10, 10, taiwan))
        for region in ["US", "DE", "BR"] {
            Holidays.english("Father's Day", 250, Holidays.knowing([Holidays.day("Father's Day", 2027, 9, 5, in: "au")], region: region))
        }
    }
}

@Suite struct InlineAnswerCalendarHolidayBuiltInAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    @Test func withNoTableAnEmptyOneOrOneWithoutTheName() {
        let others = Holidays.knowing([Holidays.day("Juneteenth", 2027, 6, 19)])
        for setting in [Holidays.Answers.setting(), Holidays.knowing([]), others] {
            for (name, days) in [("国庆", 276), ("圣诞节", 361), ("元旦", 3), ("父亲节", 173)] { Holidays.chinese(name, days, setting) }
            for (name, days) in [("Christmas", 361), ("Thanksgiving", 331)] { Holidays.english(name, days, setting) }
            Holidays.both("元日", nil, setting)
        }
    }

    @Test func afterTheLastDateInTheCalendarAndForADateInNumbers() {
        Holidays.chinese("国庆", 356, Holidays.on(2027, 10, 11, [Holidays.day("國慶日", 2027, 10, 10)], at: 0))
        Holidays.both("Juneteenth", nil, Holidays.on(2027, 6, 20, [Holidays.day("Juneteenth", 2027, 6, 19)]))
        let setting = Holidays.knowing([Holidays.day("儿童节", 2027, 6, 2), Holidays.day("元日", 2027, 1, 1)])
        for (date, days) in [("6月1日", 154), ("12月30日", 1), ("12月29日", nil)] as [(String, Int?)] { Holidays.chinese(date, days, setting) }
        Holidays.Answers.expect("離6月1日還有", .countdown, " 154 天", setting)
    }
}

@Suite struct InlineAnswerCalendarHolidayTodayAcceptanceTests {
    typealias Holidays = InlineAnswerHolidays

    static let zones = ["Pacific/Kiritimati", "Asia/Tokyo", "UTC", InlineAnswer079.newYork, InlineAnswer079.losAngeles, "Pacific/Pago_Pago"]

    @Test func fromMidnightToMidnightAcrossTheYearAndOverALeapDay() {
        let days = [Holidays.day("元日", 2027, 1, 1), Holidays.day("元日", 2028, 1, 1)]
        for (now, left) in [
            (InlineAnswer079.date(2026, 12, 30, 23, 59), 2), (InlineAnswer079.date(2026, 12, 31, 0), 1),
            (InlineAnswer079.date(2026, 12, 31, 23, 59), 1), (InlineAnswer079.date(2027, 1, 1, 0), nil),
            (InlineAnswer079.date(2027, 1, 1, 23, 59), nil), (InlineAnswer079.date(2027, 1, 2, 0), 364),
        ] as [(Date, Int?)] {
            Holidays.both("元日", left, Holidays.knowing(days, now: now))
        }
        Holidays.both("Juneteenth", 173, Holidays.on(2027, 12, 29, [Holidays.day("Juneteenth", 2028, 6, 19)]))
    }

    @Test(arguments: zones, zones)
    func theHolidaysDateInItsZoneFromTheMacsToday(_ holidays: String, _ mac: String) {
        let days = [Holidays.day("Juneteenth", 2027, 6, 19, zone: holidays)]
        for (month, day, hour, left) in [(1, 1, 0, 169), (1, 1, 23, 169), (6, 18, 23, 1), (6, 19, 0, nil), (6, 19, 23, nil)]
            as [(Int, Int, Int, Int?)] {
            let now = InlineAnswer079.date(2027, month, day, hour, in: mac)
            Holidays.both("Juneteenth", left, Holidays.knowing(days, now: now, zone: mac))
        }
    }

    @Test func theSameMomentOnTwoDates() {
        let now = InlineAnswer079.date(2026, 12, 29, 20, in: "UTC"), days = [Holidays.day("成人の日", 2027, 1, 11)]
        Holidays.both("成人の日", 12, Holidays.knowing(days, now: now))
        Holidays.both("成人の日", 13, Holidays.knowing(days, now: now, zone: InlineAnswer079.losAngeles))
    }
}

@Suite struct HolidayCalendarTicksAcceptanceTests {
    static let named = [
        "Holidays", "US Holidays", "united states holidays", "Holidays in Canada", "中国大陆节假日", "节假日", "中國節假日", "日本の祝日",
        "대한민국 공휴일", "Deutsche Feiertage", "Jours fériés en France", "Días festivos en España", "Feriados do Brasil", "Festività italiane",
        "Праздники России", "Nederlandse feestdagen",
    ]
    static let others = ["Birthdays", "Work", "F1 2027", "Moon Phases", "生日", "课程表", "Football fixtures", ""]

    @Test func aCalendarNamedForHolidaysIsTickedByItself() {
        var config = Config.default
        config.calendarHolidays = true
        for (titles, ticked) in [(Self.named, true), (Self.others, false)] {
            for title in titles {
                let calendar = HolidayCalendar(id: "id", title: title)
                #expect(calendar.isNamedForHolidays == ticked, "\(title)")
                #expect(config.readsHolidays(from: calendar) == ticked, "\(title)")
            }
        }
    }

    @Test func theUsersOwnTickWinsBothWaysWhateverTheCalendarIsCalled() {
        var config = Config.default
        config.calendarHolidays = true
        config.holidayCalendars = ["off": false, "on": true]
        for title in ["US Holidays", "节假日", "Moon Phases"] {
            #expect(!config.readsHolidays(from: HolidayCalendar(id: "off", title: title)), "\(title)")
            #expect(config.readsHolidays(from: HolidayCalendar(id: "on", title: title)), "\(title)")
        }
        #expect(config.readsHolidays(from: HolidayCalendar(id: "another", title: "US Holidays")))
        #expect(!config.readsHolidays(from: HolidayCalendar(id: "another", title: "Moon Phases")))
    }

    @Test func noneWhenTheSwitchIsOffAsItIsAtFirst() throws {
        let fresh = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        #expect(!Config.default.calendarHolidays && !fresh.calendarHolidays && fresh.holidayCalendars.isEmpty)
        var config = Config.default
        config.holidayCalendars = ["on": true]
        #expect(!config.readsHolidays(from: HolidayCalendar(id: "on", title: "US Holidays")))
        #expect(!config.readsHolidays(from: HolidayCalendar(id: "another", title: "US Holidays")))
    }

    @Test func keptInTheSettingsOfThisMacOnly() throws {
        let json = #"{"calendarHolidays": true, "holidayCalendars": {"a": true, "b": false}}"#
        let config = try JSONDecoder().decode(Config.self, from: Data(json.utf8))
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
        for read in [config, again] { #expect(read.calendarHolidays && read.holidayCalendars == ["a": true, "b": false]) }
        for key in ["calendarHolidays", "holidayCalendars"] {
            #expect(ICloudSync.neverSynced.contains(key) && ICloudSync.category(of: key) == nil, "\(key)")
        }
    }
}

@Suite(.serialized)
struct InlineAnswerCalendarHolidaySessionAcceptanceTests {
    typealias Session = InlineAnswer082Session

    static func inFortyDays() -> CalendarHolidays {
        let zone = TimeZone(identifier: InlineAnswer079.shanghai) ?? .gmt
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = calendar.startOfDay(for: Date()) + 40 * 86_400
        return CalendarHolidays(["振替休日", "Juneteenth"].map {
            InlineAnswerHolidays.Entry(calendar: "one", title: $0, from: day, through: day, timeZone: zone)
        })
    }

    static func rig(autocomplete: Bool = true, _ holidays: @escaping () -> CalendarHolidays?) -> Session.Rig {
        let settings = Session.Settings()
        settings.config.calendarHolidays = true
        settings.config.autocomplete = autocomplete
        return Session.rig(settings) { $0.calendarHolidays = holidays }
    }

    @Test func theAnswerShowsAndTabAddsIt() async {
        await withInterfaceLanguage("en") {
            for (typed, ghost) in [("离振替休日还有", " 40 天"), ("days until Juneteenth", " = 40")] {
                let r = Self.rig(Self.inFortyDays)
                Session.shows(r, typed, ghost)
                Session.takes(r, leaving: typed + ghost)
            }
        }
    }

    @Test func nothingWithNoTableOrWithAutocompleteOff() async {
        await withInterfaceLanguage("en") {
            for typed in ["离振替休日还有", "days until Juneteenth"] {
                Session.shows(Self.rig { nil }, typed, nil)
                Session.shows(Self.rig(autocomplete: false, Self.inFortyDays), typed, nil)
            }
        }
    }
}
