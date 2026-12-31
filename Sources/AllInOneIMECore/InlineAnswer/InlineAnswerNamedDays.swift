import Foundation

extension InlineAnswer {
    enum NamedDay: Sendable {
        case on(month: Int, day: Int)
        case lunar(LunarDay, daysAfter: Int)
        case weekday(Weekday, ofTheMonth: Int, month: Int)
        case qingming
        case mothersDay, fathersDay, thanksgiving

        func observed(in region: String) -> NamedDay? {
            switch self {
            case .on, .lunar, .weekday, .qingming: self
            case .mothersDay: InlineAnswer.mothersDays[region.uppercased()]
            case .fathersDay: InlineAnswer.fathersDays[region.uppercased()]
            case .thanksgiving: InlineAnswer.thanksgiving(in: region.uppercased())
            }
        }

        func date(in year: Int, _ calendar: Calendar) -> Date? {
            switch self {
            case let .on(month, day): return Self.date(year, month, day, calendar)
            case let .lunar(named, daysAfter):
                guard let days = lunarDays[year] else { return nil }
                let written = days[named.rawValue]
                return Self.date(year, written / 100, written % 100, calendar)
                    .flatMap { calendar.date(byAdding: .day, value: daysAfter, to: $0) }
            case let .weekday(weekday, nth, month):
                guard let first = Self.date(year, month, 1, calendar), let days = calendar.range(of: .day, in: .month, for: first)?.count
                else { return nil }
                let firstOne = 1 + (weekday.rawValue - calendar.component(.weekday, from: first) + 7) % 7
                let day = firstOne + 7 * (nth - 1)
                return Self.date(year, month, day > days ? day - 7 : day, calendar)
            case .qingming:
                guard lunarDays[year] != nil else { return nil }
                return Self.date(year, 4, yearsWithQingmingOnThe5th.contains(year) ? 5 : 4, calendar)
            case .mothersDay, .fathersDay, .thanksgiving: return nil
            }
        }

        private static func date(_ year: Int, _ month: Int, _ day: Int, _ calendar: Calendar) -> Date? {
            guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
            let read = calendar.dateComponents([.month, .day], from: date)
            return read.month == month && read.day == day ? date : nil
        }
    }

    enum Weekday: Int, Sendable { case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday }

    enum LunarDay: Int, Sendable { case newYear, dragonBoat, sevens, midAutumn, doubleNinth }

    static let chineseDays: [String: NamedDay] = [
        "元旦": .on(month: 1, day: 1), "情人节": .on(month: 2, day: 14), "情人節": .on(month: 2, day: 14),
        "劳动节": .on(month: 5, day: 1), "勞動節": .on(month: 5, day: 1), "五一": .on(month: 5, day: 1), "五一节": .on(month: 5, day: 1),
        "儿童节": .on(month: 6, day: 1), "兒童節": .on(month: 6, day: 1),
        "国庆": .on(month: 10, day: 1), "國慶": .on(month: 10, day: 1), "国庆节": .on(month: 10, day: 1), "國慶節": .on(month: 10, day: 1),
        "十一": .on(month: 10, day: 1), "平安夜": .on(month: 12, day: 24),
        "圣诞": .on(month: 12, day: 25), "聖誕": .on(month: 12, day: 25), "圣诞节": .on(month: 12, day: 25), "聖誕節": .on(month: 12, day: 25),
        "年底": .on(month: 12, day: 31),
        "春节": .lunar(.newYear, daysAfter: 0), "春節": .lunar(.newYear, daysAfter: 0), "除夕": .lunar(.newYear, daysAfter: -1),
        "元宵": .lunar(.newYear, daysAfter: 14), "元宵节": .lunar(.newYear, daysAfter: 14), "元宵節": .lunar(.newYear, daysAfter: 14),
        "端午": .lunar(.dragonBoat, daysAfter: 0), "端午节": .lunar(.dragonBoat, daysAfter: 0), "端午節": .lunar(.dragonBoat, daysAfter: 0),
        "七夕": .lunar(.sevens, daysAfter: 0), "七夕节": .lunar(.sevens, daysAfter: 0), "七夕節": .lunar(.sevens, daysAfter: 0),
        "中秋": .lunar(.midAutumn, daysAfter: 0), "中秋节": .lunar(.midAutumn, daysAfter: 0), "中秋節": .lunar(.midAutumn, daysAfter: 0),
        "重阳": .lunar(.doubleNinth, daysAfter: 0), "重陽": .lunar(.doubleNinth, daysAfter: 0),
        "重阳节": .lunar(.doubleNinth, daysAfter: 0), "重陽節": .lunar(.doubleNinth, daysAfter: 0),
        "清明": .qingming, "清明节": .qingming, "清明節": .qingming, "母亲节": .mothersDay, "母親節": .mothersDay,
        "父亲节": .fathersDay, "父親節": .fathersDay, "感恩节": .thanksgiving, "感恩節": .thanksgiving,
    ]

    static let englishDays: [String: NamedDay] = [
        "christmas": .on(month: 12, day: 25), "halloween": .on(month: 10, day: 31),
        "new year's day": .on(month: 1, day: 1), "new year’s day": .on(month: 1, day: 1),
        "valentine's day": .on(month: 2, day: 14), "valentine’s day": .on(month: 2, day: 14),
        "mother's day": .mothersDay, "mother’s day": .mothersDay, "father's day": .fathersDay, "father’s day": .fathersDay,
        "thanksgiving": .thanksgiving, "thanksgiving day": .thanksgiving,
    ]

    static let lunarDays: [Int: [Int]] = [
        2026: [217, 619, 819, 925, 1018],
        2027: [206, 609, 808, 915, 1008],
        2028: [126, 528, 826, 1003, 1026],
        2029: [213, 616, 816, 922, 1016],
        2030: [203, 605, 805, 912, 1005],
        2031: [123, 624, 824, 1001, 1024],
        2032: [211, 612, 812, 919, 1012],
        2033: [131, 601, 801, 908, 1001],
        2034: [219, 620, 820, 927, 1020],
        2035: [208, 610, 810, 916, 1009],
        2036: [128, 530, 828, 1004, 1027],
        2037: [215, 618, 817, 924, 1017],
        2038: [204, 607, 807, 913, 1007],
        2039: [124, 527, 826, 1002, 1026],
        2040: [212, 614, 814, 920, 1014],
        2041: [201, 603, 803, 910, 1003],
        2042: [122, 622, 822, 928, 1022],
        2043: [210, 611, 811, 917, 1011],
        2044: [130, 531, 731, 1005, 1029],
        2045: [217, 619, 819, 925, 1018],
        2046: [206, 608, 808, 915, 1008],
        2047: [126, 529, 827, 1004, 1027],
        2048: [214, 615, 816, 922, 1016],
        2049: [202, 604, 805, 911, 1005],
        2050: [123, 623, 823, 930, 1024],
    ]
}
