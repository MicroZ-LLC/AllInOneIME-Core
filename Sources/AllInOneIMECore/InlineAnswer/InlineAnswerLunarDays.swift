import Foundation

extension InlineAnswer {
    enum LunarDay: Sendable {
        case newYear, dragonBoat, sevens, midAutumn, doubleNinth

        private var lunar: (month: Int, day: Int) {
            switch self {
            case .newYear: (1, 1)
            case .dragonBoat: (5, 5)
            case .sevens: (7, 7)
            case .midAutumn: (8, 15)
            case .doubleNinth: (9, 9)
            }
        }

        private var earliest: (month: Int, day: Int) {
            switch self {
            case .newYear: (1, 18)
            case .dragonBoat: (5, 24)
            case .sevens: (7, 28)
            case .midAutumn: (9, 4)
            case .doubleNinth: (9, 28)
            }
        }

        private static let daysLookedAt = 0..<45

        func date(in year: Int) -> (month: Int, day: Int)? {
            let china = TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt
            var (gregorian, chinese) = (Calendar(identifier: .gregorian), Calendar(identifier: .chinese))
            (gregorian.timeZone, chinese.timeZone) = (china, china)
            let start = DateComponents(year: year, month: earliest.month, day: earliest.day, hour: 12)
            guard let first = gregorian.date(from: start) else { return nil }
            for days in Self.daysLookedAt {
                let date = first.addingTimeInterval(TimeInterval(days) * 86400)
                let read = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
                guard read.month == lunar.month, read.day == lunar.day, read.isLeapMonth != true else { continue }
                let found = gregorian.dateComponents([.month, .day], from: date)
                return found.month.flatMap { month in found.day.map { (month, $0) } }
            }
            return nil
        }
    }
}
