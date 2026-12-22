import Foundation
import Testing
@testable import AllInOneIMECore

struct RewriteCheckReviewAcceptanceTests {
    struct Pair: Sendable, CustomStringConvertible {
        var first: String
        var second: String
        init(_ first: String, _ second: String) { (self.first, self.second) = (first, second) }
        var description: String { "\(first) | \(second)" }
    }

    static func quiet(_ pair: Pair) {
        for (original, rewrite) in [(pair.first, pair.second), (pair.second, pair.first)] {
            let warnings = RewriteCheck.compare(original: original, rewrite: rewrite).warnings
            #expect(warnings.isEmpty, "\(original) → \(rewrite): \(warnings)")
        }
    }

    static let chineseCountsInDigits: [Pair] = [
        Pair("三位客人", "3位客人"), Pair("订了三张票", "订了3张票"), Pair("买了两件衣服", "买了2件衣服"), Pair("借了五本书", "借了5本书"),
        Pair("请看第三页", "请看第3页"), Pair("工资两万", "工资2万"), Pair("每周三次例会", "每周3次例会"),
        Pair("四台电脑坏了", "4台电脑坏了"), Pair("收到六条消息", "收到6条消息"), Pair("来了七名学生", "来了7名学生"),
        Pair("签了九份合同", "签了9份合同"), Pair("报告有十二页", "报告有12页"), Pair("看一下第二个方案", "看一下第2个方案"),
        Pair("会议室在第十层", "会议室在第10层"), Pair("这是第四次了", "这是第4次了"), Pair("点了八杯咖啡", "点了8杯咖啡"),
        Pair("门口停着两辆车", "门口停着2辆车"), Pair("奖金三万", "奖金3万"), Pair("融资五亿", "融资5亿"),
        Pair("每周两次培训", "每周2次培训"), Pair("一周五天上班", "一周5天上班"), Pair("每周四节课", "每周4节课"),
        Pair("我们一周三天在家办公", "我们一周3天在家办公"),
    ]

    @Test(arguments: chineseCountsInDigits)
    func aCountInDigitsNeverWarns(_ pair: Pair) { Self.quiet(pair) }

    static let oneAndHalves: [Pair] = [
        Pair("等了一个小时", "等了1个小时"), Pair("I'll be there in one hour.", "I'll be there in 1 hour."),
        Pair("Ship it in one week.", "Ship it in 1 week."), Pair("It takes one day.", "It takes 1 day."),
        Pair("Give me one minute.", "Give me 1 minute."), Pair("休息一天", "休息1天"),
        Pair("Come at half past three.", "Come at 3:30."), Pair("The call is at half past nine.", "The call is at 9:30."),
        Pair("Lunch at half past eleven.", "Lunch at 11:30."), Pair("等我半小时", "等我30分钟"), Pair("半个小时后出发", "30分钟后出发"),
        Pair("休息半小时", "休息三十分钟"), Pair("Back in half an hour.", "Back in 30 minutes."),
    ]

    @Test(arguments: oneAndHalves)
    func oneAndAHalfWrittenAsNumbersNeverWarn(_ pair: Pair) { Self.quiet(pair) }

    static let casual: [Pair] = [
        Pair("Didn't see it.", "I did not see it."), Pair("Doesn't work.", "It does not work."),
        Pair("Couldn't join.", "I could not join."), Pair("Wasn't me.", "It was not me."),
        Pair("Aren't you coming?", "Are you not coming?"), Pair("Hasn't arrived yet.", "It has not arrived yet."),
        Pair("Hadn't noticed.", "I had not noticed."), Pair("Shouldn't take long.", "It should not take long."),
        Pair("Wouldn't recommend it.", "I would not recommend it."), Pair("Weren't ready.", "We were not ready."),
        Pair("Isn't ready.", "It is not ready."), Pair("Haven't checked.", "I have not checked."),
        Pair("Mustn't forget.", "We must not forget."), Pair("Needn't reply.", "You need not reply."),
        Pair("OK. Doesn't matter.", "OK. It does not matter."), Pair("Didn’t get the file.", "I did not get the file."),
        Pair("Couldn’t open the link.", "I could not open the link."), Pair("Wasn’t sure.", "I was not sure."),
        Pair("Gonna be late.", "I am going to be late."), Pair("Wanna grab lunch?", "Do you want to grab lunch?"),
        Pair("Lemme check.", "Let me check."), Pair("Dunno yet.", "I do not know yet."),
        Pair("Gotta run.", "I have got to run."), Pair("Kinda busy today.", "Somewhat busy today."),
        Pair("Sorry, Gonna miss the call.", "Sorry, I am going to miss the call."),
    ]

