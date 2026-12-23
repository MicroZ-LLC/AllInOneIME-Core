import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private func rows(_ text: String, now: Date = AtRecognises.now, chineseFirst: Bool = true,
                  traditional: Bool = false, glyphs: NamedGlyphs? = nil) -> [OneAtInsert] {
    var query = AtRecognises.query(text, chineseFirst: chineseFirst, traditional: traditional)
    query.now = now
    return OneAtInserts.rows(query, glyphs: glyphs)
}

@Suite("On screen 0.7.9 B1: capitals by the word")
struct OnScreen079CapitalsAcceptanceTests {
    @Test(arguments: ["大写 1234.5", "大写1234.5", "1234.5 大写"], [true, false])
    func capitalsThenGrouped(_ text: String, _ chineseFirst: Bool) {
        let found = rows(text, chineseFirst: chineseFirst)
        #expect(found.map(\.text) == ["壹仟贰佰叁拾肆元伍角", "1,234.50"])
        #expect(found.map(\.kind) == [.capitals, .grouped] && found.allSatisfy(\.strong))
    }

    @Test(arguments: ["大寫 1234.5", "大寫1234.5", "1234.5 大寫"])
    func inTraditional(_ text: String) {
        #expect(rows(text, traditional: true).map(\.text) == ["壹仟貳佰參拾肆元伍角", "1,234.50"])
    }

    @Test(arguments: ["大写", "大寫", "大写 abc", "帮我把1234.5大写一下", "大写字母 1234.5"])
    func otherTextsHaveNoCapitals(_ text: String) {
        #expect(!rows(text).contains { $0.kind == .capitals })
    }
}

struct OnScreen079Weekday: Sendable, CustomTestStringConvertible {
    var text: String
    var year: Int
    var month: Int
    var day: Int

    var testDescription: String { "\(text) is \(year)-\(month)-\(day)" }

    init(_ text: String, _ month: Int, _ day: Int, year: Int = 2026) {
        (self.text, self.year, self.month, self.day) = (text, year, month, day)
    }
}

@Suite("On screen 0.7.9 B2: weekdays")
struct OnScreen079WeekdayAcceptanceTests {
    typealias Day = OnScreen079Weekday

    static let tuesday = AtRecognises.date(2026, 12, 22, hour: 10)
    static let sunday = AtRecognises.date(2026, 12, 27, hour: 10)

    static let chinese = [
        Day("周一", 12, 28), Day("周二", 12, 22), Day("周三", 12, 23), Day("周四", 12, 24), Day("周五", 12, 25),
        Day("周六", 12, 26), Day("周日", 12, 27), Day("周天", 12, 27), Day("星期一", 12, 28), Day("星期二", 12, 22),
        Day("星期五", 12, 25), Day("星期日", 12, 27), Day("星期天", 12, 27), Day("礼拜五", 12, 25), Day("礼拜日", 12, 27),
        Day("礼拜天", 12, 27), Day("这周一", 12, 21), Day("这周五", 12, 25), Day("本周一", 12, 21), Day("本周日", 12, 27),
        Day("下周一", 12, 28), Day("下周二", 12, 29), Day("下周五", 1, 1, year: 2027), Day("下周日", 1, 3, year: 2027),
        Day("上周一", 12, 14), Day("上周五", 12, 18), Day("上周日", 12, 20), Day("下星期五", 1, 1, year: 2027),
        Day("上礼拜五", 12, 18),
    ]

    static let traditional = [
        Day("週五", 12, 25), Day("週日", 12, 27), Day("星期五", 12, 25), Day("禮拜五", 12, 25), Day("禮拜天", 12, 27),
        Day("這週五", 12, 25), Day("本週一", 12, 21), Day("下週五", 1, 1, year: 2027), Day("上週五", 12, 18),
    ]

    static let english = [
        Day("monday", 12, 28), Day("tuesday", 12, 22), Day("wednesday", 12, 23), Day("thursday", 12, 24),
        Day("friday", 12, 25), Day("saturday", 12, 26), Day("sunday", 12, 27), Day("Friday", 12, 25), Day("tue", 12, 22),
        Day("thu", 12, 24), Day("fri", 12, 25), Day("this monday", 12, 21), Day("this friday", 12, 25),
        Day("this sun", 12, 27), Day("next friday", 1, 1, year: 2027), Day("Next Friday", 1, 1, year: 2027),
        Day("next mon", 12, 28), Day("next wed", 12, 30), Day("next sat", 1, 2, year: 2027),
        Day("next sun", 1, 3, year: 2027), Day("last fri", 12, 18), Day("last friday", 12, 18), Day("last mon", 12, 14),
        Day("last wed", 12, 16), Day("last sat", 12, 19), Day("this wed", 12, 23),
    ]

    static let onSunday = [
        Day("周日", 12, 27), Day("周一", 12, 28), Day("周六", 1, 2, year: 2027), Day("本周一", 12, 21),
        Day("下周一", 12, 28), Day("上周日", 12, 20), Day("sunday", 12, 27), Day("monday", 12, 28), Day("this monday", 12, 21),
        Day("next monday", 12, 28), Day("last sunday", 12, 20),
    ]

