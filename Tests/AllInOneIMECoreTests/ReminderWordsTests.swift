import Foundation
import Testing
@testable import AllInOneIMECore

struct ReminderWordsTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return calendar
    }()
    static let now = Date(timeIntervalSince1970: 1_766_374_200)

    static func read(_ text: String) -> ReminderDraft { ReminderParser(calendar: calendar) { _ in [] }.parse(text, now: now) }

    @Test(arguments: [("下午3点一定交报告", "一定交报告"), ("下午三点一起开会", "一起开会"), ("下午3点一直等", "一直等")])
    func aWordAfterTheHourIsNotItsMinutes(_ text: String, _ title: String) {
        let draft = Self.read(text)
        #expect(draft.due?.hour == 15 && draft.due?.minute == 0 && draft.title == title)
    }

    @Test(arguments: [
        ("下午三点一刻开会", 15), ("下午三点二十开会", 20), ("下午三点二十一分开会", 21), ("下午三点二十一起开会", 20), ("早上八点三十起床", 30),
        ("早上八点十一起床", 11), ("下午三点二十下班", 20), ("下午三点四十直接走", 40), ("下午三点零五定好", 5), ("下午五点三十下班", 30), ("下午三点十五下课", 15), ("早上七点二十五起飞", 25), ("下午三点十一下班", 11),
    ])
    func minutesAreStillRead(_ text: String, _ minute: Int) { #expect(Self.read(text).due?.minute == minute) }

    @Test func whatFollowsTheMinutesIsTheTitle() {
        #expect(Self.read("早上八点三十起床").title == "起床" && Self.read("下午五点三十下班").title == "下班")
    }

    @Test func aGlanceIsNotNextWeek() {
        let this = Self.read("周三开会").due, next = Self.read("下周三开会").due
        #expect(this != next && Self.read("看一下周三开会").due == this)
        #expect(Self.read("看一下下周三开会").due == next && Self.read("看一下下周开会").due == Self.read("下周开会").due)
    }
}