    @Test(arguments: casual)
    func contractionsAndSlangAreNoNames(_ pair: Pair) { Self.quiet(pair) }

    struct Changed: Sendable, CustomStringConvertible {
        var original: String
        var rewrite: String
        var mentions: [String]
        init(_ original: String, _ rewrite: String, _ mentions: String...) {
            (self.original, self.rewrite, self.mentions) = (original, rewrite, mentions)
        }
        var description: String { "\(original) → \(rewrite)" }
    }

    static func warns(_ row: Changed) {
        let warnings = RewriteCheck.compare(original: row.original, rewrite: row.rewrite).warnings.filter { $0.kind != .name }
        let said = warnings.map { "\($0.before ?? "") \($0.after ?? "")" }.joined(separator: " ")
        #expect(row.mentions.contains { said.localizedCaseInsensitiveContains($0) }, "\(row): \(warnings)")
    }

    static let relativeDays: [Changed] = [
        Changed("明天交报告", "后天交报告", "明天", "后天"), Changed("See you tomorrow.", "See you today.", "tomorrow", "today"),
        Changed("今晚8点开会", "明晚8点开会", "今晚", "明晚"), Changed("昨天发的", "前天发的", "昨天", "前天"),
        Changed("今天下班前给你", "明天下班前给你", "今天", "明天"), Changed("后天出差", "大后天出差", "后天"),
        Changed("今早到的", "昨早到的", "今早", "昨早"), Changed("I sent it yesterday.", "I sent it today.", "yesterday", "today"),
        Changed("Call me tonight.", "Call me tomorrow night.", "tonight", "tomorrow"),
    ]

    @Test(arguments: relativeDays)
    func aChangedRelativeDayWarns(_ row: Changed) { Self.warns(row) }

    static let weeks: [Changed] = [
        Changed("下周五交", "周五交", "下周", "周五"), Changed("上周三开过会", "周三开过会", "上周", "周三"),
        Changed("下星期一见", "星期一见", "下星期", "星期一"), Changed("周四提交", "下周四提交", "周四"),
    ]

    @Test(arguments: weeks)
    func aDroppedOrAddedWeekWarns(_ row: Changed) { Self.warns(row) }

    static let timesTakenAsNumbers: [Changed] = [
        Changed("3点出发", "3天后出发", "3点", "3天"), Changed("明天3点开会，来5个人", "明天5点开会，来3个人", "点"),
        Changed("4点集合", "4天后集合", "4点", "4天"), Changed("周五10点开会，订6张票", "周五6点开会，订10张票", "点"),
    ]

    @Test(arguments: timesTakenAsNumbers)
    func aTimeIsNotKeptByABareNumber(_ row: Changed) { Self.warns(row) }

    static let currencies: [Changed] = [
        Changed("报价100美元", "报价100元", "美元", "元"), Changed("报价100欧元", "报价100美元", "欧", "美"),
        Changed("收费500英镑", "收费500元", "英镑", "500"), Changed("价格200日元", "价格200元", "日元", "200"),
        Changed("租金300港币", "租金300元", "港", "300"), Changed("It is 50 euros.", "It is 50 dollars.", "euro", "dollar"),
        Changed("We paid 30 yuan.", "We paid 30 dollars.", "yuan", "dollar"),
    ]

    @Test(arguments: currencies)
    func aChangedCurrencyWarns(_ row: Changed) { Self.warns(row) }

    static let units: [Changed] = [
        Changed("跑了5公里", "跑了5米", "公里", "米"), Changed("The file is 10 MB.", "The file is 10 GB.", "MB", "GB"),
        Changed("They raised $5M.", "They raised $5B.", "5M", "5B"), Changed("重3公斤", "重3克", "公斤", "克"),
        Changed("It is 8 km away.", "It is 8 miles away.", "km", "mile"), Changed("运了2吨", "运了2公斤", "吨", "公斤"),
        Changed("加500毫升水", "加500升水", "毫升", "升"), Changed("Limit is 20 KB.", "Limit is 20 MB.", "KB", "MB"),
    ]

