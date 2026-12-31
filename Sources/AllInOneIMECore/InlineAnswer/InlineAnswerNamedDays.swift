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
                return named.date(in: year)
                    .flatMap { Self.date(year, $0.month, $0.day, calendar) }
                    .flatMap { calendar.date(byAdding: .day, value: daysAfter, to: $0) }
            case let .weekday(weekday, nth, month):
                guard let first = Self.date(year, month, 1, calendar), let days = calendar.range(of: .day, in: .month, for: first)?.count
                else { return nil }
                let firstOne = 1 + (weekday.rawValue - calendar.component(.weekday, from: first) + 7) % 7
                let day = firstOne + 7 * (nth - 1)
                return Self.date(year, month, day > days ? day - 7 : day, calendar)
            case .qingming:
                guard (2000...2099).contains(year) else { return nil }
                return Self.date(year, 4, Int(Double(year - 2000) * 0.2422 + 4.81) - (year - 2000) / 4, calendar)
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

    static let daysHeldByRegion: [String: [String: NamedDay]] = [
        "国庆": [
            "CN": .on(month: 10, day: 1), "HK": .on(month: 10, day: 1), "MO": .on(month: 10, day: 1), "TW": .on(month: 10, day: 10),
        ],
        "劳动": [
            "CN": .on(month: 5, day: 1), "HK": .on(month: 5, day: 1), "MO": .on(month: 5, day: 1), "TW": .on(month: 5, day: 1),
            "SG": .on(month: 5, day: 1), "MY": .on(month: 5, day: 1),
            "US": .weekday(.monday, ofTheMonth: 1, month: 9), "CA": .weekday(.monday, ofTheMonth: 1, month: 9),
        ],
        "儿童": [
            "CN": .on(month: 6, day: 1), "MO": .on(month: 6, day: 1), "TW": .on(month: 4, day: 4), "HK": .on(month: 4, day: 4),
            "JP": .on(month: 5, day: 5), "KR": .on(month: 5, day: 5),
        ],
    ]

    static let englishDays: [String: NamedDay] = [
        "christmas": .on(month: 12, day: 25), "halloween": .on(month: 10, day: 31),
        "new year's day": .on(month: 1, day: 1), "new year’s day": .on(month: 1, day: 1),
        "valentine's day": .on(month: 2, day: 14), "valentine’s day": .on(month: 2, day: 14),
        "mother's day": .mothersDay, "mother’s day": .mothersDay, "father's day": .fathersDay, "father’s day": .fathersDay,
        "thanksgiving": .thanksgiving, "thanksgiving day": .thanksgiving,
    ]
}
