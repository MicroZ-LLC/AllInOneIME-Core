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
        ("晨光", "成光"), ("三搂", "三楼"), ("东经", "东京"), ("迟什么", "吃什么"), ("cant", "can't"), ("cnat", "cant"),
    ])
    func aSlipIsOne(_ wrong: String, _ right: String) { #expect(TypingFix(wrong: wrong, right: right).isASlip) }

    @Test(arguments: [
        ("油箱", "电子邮箱"), ("苹果", "香蕉"), ("乾净", "干净"), ("開會", "开会"), ("300", "800"), ("四点", "十点"), ("a1", "b1"), ("日七", "日期"), ("合同3份", "合同4份"), ("go", "do"), ("cat", "dog"), ("Slack", "slack"), ("", ""), ("邮箱", "邮箱"),
        ("good", "great"), ("can't", "cannot"), ("买", "卖"), ("她", "他"), ("cant", "can"), ("now", "not"), ("jan", "jun"),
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

    @Test(arguments: [("我的油箱是", "我的邮箱是li@example.com"), ("他的油箱是", "他的油箱是")])
    func oneTabTakesItWhereTheAppCannotTellAPasswordField(_ now: String, _ then: String) async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<fix>油箱→邮箱</fix><value>mail</value>", app: "com.google.Chrome")
            (r.host.cannotTellPasswordField, r.host.readsWhatIsWanted) = (true, true)
            r.start("我的油箱")
            r.host.type("是")
            r.pauseEnds()
            #expect(Self.shown(r.host.ghost) == "油箱→邮箱 li@example.com")
            r.host.document = now
            r.clock.advance(0.5)
            r.host.press(InlineAnswerSessionTests.tab)
            #expect(r.host.document == then)
        }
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
        ("他们伦敦早上九点上班，那我这边就是", "<value>9am GMT</value>"), ("我们两周后交初稿，即", "<value>in 2 weeks</value>"),
        ("早上八点半到晚上九点四十，一共", "<value>8:30am-9:40pm</value>"), ("老板的邮箱是", "<value>mail</value>"),
        ("今年 320 万，去年 256 万，同比涨了", "<value>(320-256)/256=</value>"), ("He's 6 foot 2, which is", "<value>6 feet</value>"),
        ("一根绳子五码，换成英尺是", "<value>5 yards</value>"), ("三天后交，也就是", "<value>in 3 days</value><continuation>周日。</continuation>"),
        ("Can you send me the lates", "<fix>lates→latest</fix><continuation> version?</continuation>"),
        ("你直接联系我同事，邮箱是", "<value>mail</value>"),
        ("抄送我老板，邮箱是", "<value>mail</value>"),
        ("老板把他的邮箱发给我了，地址是", "<value>mail</value>"),
        ("I'm adding Tom to the thread, email is", "<value>mail</value>"),
        ("小王发我的新邮箱是", "<value>mail</value>"),
        ("我的手机号是", "<value>mail</value>"),
        ("He sent it to me, the email is", "<value>mail</value>"),
        ("Tom will email me, address is", "<value>mail</value>"),
        ("老板的邮箱是", "<value>link</value>"),
        ("买了三本书，一共", "<value>3*25=</value>"),
        ("总价 480 三个人平分每人", "<value>480/4=</value>"),
        ("总价 480 三个人平分每人", "<value>480/5=</value>"),
        ("工资 8 千，十二个月一共", "<value>8*12=</value>"),
        ("My rent is 3k a month, so a year is", "<value>3*12=</value>"),
        ("今天 30 号，三天后是", "<value>30+3=</value>"),
        ("早上九点到下午六点，一共", "<value>18-9=</value>"),
        ("开三个会，每个 45 分钟，一共", "<value>3*45=</value>"),
        ("I'm on vacation, please contact Sarah, the email is", "<value>mail</value>"),
        ("我的邮箱坏了，请发到小王那里，邮箱是", "<value>mail</value>"),
        ("急事可以找我，不急的找小王，邮箱是", "<value>mail</value>"),
        ("I reached out to Sarah, the email is", "<value>mail</value>"),
        ("Talk to a friend of mine, the email is", "<value>mail</value>"),
        ("Could you email me a copy and cc Sarah, the email is", "<value>mail</value>"),
        ("你昨天发我的新邮箱是", "<value>mail</value>"),
        ("浪费了 3 次，每次 45 分钟，一共", "<value>3*45=</value>"),
        ("The meeting is at 11, so two hours later is", "<value>11+2=</value>"),
        ("The meeting's at three, so two hours later is", "<value>3+2=</value>"),
        ("It's due June 30, so three days later is", "<value>30+3=</value>"),
        ("Two hours each, three sessions, so in total", "<value>2*3=</value>"),
        ("I bought two shirts and three hats at $20 each, so that's", "<value>20*3=</value>"),
        ("原价 300，打 85 折，一共", "<value>300*0.15=</value>"),
        ("An increase of 5°F, which is", "<value>5°F</value>"),
        ("温度增加了 10 华氏度，也就是", "<value>10°F</value>"),
        ("It's 70°F today, and tomorrow about", "<value>70°F</value>"),
        ("The ticket was 50 pounds, so about", "<value>50 pounds</value>"),
        ("Contact Sarah if you can't reach me, the email is", "<value>mail</value>"),
        ("You can email me or Sarah, the email is", "<value>mail</value>"),
        ("The coffee chat is at three, so two hours later is", "<value>3+2=</value>"),
        ("一块儿学了 3 次，每次 45 分钟，一共", "<value>3*45=</value>"),
        ("今天比昨天高 10 华氏度，也就是", "<value>10°F</value>"),
        ("Accuracy is ±2°F, or about", "<value>2°F</value>"),
        ("箱子 12 英寸宽，高大概", "<value>12 inches</value>"),
        ("他 180 磅重，高大概", "<value>180 pounds</value>"),
    ])
    func whatIsntSureShowsNothing(_ typed: String, _ told: String) async { await Self.expect(nil, for: typed, told) }

    @Test(arguments: [
        ("268 三个人平摊，一人", "<value>268/3=</value>", "89.33"), ("The trail is 5 miles long, or about", "<value>5 miles</value>", " 8 km"),
        ("Bob isn't in, my email is", "<value>mail</value>", " li@example.com"), ("两块钱三个人分，每人 ¥", "<value>2/3=</value>", "0.67"),
        ("把简历发给我，邮箱是", "<value>mail</value>", "li@example.com"),
        ("你就发我的那个邮箱吧，地址是", "<value>mail</value>", "li@example.com"),
        ("You can send it to me, my email is", "<value>mail</value>", " li@example.com"),
        ("工资 8 千，十二个月一共", "<value>8000*12=</value>", "96000"),
        ("My rent is 3k a month, so a year is", "<value>3000*12=</value>", " 36000"),
        ("原价 300 打八折，到手", "<value>300*0.8=</value>", "240"),
        ("The bill is 50 plus 20% tip, so the total is", "<value>50*1.2=</value>", " 60"),
        ("今天最高 100 华氏度，也就是", "<value>100°F</value>", "37.8°C"),
        ("箱子 12 英寸宽，大概", "<value>12 inches</value>", "30.5 厘米"),
        ("I will recieve", "<fix>recieve→receive</fix><continuation> it.</continuation>", "recieve→receive it."),
    ])
    func anAnswerToTheQuestionShows(_ typed: String, _ told: String, _ shown: String) async { await Self.expect(shown, for: typed, told) }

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
            #expect(Self.shown(r.host.ghost) == shown, "shows \(r.host.ghost ?? "nothing")")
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

    @Test func aValueOfTextThatChangedMeanwhileStaysOut() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<value>480/3=</value>")
            r.start("总价 480 三个人平分每")
            r.host.type("人")
            r.pauseEnds()
            #expect(r.host.ghost == "160")
            r.host.document = "总价 600 三个人平分每人"
            r.clock.advance(1)
            r.host.press(InlineAnswerSessionTests.tab)
            #expect(r.host.document == "总价 600 三个人平分每人")
        }
    }

    @Test func aValueTypedHalfwayIsStillFinishedWithTab() async {
        await withInterfaceLanguage("zh-Hans") {
            let r = Self.rig("<value>480/3=</value>")
            r.start("总价 480 三个人平分每")
            r.host.type("人")
            r.pauseEnds()
            r.host.type("1")
            #expect(r.host.ghost == "60")
            r.take()
            #expect(r.host.document == "总价 480 三个人平分每人160")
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