    @Test(arguments: units)
    func aChangedUnitWarns(_ row: Changed) { Self.warns(row) }

    static let halves: [Changed] = [
        Changed("开了两个半小时", "开了两个小时", "半"), Changed("做了一年半", "做了一年", "半"),
        Changed("请假三天半", "请假三天", "半"), Changed("花了两个半月", "花了两个月", "半"),
        Changed("需要四个小时", "需要四个半小时", "半"), Changed("住了两年", "住了两年半", "半"),
    ]

    @Test(arguments: halves)
    func aDroppedOrAddedHalfWarns(_ row: Changed) { Self.warns(row) }

    static let chineseCounts: [Changed] = [
        Changed("三张票", "四张票", "三", "四"), Changed("两位客人", "三位客人", "两", "三"), Changed("打八折", "打九折", "八", "九"),
        Changed("看第三页", "看第四页", "三", "四"), Changed("在三楼", "在四楼", "三", "四"), Changed("涨到两万", "涨到三万", "两", "三"),
        Changed("借五本书", "借六本书", "五", "六"), Changed("退两件", "退三件", "两", "三"), Changed("打七折", "打五折", "七", "五"),
        Changed("他是第二名", "他是第三名", "二", "三"), Changed("装四台", "装五台", "四", "五"),
        Changed("奖金三万", "奖金五万", "三", "五"), Changed("签两份合同", "签三份合同", "两", "三"),
    ]

    @Test(arguments: chineseCounts)
    func aChangedChineseCountWarns(_ row: Changed) { Self.warns(row) }

    static let letterAndDigit: [Changed] = [
        Changed("Q3的目标", "Q4的目标", "3", "4"), Changed("这是P0问题", "这是P1问题", "0", "1"),
        Changed("用A4纸打印", "用A3纸打印", "4", "3"), Changed("The H1 plan is ready.", "The H2 plan is ready.", "1", "2"),
        Changed("从B2出口走", "从B3出口走", "2", "3"), Changed("Ping me about the M2 milestone.", "Ping me about the M3 milestone.", "2", "3"),
    ]

    @Test(arguments: letterAndDigit)
    func aChangedDigitAfterALetterWarns(_ row: Changed) { Self.warns(row) }

    static let harmlessTwins: [Pair] = [
        Pair("明天交报告", "明日交报告"), Pair("今天下班前给你", "今日下班前给你"), Pair("昨天发的", "昨日发的"),
        Pair("See you tomorrow.", "See you tmrw."), Pair("今晚8点开会", "今天晚上8点开会"), Pair("明晚见", "明天晚上见"),
        Pair("下周五交", "下星期五交"), Pair("本周三开会", "这周三开会"), Pair("上周三开过会", "上星期三开过会"),
        Pair("3点出发", "三点出发"), Pair("明天3点开会，来5个人", "明天三点开会，来五个人"),
        Pair("报价100元", "报价100块"), Pair("一共100元", "一共100块钱"), Pair("报价100美元", "报价100美金"),
        Pair("报价100欧元", "报价€100"), Pair("收费500英镑", "收费£500"), Pair("It costs $50.", "It costs 50 dollars."),
        Pair("跑了5公里", "跑了5 km"), Pair("The file is 10 MB.", "The file is 10MB."), Pair("重3公斤", "重3 kg"),
        Pair("开了两个半小时", "开了2.5小时"), Pair("做了一年半", "做了1.5年"), Pair("花了两个半月", "花了2.5个月"),
        Pair("三张票", "3张票"), Pair("打八折", "打8折"), Pair("看第三页", "看第3页"), Pair("在三楼", "在3楼"), Pair("涨到两万", "涨到2万"),
        Pair("Q3的目标", "Q3 的目标"), Pair("这是P0问题", "这是 P0 级问题"), Pair("用A4纸打印", "请用 A4 纸打印"),
    ]

    @Test(arguments: harmlessTwins)
    func theSameFactRewrittenStaysQuiet(_ pair: Pair) { Self.quiet(pair) }
}
