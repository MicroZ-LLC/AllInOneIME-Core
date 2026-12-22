import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckAcceptanceTests {
    typealias Kind = RewriteCheck.Kind

    static func compare(_ original: String, _ rewrite: String, _ instructions: [String] = []) -> RewriteCheck.Result {
        RewriteCheck.compare(original: original, rewrite: rewrite, instructions: instructions)
    }

    static func slice(_ text: String, _ range: Range<Int>) -> String {
        let characters = Array(text)
        guard range.lowerBound >= 0, range.upperBound <= characters.count else { return "out of bounds \(range)" }
        return String(characters[range])
    }

    static func changed(_ original: String, _ rewrite: String) -> [String] {
        compare(original, rewrite).changed.map { slice(rewrite, $0) }
    }

    struct Same: Sendable, CustomStringConvertible {
        var first: String
        var second: String
        var values: Bool = true
        var description: String { "\(first) | \(second)" }
    }

    static let sameValue: [Same] = [
        Same(first: "明天3点开会", second: "明天三点开会"),
        Same(first: "明天3点开会", second: "明天 3 点开会"),
        Same(first: "明天3点开会", second: "明天3:00开会"),
        Same(first: "明天3点开会", second: "明天下午3点开会"),
        Same(first: "明天3点开会", second: "明天15:00开会"),
        Same(first: "明天下午3点开会", second: "明天15:00开会"),
        Same(first: "明天下午3点开会", second: "明天三点开会"),
        Same(first: "Let's meet at 3 pm.", second: "Let's meet at 15:00."),
        Same(first: "3月4日出发", second: "三月四号出发"),
        Same(first: "3月4日出发", second: "3/4出发"),
        Same(first: "We leave on March 4.", second: "We leave on 3/4."),
        Same(first: "周五交报告", second: "星期五交报告"),
        Same(first: "周五交报告", second: "礼拜五交报告"),
        Same(first: "Send it Friday.", second: "Send it Fri."),
        Same(first: "今晚生效", second: "今天晚上生效", values: false),
        Same(first: "预算是10000元", second: "预算是1万元"),
        Same(first: "预算是10000元", second: "预算是10,000 元"),
        Same(first: "只有50%的人看到", second: "只有百分之五十的人看到"),
        Same(first: "Only 50% of users saw it.", second: "Only 50 percent of users saw it."),
        Same(first: "It takes three days.", second: "It takes 3 days."),
        Same(first: "等了一个小时", second: "等了1个小时", values: false),
    ]

    @Test(arguments: sameValue)
    func theSameValueWrittenAnotherWayNeverWarns(_ row: Same) {
        for (original, rewrite) in [(row.first, row.second), (row.second, row.first)] {
            #expect(Self.compare(original, rewrite).warnings.isEmpty, "\(original) → \(rewrite)")
            if row.values { #expect(!RewriteCheck.facts(in: original).isEmpty, "no value seen in \(original)") }
            #expect(RewriteCheck.sameLanguage(original, rewrite), "\(original) → \(rewrite)")
        }
    }

    static let notNumbers: [Same] = [
        Same(first: "万一下雨就改天", second: "如果下雨就改天"),
        Same(first: "你等我一下", second: "你稍等我"),
        Same(first: "我们一起去吧", second: "我们同去吧"),
        Same(first: "十分感谢你的帮助", second: "非常感谢你的帮助"),
        Same(first: "请你三思", second: "请你好好想想"),
        Same(first: "你快一点", second: "你快点"),
        Same(first: "给我一个苹果", second: "给我个苹果"),
        Same(first: "我有一些想法", second: "我有些想法"),
        Same(first: "他一直一样", second: "他始终没变"),
        Same(first: "一般来说一定行", second: "通常肯定行"),
        Same(first: "千万别迟到", second: "别迟到啊"),
        Same(first: "One of them complained.", second: "Someone complained."),
        Same(first: "No one came.", second: "Nobody came."),
        Same(first: "That one works.", second: "That works."),
    ]

    @Test(arguments: notNumbers)
    func wordsThatOnlyLookLikeNumbersNeverWarn(_ row: Same) {
        for (original, rewrite) in [(row.first, row.second), (row.second, row.first)] {
            let result = Self.compare(original, rewrite)
            #expect(result.warnings.isEmpty, "\(original) → \(rewrite): \(result.warnings)")
        }
    }

    @Test(arguments: ["万一下雨就改天", "你等我一下", "我们一起去吧", "十分感谢，一起吃个饭吧。", "请你三思", "你快一点", "我有一些想法",
                      "一样一直一般一边一定", "No one came, not that one."])
    func theyAreNotFacts(_ text: String) {
        #expect(RewriteCheck.facts(in: text).isEmpty, "\(RewriteCheck.facts(in: text))")
    }

    static let notNames: [Same] = [
        Same(first: "这个王国很大", second: "这个国家很大"),
        Same(first: "我们买点李子", second: "我们买些水果"),
        Same(first: "你小心点", second: "你注意点"),
        Same(first: "他老是这样", second: "他总是这样"),
        Same(first: "周末去张家界玩", second: "周末去那边玩"),
        Same(first: "跟他说一下", second: "告诉他"),
        Same(first: "让我们开始吧", second: "咱们开始吧"),
        Same(first: "找不到文件", second: "文件不见了"),
        Same(first: "给你看看", second: "你看看"),
        Same(first: "有问题问我", second: "有疑问找我"),
        Same(first: "跟陈明说一下，两个接口都要改。", second: "两个接口都要改，跟陈明说一下。"),
        Same(first: "跟陈明说一下", second: "说一下"),
        Same(first: "Please send it today.", second: "Kindly send it today."),
        Same(first: "Tomorrow works for me.", second: "That works for me tomorrow."),
        Same(first: "Sorry, I was wrong.", second: "Apologies, I was mistaken."),
        Same(first: "May I ask Will to join us in May?", second: "Could I ask Will to join us in May?"),
        Same(first: "Will you come?", second: "Are you coming?"),
        Same(first: "See you. Thanks for the help.", second: "Thanks for the help. See you."),
    ]

    @Test(arguments: notNames)
    func whatIsNoNameOrAMissingChineseNameNeverWarns(_ row: Same) {
        let result = Self.compare(row.first, row.second)
        #expect(!result.warnings.contains { $0.kind == .name }, "\(row): \(result.warnings)")
    }

    @Test(arguments: [
        Same(first: "明天3点开会，3点别忘了。", second: "明天3点开会，别忘了。"),
        Same(first: "明天3点开会，别忘了。", second: "明天3点开会，记住是3点。"),
        Same(first: "明天三点半到", second: "明天3:30到"),
        Same(first: "下星期二交", second: "下周二交"),
        Same(first: "明天３点开会", second: "明天3点开会。"),
        Same(first: "It costs $1,200 a year.", second: "It costs $1200 a year."),
        Same(first: "I waited twenty minutes.", second: "I waited 20 minutes."),
        Same(first: "See https://example.com/docs.", second: "See https://example.com/docs first."),
        Same(first: "3月4号的机票帮我改到3月6号。", second: "帮我把3月4号的机票改到3月6号。"),
    ])
    func repeatedMovedOrRewrittenValuesNeverWarn(_ row: Same) {
        let result = Self.compare(row.first, row.second)
        #expect(result.warnings.isEmpty, "\(row): \(result.warnings)")
        #expect(!RewriteCheck.facts(in: row.first).isEmpty, "no value seen in \(row.first)")
    }

    struct Warned: Sendable, CustomStringConvertible {
        var original: String
        var rewrite: String
        var kind: Kind
        var before: String?
        var after: String?
        var description: String { "\(original) → \(rewrite)" }
    }

    static let warned: [Warned] = [
        Warned(original: "明天3点开会", rewrite: "明天4点开会", kind: .time, before: "3点", after: "4点"),
        Warned(original: "上午3点开会", rewrite: "下午3点开会", kind: .time, before: "上午3点", after: "下午3点"),
        Warned(original: "周五交", rewrite: "周四交", kind: .date, before: "周五", after: "周四"),
        Warned(original: "It costs $100.", rewrite: "It costs ¥100.", kind: .number, before: "$100", after: "¥100"),
        Warned(original: "Write to a@x.com today.", rewrite: "Write to a@y.com today.", kind: .address, before: "a@x.com", after: "a@y.com"),
        Warned(original: "把报告发给王总", rewrite: "把报告发给李总", kind: .name, before: "王总", after: "李总"),
        Warned(original: "3个人，周五到", rewrite: "周五到", kind: .number, before: "3个", after: nil),
        Warned(original: "周五到", rewrite: "周五3点到", kind: .time, before: nil, after: "3点"),
    ]

    @Test(arguments: warned)
    func aChangedValueIsTheOneWarning(_ row: Warned) throws {
        let warnings = Self.compare(row.original, row.rewrite).warnings
        try #require(warnings.count == 1, "\(warnings)")
        #expect(warnings[0].kind == row.kind && warnings[0].before == row.before && warnings[0].after == row.after, "\(warnings)")
        if let after = row.after {
            let range = try #require(warnings[0].range)
            #expect(Self.slice(row.rewrite, range) == after)
        } else {
            #expect(warnings[0].range == nil)
        }
    }

    static let moreChanged: [Warned] = [
        Warned(original: "预算是10000元", rewrite: "预算是1000元", kind: .number, before: "10000", after: "1000"),
        Warned(original: "这个版本修了12个bug", rewrite: "这个版本修了13个bug", kind: .number, before: "12", after: "13"),
        Warned(original: "我大概三点半到", rewrite: "我大概三点到", kind: .time, before: "三点半", after: "三点"),
        Warned(original: "3月4号出发", rewrite: "3月5号出发", kind: .date, before: "3月4号", after: "3月5号"),
        Warned(original: "Call me on Monday.", rewrite: "Call me on Tuesday.", kind: .date, before: "Monday", after: "Tuesday"),
        Warned(original: "See https://example.com/a1 for more.", rewrite: "See https://example.net/a1 for more.",
               kind: .address, before: "example.com", after: "example.net"),
        Warned(original: "有问题打13800000000。", rewrite: "有问题打13800000001。", kind: .address, before: "13800000000", after: "13800000001"),
        Warned(original: "Version 2.4.1 breaks login.", rewrite: "Version 2.4.2 breaks login.", kind: .number, before: "2.4.1", after: "2.4.2"),
        Warned(original: "I waited twenty minutes.", rewrite: "I waited thirty minutes.", kind: .number, before: "twenty", after: "thirty"),
        Warned(original: "Please send it to Marcus today.", rewrite: "Please send it to Thomas today.", kind: .name,
               before: "Marcus", after: "Thomas"),
        Warned(original: "跟陈明说一下", rewrite: "跟李华说一下", kind: .name, before: "陈明", after: "李华"),
        Warned(original: "这事找李老师", rewrite: "这事找张老师", kind: .name, before: "李老师", after: "张老师"),
    ]

    @Test(arguments: moreChanged)
    func otherChangesWarnToo(_ row: Warned) {
        let warnings = Self.compare(row.original, row.rewrite).warnings
        #expect(warnings.contains { $0.kind == row.kind && $0.before?.contains(row.before ?? "") == true
                    && $0.after?.contains(row.after ?? "") == true }, "\(warnings)")
    }

    @Test func aMissingLatinNameWarns() {
        let warnings = Self.compare("Please send the report to Marcus by Friday.", "Please send the report by Friday.").warnings
        #expect(warnings.map(\.kind) == [.name] && warnings.first?.before == "Marcus" && warnings.first?.after == nil, "\(warnings)")
    }

    @Test func theKindsOfTheFacts() {
        let facts = RewriteCheck.facts(in: "周五下午3点给王总打 13800000000，带100元，发 a@x.com")
        #expect(Set(facts.map(\.kind)) == Set(Kind.allCases), "\(facts)")
        let text = "明天下午3点开会"
        let time = RewriteCheck.facts(in: text)
        #expect(time.map(\.kind) == [.time] && time.first?.written == "下午3点", "\(time)")
        #expect(time.first.map { Self.slice(text, $0.range) } == "下午3点")
    }

    @Test(arguments: [["改成4点"], ["make it shorter", "改成4点"], ["Please say 4点 instead"]])
    func aValueTheUserAskedForIsNeitherAddedNorChanged(_ instructions: [String]) {
        #expect(Self.compare("明天3点开会", "明天4点开会").warnings.count == 1, "the premise")
        for (original, rewrite) in [("明天3点开会", "明天4点开会"), ("明天开会", "明天4点开会")] {
            let warnings = Self.compare(original, rewrite, instructions).warnings
            #expect(!warnings.contains { $0.after == "4点" }, "\(original) → \(rewrite): \(warnings)")
        }
    }

    @Test(arguments: [["改短一点"], ["改成5点"], ["more formal"], []])
    func instructionsThatDoNotNameTheValueKeepTheWarning(_ instructions: [String]) {
        let warnings = Self.compare("明天3点开会", "明天4点开会", instructions).warnings
        #expect(warnings.count == 1 && warnings.first?.after == "4点", "\(warnings)")
    }

    @Test(arguments: [
        Same(first: "明天3点开会，别迟到。", second: "明天3点开会，别迟到。"),
        Same(first: "明天3点开会，别迟到。", second: "明天3点开会 别迟到！"),
        Same(first: "明天3点开会, 别迟到.", second: "明天３点开会，别迟到。"),
        Same(first: "we can meet tomorrow", second: "We can meet tomorrow."),
        Same(first: "We can meet, tomorrow!", second: "we CAN meet tomorrow"),
        Same(first: "ABC 项目上线了", second: "ＡＢＣ项目上线了。"),
    ])
    func punctuationCaseSpacesAndWidthAreNoChange(_ row: Same) {
        let result = Self.compare(row.first, row.second)
        #expect(result.changed.isEmpty && result.share == 0 && result.warnings.isEmpty, "\(row): \(result)")
        #expect(RewriteCheck.sameLanguage(row.first, row.second))
    }

    @Test func latinWordsAndNumbersAreMarkedWhole() {
        #expect(Self.changed("We can meet tomorrow", "We could meet tomorrow") == ["could"])
        #expect(abs(Self.compare("We can meet tomorrow", "We could meet tomorrow").share - 0.25) < 0.001)
        #expect(Self.changed("Room 1234 is free", "Room 1239 is free") == ["1239"])
    }

    @Test func chineseIsMarkedByCharacter() {
        #expect(Self.compare("我想改这里", "你想换这里").changed == [0..<3])
        #expect(Self.compare("我想改这里", "我想换这里").changed == [2..<3])
        #expect(abs(Self.compare("我想改这里", "我想换这里").share - 0.2) < 0.001)
    }

    @Test func overHalfChangedHasNoLinesAndKeepsItsWarnings() {
        let result = Self.compare("明天3点开会", "咱们改到4点碰头吧")
        #expect(result.share > RewriteCheck.lineShare && result.changed.isEmpty, "\(result)")
        #expect(result.warnings.contains { $0.after == "4点" }, "\(result.warnings)")
    }

    @Test func halfChangedStillHasLines() {
        #expect(RewriteCheck.lineShare == 0.5)
        let result = Self.compare("good morning", "good evening")
        #expect(result.share == 0.5 && !result.changed.isEmpty, "\(result)")
    }

    @Test(arguments: [
        ("👨‍👩‍👧 明天3点见", "👨‍👩‍👧 明天4点见"),
        ("Cafe\u{301} at 3pm", "Cafe\u{301} at 4pm"),
        ("第一行\r\n明天3点见", "第一行\r\n明天4点见"),
        ("🇺🇸👍🏽 see you at 3pm", "🇺🇸👍🏽 see you at 4pm"),
    ])
    func rangesCountCharacters(_ original: String, _ rewrite: String) throws {
        let result = Self.compare(original, rewrite)
        let range = try #require(result.warnings.first?.range, "\(result)")
        #expect(["4点", "4pm"].contains(Self.slice(rewrite, range)), "\(Self.slice(rewrite, range))")
        #expect(!result.changed.isEmpty && result.changed.allSatisfy { $0.upperBound <= rewrite.count }, "\(result.changed)")
        #expect(result.changed.allSatisfy { Self.slice(rewrite, $0).contains("4") }, "\(result.changed)")
    }

    @Test(arguments: [
        ("明天下午3点开会，别迟到。", "Meeting tomorrow at 4 pm, don't be late."),
        ("Please send the report to Marcus by Friday.", "请在周四之前把报告发给王总。"),
    ])
    func aTranslationGetsNothing(_ original: String, _ rewrite: String) {
        #expect(!RewriteCheck.sameLanguage(original, rewrite))
        #expect(Self.compare(original, rewrite) == RewriteCheck.Result(changed: [], share: 0, warnings: []))
    }

    @Test func aFewForeignWordsDoNotMakeAnotherLanguage() {
        #expect(RewriteCheck.sameLanguage("这个 bug 修好了", "这个问题修好了"))
        #expect(RewriteCheck.sameLanguage("這個問題修好了", "这个问题修好了"))
        #expect(RewriteCheck.sameLanguage("We can meet.", "We could meet."))
        #expect(!RewriteCheck.sameLanguage("这个问题修好了", "This is fixed."))
    }

    @Test(arguments: [("", "明天3点"), ("明天3点", ""), ("", "")])
    func anEmptySideGivesAnEmptyResult(_ original: String, _ rewrite: String) {
        #expect(Self.compare(original, rewrite) == RewriteCheck.Result(changed: [], share: 0, warnings: []))
    }

    @Test func theUnitLimit() {
        #expect(RewriteCheck.unitLimit == 1_000)
        let under = String(repeating: "好", count: 900), over = String(repeating: "好", count: 1_001)
        #expect(!Self.compare(under + "我改这里", under + "我换这里").changed.isEmpty)
        #expect(Self.compare(over + "我改这里", over + "我换这里").changed.isEmpty)
    }

    @Test func veryLongTextsHaveWarningsAndNoLines() {
        let filler = String(repeating: "好", count: 5_000)
        let result = Self.compare(filler + "明天3点见", filler + "明天4点见")
        #expect(result.changed.isEmpty && result.warnings.contains { $0.before == "3点" && $0.after == "4点" }, "\(result.warnings)")
    }

    struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    static func edited(_ text: String, _ random: inout Random) -> String {
        let pieces = ["3", "点", "周", "五", "王", "总", " ", "，", ".", "@", "a", "Z", "👍", "\u{301}", "\r\n", "万", "一", "$", "%", ":", "/"]
        var characters = Array(text).map(String.init)
        for _ in 0..<Int.random(in: 1...6, using: &random) {
            let at = Int.random(in: 0...characters.count, using: &random)
            switch Int.random(in: 0..<4, using: &random) {
            case 0 where at < characters.count: characters.remove(at: at)
            case 1 where at < characters.count: characters[at] = pieces.randomElement(using: &random) ?? "x"
            case 2: characters.insert(contentsOf: characters[at..<min(at + 4, characters.count)], at: at)
            default: characters.insert(pieces.randomElement(using: &random) ?? "x", at: at)
            }
        }
        return characters.joined()
    }

    @Test func randomEditsNeverCrashAndRangesStayInOrder() throws {
        let sentences = try RewriteFixture.load().map(\.text)
        var random = Random(state: 2026)
        var seen = 0
        for round in 0..<1_000 {
            let original = sentences[round % sentences.count]
            let rewrite = Self.edited(original, &random)
            let result = Self.compare(original, rewrite)
            seen += result.changed.count + result.warnings.count
            for (first, second) in zip(result.changed, result.changed.dropFirst()) {
                #expect(first.upperBound <= second.lowerBound, "\(rewrite): \(result.changed)")
            }
            #expect(result.changed.allSatisfy { !$0.isEmpty && $0.lowerBound >= 0 && $0.upperBound <= rewrite.count }, "\(rewrite): \(result.changed)")
            #expect(result.warnings.compactMap(\.range).allSatisfy { $0.lowerBound >= 0 && $0.upperBound <= rewrite.count }, "\(rewrite)")
            #expect(result.share >= 0 && result.share <= 1, "\(rewrite): \(result.share)")
            for fact in RewriteCheck.facts(in: rewrite) {
                #expect(Self.slice(rewrite, fact.range) == fact.written, "\(rewrite): \(fact)")
            }
        }
        #expect(seen > 0, "nothing was ever found")
    }
}
