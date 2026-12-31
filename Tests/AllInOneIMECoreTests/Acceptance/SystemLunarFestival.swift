import Foundation
import Testing
@testable import AllInOneIMECore

struct SystemLunarFestival: Sendable, CustomTestStringConvertible {
    let names: [String]
    let month: Int
    let day: Int
    var isTheDayBefore = false

    static let spring = SystemLunarFestival(names: ["春节"], month: 1, day: 1)
    static let eve = SystemLunarFestival(names: ["除夕"], month: 1, day: 1, isTheDayBefore: true)
    static let lanterns = SystemLunarFestival(names: ["元宵节", "元宵"], month: 1, day: 15)
    static let dragonBoat = SystemLunarFestival(names: ["端午节", "端午"], month: 5, day: 5)
    static let seventh = SystemLunarFestival(names: ["七夕节", "七夕"], month: 7, day: 7)
    static let midAutumn = SystemLunarFestival(names: ["中秋节", "中秋"], month: 8, day: 15)
    static let ninth = SystemLunarFestival(names: ["重阳节", "重阳"], month: 9, day: 9)
    static let all = [spring, eve, lanterns, dragonBoat, seventh, midAutumn, ninth]

    static let oneDay: TimeInterval = 86_400
    static let notFound = -1

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .chinese)
        if let china = TimeZone(identifier: InlineAnswer079.shanghai) { calendar.timeZone = china }
        return calendar
    }()

    var testDescription: String { names[0] }

    var daysFromTuesday: Int { days(from: 2026, 12, 29) }

    func days(from year: Int, _ month: Int, _ day: Int) -> Int {
        let today = InlineAnswer079.date(year, month, day)
        return (0...800).first { isOn(today + Double($0) * Self.oneDay) } ?? Self.notFound
    }

    func isOn(_ noonInChina: Date) -> Bool {
        let named = isTheDayBefore ? noonInChina + Self.oneDay : noonInChina
        return hasItsNumbers(named) && !isInALeapMonth(named)
    }

    func hasItsNumbers(_ noonInChina: Date) -> Bool {
        let read = Self.calendar.dateComponents([.month, .day], from: noonInChina)
        return read.month == month && read.day == day
    }

    private func isInALeapMonth(_ named: Date) -> Bool {
        let endOfTheMonthBefore = named - Double(day) * Self.oneDay
        return Self.calendar.component(.month, from: endOfTheMonthBefore) == month
    }

    static func shown(_ days: Int) -> String? { days == 0 ? nil : " \(days) 天" }
}
