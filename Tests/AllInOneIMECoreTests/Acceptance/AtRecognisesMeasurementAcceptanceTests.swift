import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct AtRecognisesMeasurementAcceptanceTests {
    static let unmoved = ["tr", "no", "improve", "reply", "settings", "email", "cute", "saf", "wx", "xtsz", "微信", "github.com",
                          "3*7+2", "200*15%", "11/5", "明天下午3点开会", "周五交周报", "remind me at 5pm to call", "open", "stats"]
    static let nouns = ["翻译", "总结", "天气", "汇率", "股票", "红烧肉", "周报", "请假", "你好", "谢谢", "飞书", "日历", "邮件", "音乐", "地图",
                        "照片", "相机", "电话", "时间", "学习", "工作", "问题", "代码", "咖啡", "生日", "电影", "新闻", "酒店", "火车", "快递",
                        "发票", "合同", "老师", "银行", "密码", "hello", "thanks", "weather", "news", "meeting", "lunch", "work",
                        "music", "coffee", "password"]
    static let sentences = ["红烧肉怎么做", "今天吃什么", "这个派对几点开始", "帮我写个请假条", "明天的天气", "箭头函数是什么", "谢谢你的礼物",
                            "what is a party wall", "how do I undo a commit", "thank you for the gift", "arrow function in js",
                            "is it raining today", "coffee or tea", "party at 8 tonight", "the check is in the mail"]
    static let wanted: [(String, Set<String>)] = [
        ("party", ["🎉"]), ("派对", ["🎉"]), ("arrow", ["→"]), ("箭头", ["→"]), ("tada", ["🎉"]), ("fire", ["🔥"]), ("火", ["🔥"]),
        ("heart", ["❤️"]), ("爱心", ["❤️"]), ("thumbs up", ["👍"]), ("点赞", ["👍"]), ("check mark", ["✔️", "✅"]),
        ("对勾", ["✔️", "✅"]), ("rocket", ["🚀"]), ("火箭", ["🚀"]), ("degree", ["°"]), ("版权", ["©"]), ("copyright", ["©"]),
        ("笑哭", ["😂"]), ("rainbow", ["🌈"]),
    ]
    static let amounts: [(typed: String, capitals: String, grouped: String)] = [
        ("12345.6", "壹万贰仟叁佰肆拾伍元陆角", "12,345.60"), ("12,345.60", "壹万贰仟叁佰肆拾伍元陆角", "12,345.60"),
        ("100", "壹佰元整", "100.00"), ("2000", "贰仟元整", "2,000.00"), ("10005", "壹万零伍元整", "10,005.00"),
        ("¥1010", "壹仟零壹拾元整", "1,010.00"), ("107000.53", "壹拾万柒仟元伍角叁分", "107,000.53"),
        ("16409.02", "壹万陆仟肆佰零玖元零贰分", "16,409.02"), ("1680.32", "壹仟陆佰捌拾元叁角贰分", "1,680.32"),
        ("0.6", "陆角", "0.60"), ("0.06", "陆分", "0.06"), ("99元", "玖拾玖元整", "99.00"), ("￥3.5", "叁元伍角", "3.50"),
        ("１２３４５．６", "壹万贰仟叁佰肆拾伍元陆角", "12,345.60"), ("1,234,567", "壹佰贰拾叁万肆仟伍佰陆拾柒元整", "1,234,567.00"),
        ("105000元", "壹拾万伍仟元整", "105,000.00"), ("12003000元", "壹仟贰佰万叁仟元整", "12,003,000.00"),
        ("100010000元", "壹亿零壹万元整", "100,010,000.00"), ("9999999", "玖佰玖拾玖万玖仟玖佰玖拾玖元整", "9,999,999.00"),
        ("999999999999.99", "玖仟玖佰玖拾玖亿玖仟玖佰玖拾玖万玖仟玖佰玖拾玖元玖角玖分", "999,999,999,999.99"),
    ]
    static let days: [(typed: String, day: (Int, Int, Int), chinese: Bool?)] = [
        ("今天", (2026, 12, 22), true), ("明天", (2026, 12, 23), true), ("后天", (2026, 12, 24), true),
        ("大后天", (2026, 12, 25), true), ("昨天", (2026, 12, 21), true), ("前天", (2026, 12, 20), true),
        ("後天", (2026, 12, 24), true), ("today", (2026, 12, 22), false), ("Tomorrow", (2026, 12, 23), false),
        ("yesterday", (2026, 12, 21), false), ("2026-12-22", (2026, 12, 22), nil), ("2026/1/5", (2026, 1, 5), nil),
        ("2026.12.22", (2026, 12, 22), nil), ("20261222", (2026, 12, 22), nil), ("12月22日", (2026, 12, 22), nil),
    ]
    static let phones = ["13800138000", "138 0013 8000", "+8613800138000", "010-62781234", "62781234", "400-800-8820",
                         "4155550100", "415-555-0100", "+1 415 555 0100", "(415)555-0100"]
    static let codes = ["202612221234567890", "6222021234567890123", "SF1234567890", "00123", "000000", "1.2.3", "192.168.1.1",
                        "123.1769", "1,23", "-5", "5", "42", "20261322", "2026-13-01", "1e5"]

    static let commands = Command.catalog([
        CustomCommand(name: "shout", type: .run, summary: "Upper case", argv: ["/usr/bin/tr", "a-z", "A-Z"]),
        CustomCommand(name: "polish", type: .prompt, summary: "改正式 make it formal", prompt: "Make it formal."),
        CustomCommand(name: "standup", type: .prompt, summary: "站会 daily standup", prompt: "Write a standup."),
    ])
    static let apps: [(result: SearchResult, spelled: [String])] = [
        (SearchResult(name: "Safari", path: "/Applications/Safari.app"), []),
        (SearchResult(name: "WeChat", path: "/Applications/WeChat.app", chineseName: "微信"), ["wx", "weixin"]),
        (SearchResult(name: "System Settings", path: "/System/Applications/System Settings.app", chineseName: "系统设置"), ["xtsz"]),
    ]

    static func instant(_ query: String) -> [SearchResult] {
        let query = query.lowercased()
        return apps.filter { app in
            (app.result.name.lowercased().split(separator: " ").map(String.init) + [app.result.chineseName ?? ""] + app.spelled)
                .contains { $0.hasPrefix(query) }
        }.map(\.result)
    }

    static func reminder(_ text: String) -> ReminderDraft? {
        let titles = ["明天下午3点开会": "开会", "周五交周报": "交周报", "remind me at 5pm to call": "call"]
        return titles[text].map { ReminderDraft(title: $0, due: DateComponents(year: 2026, month: 12, day: 23, hour: 15)) }
    }

    struct Line {
        var without: [OneAt.Action]
        var with: [OneAt.Action]
        var inserts: [OneAtInsert]
        var texts: [String] { inserts.map(\.text) }
    }

    static func line(_ text: String, chineseFirst: Bool, glyphs: NamedGlyphs) -> Line {
        let name = text.first?.isLetter == true && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let letters = name ? text : nil
        var input = OneAt.Input(text: text, letters: letters, commands: commands,
                                named: letters.map { Command.palette($0, in: commands, usage: CommandUsage(), limit: .max) } ?? [],
                                mainLanguage: chineseFirst ? .chinese : .english, instant: instant, reminder: reminder,
                                words: { Composer.words(of: $0).flatMap(OneAt.words) })
        let without = OneAt.actions(input)
        let inserts = OneAtInserts.rows(AtRecognises.query(text, letters: letters, chineseFirst: chineseFirst), glyphs: glyphs)
        input.inserts = inserts
        return Line(without: without, with: OneAt.actions(input), inserts: inserts)
    }

    private func table() throws -> NamedGlyphs {
        NamedGlyphs.load()
        return try #require(NamedGlyphs.loaded, "the measurement needs the real table")
    }

    @Test(arguments: [true, false])
    func usualInputsDoNotMove(_ chineseFirst: Bool) throws {
        let table = try table()
        var wrong: [String] = []
        for text in Self.unmoved {
            let line = Self.line(text, chineseFirst: chineseFirst, glyphs: table)
            if line.with.first != line.without.first { wrong.append("A \(text): \(line.with.first?.id ?? "-")") }
        }
        for text in Self.nouns {
            let line = Self.line(text, chineseFirst: chineseFirst, glyphs: table)
            let ownName = line.inserts.first.map { $0.kind == .glyph(name: text) } ?? false
            if line.without.first == .write(.question), line.with.first != .write(.question), !ownName {
                wrong.append("B \(text): \(line.with.first?.id ?? "-")")
            }
        }
        for text in Self.sentences {
            let line = Self.line(text, chineseFirst: chineseFirst, glyphs: table)
            if !line.inserts.isEmpty { wrong.append("C \(text): \(line.texts)") }
        }
        #expect(Self.unmoved.count == 20 && Self.nouns.count == 45 && Self.sentences.count == 15)
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
    }

    @Test(arguments: [true, false])
    func wantedGlyphsAreFound(_ chineseFirst: Bool) throws {
        let table = try table()
        var first: [String] = [], among: [String] = []
        for (text, glyphs) in Self.wanted {
            let line = Self.line(text, chineseFirst: chineseFirst, glyphs: table)
            if line.texts.first.map(glyphs.contains) != true { first.append("\(text): \(line.texts)") }
            if glyphs.isDisjoint(with: line.texts) { among.append("\(text): \(line.texts)") }
        }
        #expect(Self.wanted.count == 20)
        #expect(first.count <= 3, "not first:\n\(first.joined(separator: "\n"))")
        #expect(among.count <= 1, "not listed:\n\(among.joined(separator: "\n"))")
    }

    @Test(arguments: [true, false])
    func amountsAndDatesAreExactAndNumbersThatAreNeitherGiveNone(_ chineseFirst: Bool) throws {
        let table = try table()
        var wrong: [String] = []
        for amount in Self.amounts {
            let both = chineseFirst ? [amount.capitals, amount.grouped] : [amount.grouped, amount.capitals]
            let expected = both.filter { $0 != amount.typed }
            let texts = Self.line(amount.typed, chineseFirst: chineseFirst, glyphs: table).texts
            if texts != expected { wrong.append("E \(amount.typed): \(texts)") }
        }
        for entry in Self.days {
            let day = AtRecognises.date(entry.day.0, entry.day.1, entry.day.2)
            let allowed = (entry.chinese.map { [$0] } ?? [true, false]).map { chinese in
                DateText.forms(day, chinese: chinese, calendar: AtRecognises.calendar).filter { $0 != entry.typed }
            }
            let texts = Self.line(entry.typed, chineseFirst: chineseFirst, glyphs: table).texts.filter { $0 != entry.typed }
            if texts.isEmpty || !allowed.contains(texts) { wrong.append("F \(entry.typed): \(texts)") }
        }
        for text in Self.phones + Self.codes {
            let line = Self.line(text, chineseFirst: chineseFirst, glyphs: table)
            if line.inserts.contains(where: { $0.kind == .capitals || $0.kind == .grouped || $0.kind == .date }) {
                wrong.append("G/H \(text): \(line.texts)")
            }
        }
        #expect(Self.amounts.count == 20 && Self.days.count == 15 && Self.phones.count == 10 && Self.codes.count == 15)
        #expect(wrong.isEmpty, "\(wrong.joined(separator: "\n"))")
    }
}
