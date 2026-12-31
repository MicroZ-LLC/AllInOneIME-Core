import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized) struct TypingFixTests {
    static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")

    static func rig(_ suggests: String, app: String = "com.tinyspeck.slackmacgap") -> InlineAnswerSessionTests.Rig {
        let r = InlineAnswerSessionTests().rig(suggests: suggests, services: { ($0.fixesTypedSlips, $0.accountMail) = (true, { "li@example.com" }) })
        r.host.app = app
        return r
    }

    static func shown(_ ghost: String?) -> String? { ghost?.filter { $0 != TypingFixLine.mark } }

    @Test(arguments: [
        ("油箱", "邮箱"), ("在", "再"), ("的", "得"), ("帐号", "账号"), ("再见", "在见"), ("teh", "the"), ("tommorow", "tomorrow"), ("adress", "address"), ("recieve", "receive"),
        ("晨光", "成光"), ("三搂", "三楼"), ("东经", "东京"), ("迟什么", "吃什么"),
    ])
    func aSlipIsOne(_ wrong: String, _ right: String) { #expect(TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [
        ("油箱", "电子邮箱"), ("苹果", "香蕉"), ("乾净", "干净"), ("開會", "开会"), ("300", "800"), ("四点", "十点"), ("a1", "b1"), ("日七", "日期"), ("合同3份", "合同4份"), ("go", "do"), ("cat", "dog"), ("Slack", "slack"), ("", ""), ("邮箱", "邮箱"),
        ("good", "great"), ("can't", "cannot"),
    ])
    func otherChangesAreNot(_ wrong: String, _ right: String) { #expect(!TypingFix(wrong: wrong, right: right).isASlip) }

    @Test func onlyTheOnePlaceInTheLineIsFixed() {
        let slip = TypingFix(wrong: "油箱", right: "邮箱")
        #expect(TypingCorrection([slip], in: "加油\n发到我油箱：")?.corrected == "加油\n发到我邮箱：")
        #expect(TypingCorrection([slip], in: "油箱\n发到我这：") == nil, "an earlier line stays")
        #expect(TypingCorrection([slip], in: "油箱和油箱") == nil, "which one isn't told")
        #expect(TypingCorrection([TypingFix(wrong: "teh", right: "the")], in: "Tehran, teh city")?.corrected == "Tehran, the city")
        #expect(TypingCorrection([slip, TypingFix(wrong: "苹果", right: "香蕉")], in: "苹果发到油箱") == nil, "all or nothing")
    }

    @Test func aStreamIsReadAsFarAsItGoes() {
        let whole = TypingFixText("<fix>油箱→邮箱</fix><value>mail</value>")
        #expect(whole.fixes == [TypingFix(wrong: "油箱", right: "邮箱")] && whole.value == "mail" && whole.rest.isEmpty)
        let begun = TypingFixText("<fix>油箱→邮箱</fix><value>ma")
        #expect(begun.fixes.count == 1 && begun.value == nil && begun.rest.isEmpty)
        #expect(TypingFixText("<continuation>好的</continuation>").rest == "<continuation>好的</continuation>")
    }

    @Test func theSlipIsFixedAndTheAnswerPutInWithOneTab() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<fix>油箱→邮箱</fix><value>mail</value>")
            r.start("你好\n发到我油箱")
            r.host.type("：")
            r.pauseEnds()
            #expect(Self.shown(r.host.ghost) == "油箱→邮箱 li@example.com")
            #expect(r.model.requests.count == 1 && r.model.requests[0].system.contains("<fix>"))
            #expect(!r.model.requests[0].text.contains("li@example.com"))
            let outputs = r.host.outputs.count
            r.take()
            #expect(r.host.document == "你好\n发到我邮箱：li@example.com" && r.host.ghost == nil)
            let edits = r.host.outputs[outputs...].filter { if case .replace = $0 { true } else if case .commit = $0 { true } else { false } }
            #expect(edits.count == 1, "one edit, so one ⌘Z takes it all back")
            r.pauseEnds()
            #expect(r.model.requests.count == 1, "the address isn't sent after it")
        }
    }

    @Test func onlyTheSlipIsFixedWhenNothingComesNext() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig("<fix>recieve→receive</fix><continuation></continuation>")
            r.start("Did you recieve it")
            r.host.type("?")
            r.pauseEnds()
            #expect(Self.shown(r.host.ghost) == "recieve→receive")
            r.take()
            #expect(r.host.document == "Did you receive it?")
        }
    }

    @Test(arguments: [
        ("总价 480 三个人平分每人", "<value>480/3=</value>", "160"),
        ("The bill is 480 for three, so each pays", "<value>480/3=</value>", " 160"),
        ("你就发我的那个邮箱吧，地址是", "<value>mail</value>", "li@example.com"),
        ("从九点半开到十一点一刻，一共开了", "<value>9:30-11:15</value>", "1 小时 45 分钟"),
        ("五英里也就是", "<value>5 miles</value>", "8 公里"),
    ])
    func aValueIsFilledInOnTheMac(_ typed: String, _ told: String, _ added: String) async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig(told)
            r.start(String(typed.dropLast()))
            r.host.type(String(typed.suffix(1)))
            r.pauseEnds()
            #expect(r.host.ghost == added)
            r.take()
            #expect(r.host.document == typed + added)
        }
    }

    @Test(arguments: [
        ("柏林下午四点的会，换成伦敦那边是", "<value>4pm CET</value>"), ("It starts at 4pm Berlin time, which in San Francisco is", "<value>4pm CET</value>"),
        ("那就说好了，下周三见，也就是", "<value>in 7 days</value>"), ("下周三开会，也就是", "<value>in 3 days</value>"),
        ("I was in from 9:15 to 17:50 with a 45 minute break, a total of", "<value>9:15-17:50</value>"),
        ("早上八点半进公司，晚上九点四十才走，今天干了", "<value>8:30-9:40</value>"),
        ("Can you send me the lates", "<fix>lates→latest</fix><continuation> version?</continuation>"),
    ])
    func anAnswerToAnotherQuestionShowsNothing(_ typed: String, _ told: String) async { await Self.expect(nil, for: typed, told) }

    @Test(arguments: [
        ("他们伦敦早上九点上班，那我这边就是", "<value>9am GMT</value>", "北京时间 17:00"), ("我们两周后交初稿，即", "<value>in 2 weeks</value>", ""),
        ("We ship in two weeks, so on", "<value>in 2 weeks</value>", ""), ("早上八点半进公司，晚上九点四十才走，今天干了", "<value>8:30am-9:40pm</value>", "13 小时 10 分钟"),
        ("268 三个人平摊，一人", "<value>268/3=</value>", "89.33"), ("今年 320 万，去年 256 万，同比涨了", "<value>(320-256)/256=</value>", "0.25"),
        ("I will recieve", "<fix>recieve→receive</fix><continuation> it.</continuation>", "recieve→receive it."),
    ])
    func anAnswerToTheQuestionShows(_ typed: String, _ told: String, _ shown: String) async { await Self.expect(shown, for: typed, told) }

    @Test(arguments: [("2027-01-15T04:00:00Z", "10am PST"), ("2027-07-15T04:00:00Z", "10am PDT")])
    func aZoneTheModelNamedFollowsTheSeason(_ now: String, _ asked: String) throws {
        let day = try #require(ISO8601DateFormatter().date(from: now)), own = try #require(TimeZone(identifier: "Asia/Shanghai"))
        for told in ["10am PST", "10am PDT"] {
            #expect(ToldValue(asked: told, line: "太平洋时间早上十点，我这边是", now: day, ownZone: own).inSeason == asked)
            #expect(ToldValue(asked: told, line: "at \(told), so here", now: day, ownZone: own).inSeason == told, "as the user wrote it")
        }
    }

    @Test func anAmountWaitsForTheRatesAndIsThereNextTime() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<value>130 USD to CNY</value>"), rates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
            r.host.session.services.currencyRates = rates
            r.start("这双鞋一百三十美金，那就")
            r.host.type("是")
            r.pauseEnds()
            #expect(r.host.ghost == nil && r.host.settle(timeout: 10) { rates.current(now: Platform.current.clock.now) != nil })
            r.start("这双鞋一百三十美金，那就")
            r.host.type("是")
            r.pauseEnds()
            #expect(r.host.ghost?.contains("910 元") == true, "shows \(r.host.ghost ?? "nothing")")
        }
    }

    private static func expect(_ shown: String?, for typed: String, _ told: String) async {
        await withInterfaceLanguage("zh-Hans") {
            let r = rig(told)
            r.start(String(typed.dropLast()))
            r.host.type(String(typed.suffix(1)))
            r.pauseEnds()
            #expect(shown.map { Self.shown(r.host.ghost)?.contains($0) ?? false || $0.isEmpty && r.host.ghost != nil } ?? (r.host.ghost == nil), "shows \(r.host.ghost ?? "nothing")")
        }
    }

    @Test(arguments: [
        "<fix>我太难→我太南</fix><continuation>了。</continuation>", "<fix>苹果→香蕉</fix><continuation>了。</continuation>", "<value>the weather</value>", "<fix>坏的</fix><continuation>了。</continuation>",
    ])
    func whatCantBeCheckedShowsNothing(_ told: String) async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig(told)
            r.start("今天买了苹")
            r.host.type("果")
            r.pauseEnds()
            #expect(r.host.ghost == nil)
        }
    }

    @Test func textChangedMeanwhileIsLeftAlone() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<fix>油箱→邮箱</fix><value>mail</value>")
            r.start("发到我油箱")
            r.host.type("：")
            r.pauseEnds()
            r.host.document = "发到你油桶："
            r.clock.advance(1)
            r.host.press(InlineAnswerSessionTests.tab)
            #expect(r.host.document == "发到你油桶：")
        }
    }

    @Test func escWavesItAwayAndTypingOnTakesItDown() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<fix>油箱→邮箱</fix><value>mail</value>")
            r.start("发到我油箱")
            r.host.type("：")
            r.pauseEnds()
            r.host.type("油")
            #expect(r.host.ghost == nil && r.host.document == "发到我油箱：油")
            r.start("发到我油箱")
            r.host.type("：")
            r.pauseEnds()
            #expect(r.host.press(Self.escape) == true && r.host.ghost == nil && r.host.document == "发到我油箱：")
        }
    }

    @Test func aFieldThatDoesntTellItsTextIsntAskedForSlips() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig(" and more.")
            r.host.tellsNoText = true
            r.start()
            r.host.type("We should meet")
            r.pauseEnds()
            #expect(r.model.requests.count == 1 && !r.model.requests[0].system.contains("<fix>"))
        }
    }

    @Test func offUnlessTheShellFixesSlips() async {
        await withInterfaceLanguage("en") {
            let r = InlineAnswerSessionTests().rig()
            r.start()
            r.host.type("We should meet")
            r.pauseEnds()
            #expect(r.model.requests.count == 1 && !r.model.requests[0].system.contains("<fix>"))
        }
    }

    @Test func theWrongWordIsStruckOut() {
        let line = TypingFixLine.shown([TypingFix(wrong: "油箱", right: "邮箱"), TypingFix(wrong: "teh", right: "the")], then: " a@b.c")
        #expect(TypingFixLine.struckOut(in: line).map { String(line[$0]) } == ["油箱", "teh"])
        #expect(TypingFixLine.struckOut(in: "no marks").isEmpty)
    }
}
