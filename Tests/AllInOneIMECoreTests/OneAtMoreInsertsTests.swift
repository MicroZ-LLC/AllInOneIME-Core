import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct OneAtMoreInsertsTests {
    private func rows(_ text: String, chineseFirst: Bool = true, traditional: Bool = false, usage: CommandUsage = CommandUsage(),
                      glyphs: NamedGlyphs? = nil) -> [OneAtInsert] {
        OneAtInserts.rows(AtRecognises.query(text, chineseFirst: chineseFirst, traditional: traditional, usage: usage), glyphs: glyphs)
    }

    @Test(arguments: ["大写 1234.5", "大写1234.5", "1234.5 大写", "1234.5大写", "大寫 1234.5", "大写 ¥1,234.50"])
    func capitalsComeFirstWhenAskedFor(_ text: String) {
        var usage = CommandUsage()
        usage.record("insert:grouped", now: AtRecognises.now)
        #expect(rows(text, chineseFirst: false, usage: usage).map(\.text) == ["壹仟贰佰叁拾肆元伍角", "1,234.50"])
        #expect(rows(text, traditional: true).first?.text == "壹仟貳佰參拾肆元伍角")
    }

    @Test(arguments: ["大写", "大写字母", "大写 abc", "大写 1.2.3"])
    func nothingWithoutAnAmount(_ text: String) {
        #expect(rows(text).isEmpty)
    }

    @Test(arguments: [
        ("周二", "2026-12-22"), ("周五", "2026-12-25"), ("星期五", "2026-12-25"), ("礼拜五", "2026-12-25"), ("禮拜五", "2026-12-25"),
        ("週五", "2026-12-25"), ("周一", "2026-12-28"), ("周日", "2026-12-27"), ("星期天", "2026-12-27"), ("这周一", "2026-12-21"),
        ("本周五", "2026-12-25"), ("這週日", "2026-12-27"), ("下周五", "2027-01-01"), ("下週一", "2026-12-28"),
        ("下个星期天", "2027-01-03"), ("上周五", "2026-12-18"), ("上周天", "2026-12-20"), ("friday", "2026-12-25"),
        ("Fri", "2026-12-25"), ("next friday", "2027-01-01"), ("last fri", "2026-12-18"), ("this friday", "2026-12-25"),
        ("this monday", "2026-12-21"), ("next sun", "2027-01-03"), ("last sat", "2026-12-19"), ("sunday", "2026-12-27"),
    ])
    func aWeekday(_ text: String, _ day: String) {
        let rows = rows(text)
        #expect(rows.first?.text == day && rows.count == 4, "\(rows.map(\.text))")
        #expect(rows.allSatisfy { $0.kind == .date && $0.strong })
    }

    @Test(arguments: ["sat", "sun", "mon", "wed", "周", "下周", "周八", "next", "next week", "nextfriday", "周五开会", "black friday"])
    func notAWeekday(_ text: String) {
        #expect(rows(text).isEmpty)
    }

    @Test func aWeekdaysFormsFollowItsLanguage() {
        #expect(rows("friday").map(\.text).contains("Friday, December 25, 2026"))
        #expect(rows("周五", chineseFirst: false).map(\.text).contains("12月25日星期五"))
    }

    @Test func onASundayTheWeekIsTheOneThatEnds() {
        let sunday = AtRecognises.date(2026, 12, 27, hour: 23)
        func day(_ text: String) -> Date? { DateText.weekday(text, now: sunday, calendar: AtRecognises.calendar) }
        #expect(day("周日") == AtRecognises.date(2026, 12, 27) && day("本周一") == AtRecognises.date(2026, 12, 21))
        #expect(day("下周一") == AtRecognises.date(2026, 12, 28) && day("last sunday") == AtRecognises.date(2026, 12, 20))
    }

    @Test(arguments: ["笑", "哭", "爱", "愛", "心", "火", "花", "猫", "貓", "狗", "雨", "雪", "星", "赞", "讚", "酒", "茶", "车", "車"])
    func oneCharacterGivesAFewWeakRows(_ character: String) throws {
        NamedGlyphs.load()
        let rows = rows(character, glyphs: try #require(NamedGlyphs.loaded))
        #expect((1...4).contains(rows.count) && rows.allSatisfy { !$0.strong }, "\(rows.map(\.text))")
        #expect(rows.allSatisfy { $0.text.unicodeScalars.contains { $0.properties.isEmoji } })
    }
}
