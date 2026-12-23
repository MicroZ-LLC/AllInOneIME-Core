import Foundation
import Testing
@testable import AllInOneIMECore

struct PromiseReminder079OrdinaryChineseAcceptanceTests {
    static let questions = [
        "我明天发给你吗", "我明天发给你吗？", "我明天发给你？", "我明天发给你?", "我明天发给你呢", "我明天下午3点打给你行吗",
        "我明天发给你好不好", "我明天要不要发给你", "我明天能不能晚点交", "我什么时候发给你，明天吗", "我明天发给你可以么？",
        "我明天下午3點發給你嗎", "我明天發給你呢？", "我下週三回覆你好嗎",
    ]

    static let negations = [
        "我明天不发给你", "我明天没法发给你", "我明天不能去开会", "我明天下午3点不过去了", "我周五前改不完", "我明天不会交报告",
        "我今晚没空回复你", "我明天别发了", "我后天无法参加会议", "我明天不發給你", "我明天沒辦法回覆你", "我週五不會交企劃書",
    ]

    static let otherPeople = [
        "你明天发给我", "你明天下午3点给我打电话", "他明天发给你", "她周五交方案", "他们下周三来开会", "我们俩谁明天去取文件",
        "请你明天发给我", "麻烦你周五前改好", "记得明天交报告", "小王明天发给你", "老板明天下午3点开会", "快递明天送到",
        "我希望你明天发给我", "我等你明天发给我", "你明天下午3點發給我", "他週五交企劃書", "請你明天回覆我",
        "大家周五前交周报", "明天下午3点开会",
    ]

    static let reported = [
        "他说我明天发给你", "她说：我明天下午3点发给你", "他说“我明天发给你”", "“我明天发给你”", "老板问我明天交不交",
        "邮件里写着「我周五付款」", "小李告诉我他明天回复", "他們說我明天發給你", "她說「我今晚回覆你」",
    ]

    static let past = [
        "我昨天发给你了", "我昨天下午3点发给他", "我上周五交了报告", "我前天给你打过电话", "我明天的票已经订了",
        "我已经约了明天开会", "我把明天的材料发给你了", "我今天早上9点发给他", "我昨天下午3點發給你了",
        "我上週五交了企劃書", "我已經把明天的資料傳給你了",
    ]

    static let conditions = [
        "如果我明天有空就发给你", "要是明天下雨我就打车过去", "如果周五前能做完，我发给你", "假如我明天到得早，我帮你占座",
        "若我明天出差，我提前发给你", "只要周五拿到数据，我就改好", "如果明天方便，我过去找你",
        "如果我明天有空就發給你", "要是週五前做完我就傳給你",
    ]

    static let states = [
        "我明天有空", "我明天生日", "我下周三在上海", "我明天休假", "我周末在家", "我今天下午很忙", "我明天是早班",
        "我下周一出差", "我今晚有个饭局", "我后天过生日", "我明天下午3点有个会", "我周五的航班", "我明天放假",
        "我明天有空嗎", "我下週三在台北", "我週末在家", "我明天生日，好开心",
    ]

    static let timeWithoutADeed = [
        "明天下午3点", "我明天", "我明天下午3点", "周五", "下周三见不到面", "今晚的月亮真圆", "明天天气很好", "周末快乐",
        "我明天下午3點", "我下週三",
    ]

    static let withoutATime = [
        "我发给你", "我马上发给你", "我一会儿发给你", "我等会儿回复你", "我稍后改好", "我回头打给你", "我尽快处理",
        "我有空就发给你", "我来处理", "我会改好的", "我發給你", "我馬上回覆你", "我晚点发", "你好", "收到，谢谢",
    ]

    static let notProse = [
        "https://example.com/我明天发给你", "www.example.com/周五", "// 我明天修好这个问题", "let 我 = \"明天发给你\"",
        "print(\"我明天发给你\")", "git commit -m \"我明天改好\"", "# 我周五交", "cd ~/我的文档/明天",
    ]

    @Test(arguments: questions + negations)
    func aQuestionOrANegationOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: otherPeople + reported)
    func anotherPersonsPromiseOrReportedSpeechOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: past + conditions)
    func thePastOrAConditionOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: states + timeWithoutADeed)
    func aStateOrATimeWithNoDeedOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: withoutATime + notProse)
    func aDeedWithNoTimeOrCodeOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: questions + negations + past + conditions + states)
    func theReaderDoesFindATimeSoItIsTheWordsThatStopIt(_ text: String) {
        #expect(PromiseReminder079.parse(text).due != nil)
    }
}