    private func expect(_ day: Day, now: Date, chinese: Bool, traditional: Bool = false) {
        let found = rows(day.text, now: now, chineseFirst: !chinese, traditional: traditional)
        let forms = DateText.forms(AtRecognises.date(day.year, day.month, day.day), chinese: chinese,
                                   calendar: AtRecognises.calendar)
        #expect(found.map(\.text) == forms.filter { $0 != day.text })
        #expect(found.allSatisfy { $0.kind == .date && $0.strong })
    }

    @Test(arguments: chinese)
    func inChinese(_ day: Day) { expect(day, now: Self.tuesday, chinese: true) }

    @Test(arguments: traditional)
    func inTraditionalChinese(_ day: Day) { expect(day, now: Self.tuesday, chinese: true, traditional: true) }

    @Test(arguments: english)
    func inEnglish(_ day: Day) { expect(day, now: Self.tuesday, chinese: false) }

    @Test(arguments: onSunday)
    func theWeekStartsOnMonday(_ day: Day) {
        expect(day, now: Self.sunday, chinese: day.text.first?.isASCII == false)
    }

    @Test(arguments: ["sat", "sun", "mon", "wed", "Sun", "周", "周末", "周八", "下周", "周五开会", "下周五下午开会", "fridays",
                      "next friday at 3", "see you friday", "next"])
    func isNoDay(_ text: String) {
        #expect(!rows(text).contains { $0.kind == .date })
    }
}

struct OnScreen079Character: Sendable, CustomTestStringConvertible {
    var text: String
    var known: [String]

    var testDescription: String { text }

    init(_ text: String, _ known: String) {
        (self.text, self.known) = (text, known.split(separator: " ").map(String.init))
    }
}

@Suite("On screen 0.7.9 B3: one character, a few emoji")
struct OnScreen079EmojiAcceptanceTests {
    typealias One = OnScreen079Character

    static let characters = [
        One("笑", "😀 😃 😄 😁 😆 😂 🤣 😊 🙂"), One("哭", "😭 😢 🥲 😿"), One("爱", "❤️ 🥰 😍 💕 😘"),
        One("愛", "❤️ 🥰 😍 💕 😘"), One("心", "❤️ 💕 💖 💗 🩷"), One("火", "🔥"), One("花", "🌸 🌹 🌷 💐 🌺 🌻 🌼"),
        One("猫", "🐱 🐈"), One("貓", "🐱 🐈"), One("狗", "🐶 🐕"), One("雨", "🌧️ ☔ 🌦️ ☂️"),
        One("雪", "❄️ ⛄ 🌨️ ☃️"), One("星", "⭐ 🌟 ✨ 🌠"), One("赞", "👍"), One("讚", "👍"), One("酒", "🍺 🍷 🍻 🥂 🍶 🥃"),
        One("茶", "🍵 🫖 🧋"), One("车", "🚗 🚙 🚘"), One("車", "🚗 🚙 🚘"),
    ]

    @Test(arguments: characters)
    func upToFourWeakRows(_ one: One) throws {
        NamedGlyphs.load()
        let glyphs = try #require(NamedGlyphs.loaded)
        let found = rows(one.text, glyphs: glyphs)
        #expect((1...4).contains(found.count), "\(found.map(\.text))")
        #expect(found.allSatisfy { !$0.strong }, "\(found.map(\.text))")
        #expect(found.allSatisfy { if case .glyph = $0.kind { true } else { false } })
        #expect(found.contains { one.known.contains($0.text) }, "\(found.map(\.text))")
    }
}

@Suite("On screen 0.7.9 B: in the @ list", .serialized)
struct OnScreen079AtSessionAcceptanceTests {
    private func host(_ typed: String) -> FakeHost {
        var config = Config.default
        config.setOrder([Language.chinese, .english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        let composer = Composer()
        composer.setInputMode(.english)
        let host = FakeHost(services: services, composer: composer)
        host.app = "com.example.editor"
        host.focus()
        host.type("@" + typed)
        return host
    }

    @Test(arguments: ["大写 1234.5", "大写1234.5", "1234.5 大写"])
    func theCapitalsRowIsFirstAndReturnPutsItIn(_ text: String) async {
        await withInterfaceLanguage("en") {
            let h = host(text)
            #expect(h.panel?.rows.prefix(2).map(\.text) == ["壹仟贰佰叁拾肆元伍角", "1,234.50"],
                    "\(h.panel?.rows.map(\.text) ?? [])")
            h.press(FakeHost.enter)
            #expect(h.document == "壹仟贰佰叁拾肆元伍角", "\(h.document)")
        }
    }

    @Test(arguments: ["笑", "车"])
    func anEmojiRowComesAfterAskAI(_ text: String) async {
        NamedGlyphs.load()
        await withInterfaceLanguage("en") {
            let glyphs: [Bool] = host(text).panel?.rows.map { row -> Bool in
                if case .emoji? = row.icon?.glyph { true } else { false }
            } ?? []
            let first = glyphs.first, any = glyphs.contains(true)
            #expect(first == false && any, "\(glyphs)")
        }
    }
}
