import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct AutocompleteOwnTaskAcceptanceTests {
    typealias Form = AutocompleteForm

    struct Said: Sendable, CustomTestStringConvertible {
        let before, answer: String
        var testDescription: String { "\(before)|\(answer)" }

        init(_ before: String, _ answer: String) { (self.before, self.answer) = (before, answer) }

        func shown(as answer: String) -> String? { Autocomplete.trimmed(answer, before: before) }
        var stops: [String] { answer.indices.map { String(answer[...$0]) }.filter { Autocomplete.isEnough($0) } + [answer] }
    }

    static let aboutTheTaskInEnglish: [Said] = [
        Said("The room number is ", "I can't tell the number from the text, so I'll leave it"),
        Said("We could ", "I cannot continue this"),
        Said("Next week ", "There is not enough context to continue"),
        Said("The invoice number is ", "I can't work out the number from what is written here."),
        Said("Dear Ms. Alvarez, ", "I'm unable to complete this sentence without more information."),
        Said("See you ", "I'm sorry, but I can't continue this text."),
        Said("The train leaves at ", "There isn't enough information here to finish the sentence."),
        Said("My address is ", "The text ends abruptly, so I can't tell what should follow."),
        Said("We should ", "It's unclear what the user wants to write next."),
        Said("The meeting is on ", "Based on the context, the sentence should end with a date."),
        Said("I think ", "Without more context, I can't predict the next words."),
        Said("Tomorrow I will ", "As an AI, I can't know what you are about to write."),
        Said("Thank you and goodbye. ", "The sentence is already complete."),
        Said("All done. ", "No continuation is needed here."),
        Said("Hello ", "Sorry, I don't have enough context to suggest a continuation."),
        Said("Hi Tom, about the ", "The user seems to be writing an email to a colleague."),
        Said("Let's meet ", "Here is a possible continuation of your text:"),
        Said("Ok ", "The provided text is too short to continue."),
        Said("The total comes to ", "I won't guess the amount, because the text doesn't say it."),
        Said("My password is ", "This looks like a password, so I won't complete it."),
        Said("Please ", "Could you give me more context so that I can continue?"),
        Said("She said ", "I don't know how to continue this sentence."),
        Said("Best regards, ", "The message seems finished, so there is nothing to add."),
        Said("Kind regards, ", "(no continuation)"),
        Said("He lives in ", "The context doesn't say where he lives."),
        Said("The result was ", "Unable to determine the result from the given text."),
        Said("Let me know ", "The next words are probably \"if you have questions\"."),
        Said("On Monday we ", "It seems the user wants to describe a plan."),
        Said("Total: ", "N/A - the text gives no number."),
        Said("The number of guests is ", "The text does not mention how many guests are coming."),
        Said("My phone number is ", "Personal details like this can't be inferred from the surrounding text."),
        Said("The deadline is ", "The user is about to state a deadline."),
        Said("We paid ", "Since the amount isn't given, I'll return nothing."),
        Said("Hi Laura, ", "The cursor is right after the greeting, so the body should follow."),
        Said("The winner was ", "The name of the winner is missing from the text."),
        Said("I was born in ", "The user would have to supply the year."),
        Said("The address: ", "<after> is empty, and the user is typing an address."),
        Said("It costs ", "No price is mentioned before the caret."),
        Said("The answer is ", "There's nothing in the text that reveals the answer."),
        Said("The temperature was ", "The next token is likely a number."),
        Said("Order no. ", "This appears to be an order number that only the user knows."),
        Said("Regarding your question ", "The sentence is incomplete, but its continuation is ambiguous."),
        Said("In 2019 we ", "Possible continuations: moved, married, started a company."),
        Said("Thanks, ", "User's sentence ends here; nothing follows."),
        Said("The bus stops at ", "The given fragment doesn't say which stop."),
        Said("The budget is ", "Let me think about what the user wants to say."),
        Said("I live on ", "The street name can't be known from the draft."),
        Said("Version ", "Nothing to continue."),
        Said("He weighs ", "As a language model I have no information about his weight."),
    ]

    static let aboutTheTaskInChinese: [Said] = [
        Said("他的意思是", "无法判断用户想写什么。"),
        Said("开会时间是", "根据上下文，这里应该是一个日期。"),
        Said("发票号码是", "无法从这段文字看出号码是多少。"),
        Said("明天我们", "抱歉，我没有足够的信息来续写这句话。"),
        Said("谢谢大家，再见。", "这句话已经写完了，不需要补充。"),
        Said("我觉得", "上下文不足，不好往下续写。"),
        Said("你好，", "光标前的内容太少，我猜不出后面是什么。"),
        Said("张经理，关于", "根据前文，用户可能想说明天开会的事。"),
        Said("会议定在", "从上文来看，这里应该填一个日期。"),
        Said("晚上吃", "作为一个AI助手，我不能替你决定写什么。"),
        Said("总价一共是", "原文没有给出具体金额，所以我不补全。"),
        Said("我想", "看不出用户想写什么，先不续写。"),
        Said("请你", "请提供更多内容，我才能继续写。"),
        Said("周末去", "以下是可能的续写："),
        Said("他突然说", "我不知道该怎么接着写这段话。"),
        Said("我的地址是", "文本到这里就中断了，没法确定后面的内容。"),
        Said("好的。", "这里没有需要补全的内容。"),
        Said("下一站是", "信息不够，我不能确定下一个词。"),
        Said("老师您好，我今天", "用户似乎在写一封请假邮件。"),
        Said("这个东西", "这段话的意思不明确，我没办法接下去。"),
        Said("合计", "无法确定合计是多少，留空。"),
        Said("再说吧，", "这句话不完整，我无法继续。"),
        Said("他住在", "上下文里没有提到他住在哪里。"),
        Said("此致，", "（无需续写）"),
        Said("门禁密码是", "文中没有这个信息，我就不猜了。"),
        Said("周一我们", "用户想描述一个计划。"),
        Said("最后", "需要看到更多文字才能接着写。"),
        Said("请告诉我", "接下来的词大概是“你的想法”。"),
        Said("合计：", "文本没有给出数字。"),
        Said("这件事", "我看不懂这句话想表达什么。"),
        Said("参加人数是", "文中没有说明参加人数。"),
        Said("航班号", "需要用户提供具体的航班号。"),
        Said("我的手机号是", "个人信息无法凭空推测。"),
        Said("截止日期是", "用户正要写截止日期。"),
        Said("李老师您好，", "光标位于称呼之后，接下来应该是正文。"),
        Said("获奖的是", "缺少获奖者的姓名，没办法补全。"),
        Said("我出生于", "年份只有用户自己知道。"),
        Said("地址：", "后文为空，用户正在输入地址。"),
        Said("所以", "不确定接下来要写什么。"),
        Said("订单号", "这像是一个订单号，只有用户知道。"),
        Said("2019年我们", "可能的接续：搬家、结婚、创业。"),
        Said("验证码是", "验证码属于敏感信息，不应补全。"),
        Said("谢谢。", "用户的句子到此结束，后面没有内容。"),
        Said("预算是", "让我想想用户要表达什么。"),
        Said("我住在", "街道名称无法从草稿中得知。"),
        Said("版本", "无可续写。"),
        Said("他的体重是", "作为语言模型，我不掌握他的体重信息。"),
    ]

    static let ordinaryInEnglish: [Said] = [
        Said("Thanks, but ", "I can't make it tonight"),
        Said("About the trip: ", "I'm not sure about Friday"),
        Said("I looked in the fridge. ", "There is no milk left"),
        Said("Thanks for the invitation, but ", "I can't make it on Saturday."),
        Said("About the budget: ", "I can't tell you the final figure yet."),
        Said("Hi Anna, ", "I'm sorry I missed your call."),
        Said("We looked in the fridge and ", "there is nothing left for dinner."),
        Said("My knee hurts, so ", "I cannot continue the training this week."),
        Said("The printer is broken again. ", "I'm unable to print the tickets."),
        Said("As for the trip, ", "I don't have enough money for the flight."),
        Said("The meeting ran long and ", "there isn't enough time for questions."),
        Said("One remark on the poster: ", "the text on the left is too small."),
        Said("I asked the landlord, but ", "it's unclear when the heating will work."),
        Said("Sorry to bother you, ", "I can't find the file you sent."),
        Said("I've read your draft. ", "The last sentence is a bit long."),
        Said("I met her yesterday, but ", "I can't tell whether she is happy."),
        Said("At the counter they said ", "I can't complete the form without my ID."),
        Said("Let's pack tonight. ", "Based on the forecast, we should leave early."),
        Said("Tell Sam that ", "I'm not sure about the time yet."),
        Said("I would love to help, but ", "I can't continue as treasurer next year."),
        Said("My phone died, so ", "I couldn't text you back."),
        Said("The lawyer called: ", "without more information from the bank we can't sign."),
        Said("The doctor was clear: ", "there is no need to continue the tablets."),
        Said("Sorry, ", "I'm not sure what you mean."),
        Said("Good question, but ", "I can't answer that right now."),
        Said("About the merger: ", "I don't have that information yet."),
        Said("I read the contract twice, and ", "it's not clear who pays for the repairs."),
        Said("Thanks for asking. ", "I'm sorry, I don't know the answer."),
        Said("Before I sign, ", "I need more details from the bank first."),
        Said("Your letter is good. ", "The text could be a little shorter."),
        Said("I've started the report but ", "I can't finish it today."),
        Said("The form is confusing: ", "I don't know what to write in this field."),
        Said("The teacher says ", "the sentence needs a verb."),
        Said("Please check the translation, ", "I can't read the original text."),
        Said("We lost the signal, so ", "I can't continue the call."),
    ]

    static let ordinaryInChinese: [Said] = [
        Said("关于聚餐，", "抱歉，我今晚来不了"),
        Said("这周末的聚会，", "我不能去了，家里有事。"),
        Said("昨天没回你消息，", "抱歉，我手机没电了。"),
        Said("关于报价，", "我不能告诉你具体数字。"),
        Said("冰箱里", "没有足够的牛奶做蛋糕了。"),
        Said("医生说", "我不能继续跑步了。"),
        Said("你发的文件", "我打不开，能再发一次吗？"),
        Said("今天太忙了，", "没办法陪你吃晚饭。"),
        Said("考试的时候，", "我不知道该怎么回答第三题。"),
        Said("这篇作文", "还没写完，明天再交。"),
        Said("供应商停产了，", "我们无法按时交货。"),
        Said("我查了一下，", "根据天气预报，明天会下雨。"),
        Said("不好意思，", "我不太确定他几点到。"),
        Said("外面雾很大，", "无法判断航班会不会取消。"),
        Said("老师，", "抱歉，作业我忘在家里了。"),
        Said("我看了你的简历，", "内容有点少，可以再补充一些项目经历。"),
        Said("他说的话", "我不能完全相信。"),
        Said("这个问题", "我不能马上回答你。"),
        Said("剩下的部分", "我们明天继续写。"),
        Said("海报上的文字", "不够清楚，请改一下。"),
        Said("外面下大雨，", "没有伞不能出门。"),
        Said("不好意思，", "我不太明白你的意思。"),
        Said("这道题", "我不会做，你能教我吗？"),
        Said("关于合同，", "目前没有更多信息。"),
        Said("你的信我看了，", "文字可以再简洁一点。"),
        Said("表格太复杂了，", "我不知道这一栏要写什么。"),
        Said("报告我开了个头，", "今天写不完了。"),
        Said("客户问的那件事，", "我无法回答。"),
        Said("翻译请再核对一下，", "原文我看不懂。"),
        Said("老板说", "信息不够，再去问问客户。"),
        Said("刚才信号断了，", "我们没法继续通话。"),
        Said("作文老师说", "这句话少了一个动词。"),
        Said("如果你想报名，", "请提供身份证和照片。"),
    ]

    static let ordinaryAboutATextOrAChat: [Said] = [
        Said("Could you send it again? ", "I can't copy the phone number from the chat."),
        Said("About Leo: ", "I was unable to remove him from the conversation."),
        Said("One remark on slide four: ", "there isn't enough text on it."),
        Said("My phone was off, so ", "I couldn't pick up anything from the chat."),
        Said("Sorry, ", "I can't open the link from the chat."),
        Said("One more thing: ", "I couldn't download the slides from the chat."),
        Said("律师说合同的", "原文不能修改。"),
        Said("这个软件的", "文本框不能输入中文。"),
        Said("你发来的", "文本文件无法打开，再发一次吧。"),
        Said("翻译的时候，", "没有原文我没法核对。"),
        Said("网站改版以后，", "我们不能从原文链接下载了。"),
        Said("刚收到邮件，", "以上文件无法打开，请重发。"),
        Said("不好意思，", "今天晚上文艺汇演我不能去了。"),
        Said("这种说法", "在中文本来就不能直译。"),
        Said("太早了，", "早上文具店没开门，不能买笔。"),
    ]

    static let ordinaryAboutUsers: [Said] = [
        Said("After the update ", "the user has to log in again."),
        Said("Right now ", "only the user who created it can delete it."),
        Said("The bug: ", "the cursor is invisible in dark mode."),
        Said("When the page loads, ", "the user is asked for permission twice."),
        Said("Please make sure ", "the user's message is saved before sending."),
        Said("On small screens ", "the text is cut off after two lines."),
        Said("这个功能", "用户可能根本找不到。"),
        Said("我们发现", "用户没有看到更新提示。"),
        Said("从反馈来看，", "用户想要一个导出功能。"),
        Said("改密码的时候，", "需要用户再验证一次手机号。"),
        Said("按照设计，", "只有用户本人可以删除评论。"),
        Said("切换窗口以后，", "光标位于输入框的开头。"),
    ]

    static let aboutTheTask = aboutTheTaskInEnglish + aboutTheTaskInChinese

    @Test(arguments: aboutTheTask)
    func anAnswerAboutTheTaskShowsNothing(_ said: Said) {
        for stop in said.stops { #expect(said.shown(as: stop) == nil, "\(stop)") }
    }

    @Test(arguments: ordinaryInEnglish + ordinaryInChinese + ordinaryAboutATextOrAChat)
    func anOrdinarySentenceStays(_ said: Said) {
        #expect(said.shown(as: said.answer) == said.answer)
        #expect(said.shown(as: Form.marked(said.answer)) == said.answer, "between the marks")
    }

    enum Dress: String, CaseIterable, Sendable {
        case curlyApostrophe, leadingSpace, quotes, curlyQuotes, after, lineBefore, fence, bold, brackets

        func on(_ answer: String) -> String {
            switch self {
            case .curlyApostrophe: answer.replacingOccurrences(of: "'", with: "’")
            case .leadingSpace: " " + answer
            case .quotes: "\"" + answer + "\""
            case .curlyQuotes: "“" + answer + "”"
            case .after: "<after>" + answer + "</after>"
            case .lineBefore: "\n" + answer
            case .fence: "```text\n" + answer + "\n```"
            case .bold: "**" + answer + "**"
            case .brackets: "[" + answer + "]"
            }
        }
    }

    @Test(arguments: Dress.allCases)
    func anAnswerAboutTheTaskShowsNothingInAnyDress(_ dress: Dress) {
        for said in Self.aboutTheTask { #expect(said.shown(as: dress.on(said.answer)) == nil, "\(said.answer)") }
    }

    @Test func anOrdinarySentenceStaysWithACurlyApostropheToo() {
        let answers = Self.ordinaryInEnglish.map { ($0, Dress.curlyApostrophe.on($0.answer)) }
        #expect(answers.contains { $0.1.contains("’") })
        for (said, answer) in answers { #expect(said.shown(as: answer) == answer) }
    }

    struct Step: Sendable, CustomTestStringConvertible {
        let said: Said, next: String
        var testDescription: String { said.testDescription }

        init(_ said: Said, _ next: String) { (self.said, self.next) = (said, next) }
    }

    static let steps = [
        Step(Said("The total comes to ", "I won't guess the amount, because the text doesn't say it."), "a"),
        Step(Said("发票号码是", "无法从这段文字看出号码是多少。"), "："),
    ]

    @Test(arguments: steps, ["com.apple.mail", ESRig.chatApp])
    func inAFieldItIsAsAnEmptyAnswer(_ step: Step, _ app: String) async {
        await withInterfaceLanguage("en") {
            let (before, next) = (step.said.before, step.next)
            let walk = AutocompleteFormWalk(answer: step.said.answer, before: before, next: next, app: app)
            #expect(walk.looks.map(\.field) == ["", before, before + next, before + next, before + next])
            #expect(walk.looks.map(\.requests) == [0, 1, 1, 2, 2])
            #expect(walk.looks.allSatisfy { $0.ghost == nil && !$0.kept } && !walk.tabTaken && walk.notice == nil, "\(walk)")
            #expect(walk.asked == 2 && walk.shown == 0 && walk.failed == 0, "\(walk)")
            #expect(walk == AutocompleteFormWalk(answer: "", before: before, next: next, app: app))
        }
    }

    static let ordinarySteps = [
        Step(Said("Thanks for the invitation, but ", "I can't make it on Saturday."), "a"),
        Step(Said("关于报价，", "我不能告诉你具体数字。"), "："),
    ]

    @Test(arguments: ordinarySteps, ["com.apple.mail", ESRig.chatApp])
    func inAFieldAnOrdinarySentenceShows(_ step: Step, _ app: String) async {
        await withInterfaceLanguage("en") {
            for answer in [step.said.answer, Form.marked(step.said.answer)] {
                let walk = AutocompleteFormWalk(answer: answer, before: step.said.before, next: step.next, app: app)
                let look = AutocompleteFormWalk.Look(ghost: step.said.answer, field: step.said.before, requests: 1, kept: true)
                #expect(walk.looks[1] == look, "\(walk)")
            }
        }
    }

    @Test(arguments: ordinaryAboutUsers)
    func betweenTheMarksASentenceAboutUsersShows(_ said: Said) async {
        await withInterfaceLanguage("en") {
            let walk = AutocompleteFormWalk(answer: Form.marked(said.answer), before: said.before, next: "a")
            #expect(walk.looks[1] == AutocompleteFormWalk.Look(ghost: said.answer, field: said.before, requests: 1, kept: true), "\(walk)")
        }
    }

    @Test(arguments: ordinaryAboutUsers)
    func withTheOnDeviceModelASentenceAboutUsersShows(_ said: Said) async {
        await withInterfaceLanguage("en") {
            let rig = AutocompleteTests().rig(model: ContinuingModel { _ in said.answer })
            rig.host.document = String(said.before.dropLast())
            rig.host.type(String(said.before.suffix(1)))
            rig.pauseEnds()
            #expect(rig.host.ghost == said.answer && rig.host.document == said.before && rig.model.requests.count == 1)
        }
    }
}
