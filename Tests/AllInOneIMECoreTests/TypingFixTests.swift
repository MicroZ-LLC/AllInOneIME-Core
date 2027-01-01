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
        ("总价 480 三个人平分每人", "<value>480/3=</value>"), ("把简历发给我，邮箱是", "<value>mail</value>"),
        ("The trail is 5 miles long, or about", "<value>5 miles</value>"), ("老板的邮箱是", "<value>mail</value><continuation>boss@example.com</continuation>"),
        ("Can you send me the lates", "<fix>lates→latest</fix><continuation> version?</continuation>"),
    ])
    func whatTheMacDoesNotAnswerItselfShowsNothing(_ typed: String, _ told: String) async { await Self.expect(nil, for: typed, told) }

    @Test(arguments: [
        ("发到我油箱：", "<fix>油箱→邮箱</fix>", "油箱→邮箱 li@example.com"), ("发到我油箱：", "<fix>油箱→邮箱</fix><value>link</value>", "油箱→邮箱 li@example.com"),
        ("老板的油箱是", "<fix>油箱→邮箱</fix><value>mail</value>", "油箱→邮箱"),
        ("您发给我的油箱是", "<fix>油箱→邮箱</fix><value>mail</value>", "油箱→邮箱"),
        ("一共480元，没人480/3=", "<fix>没人→每人</fix><continuation>200</continuation>", "没人→每人160"),
        ("三个人一共480元，没人", "<fix>没人→每人</fix><value>480/3=</value>", "没人→每人"),
        ("I will recieve", "<fix>recieve→receive</fix><continuation> it.</continuation>", "recieve→receive it."),
    ])
    func behindAFixComesWhatTheMacAnswersItself(_ typed: String, _ told: String, _ shown: String) async {
        await Self.expect(shown, for: typed, told)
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
