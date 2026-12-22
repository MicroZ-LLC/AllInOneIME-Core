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

    static let colloquialAmounts: [Pair] = [
        Pair("人均一百五左右", "人均150左右"), Pair("人均一百五左右", "人均一百五十左右"), Pair("一共一百五块", "一共150块"),
        Pair("一共一百五块", "一共150元"), Pair("押金三千五", "押金3500"), Pair("押金三千五", "押金三千五百"),
        Pair("月薪两万三", "月薪23000"), Pair("月薪两万三", "月薪2.3万"), Pair("月薪两万三", "月薪两万三千"),
        Pair("尾款两千三百五", "尾款2350"), Pair("尾款2350", "尾款两千三百五十"), Pair("报名费两百五", "报名费250"),
        Pair("走了八百五十米", "走了850米"), Pair("走了八百五米", "走了850米"), Pair("预算一万二", "预算12000"),
        Pair("预算一万五", "预算1.5万"), Pair("首付五万八", "首付58000"), Pair("卖了九千九", "卖了9900"),
        Pair("融资一亿二", "融资1.2亿"), Pair("融资一亿二", "融资一亿两千万"), Pair("来了三百二", "来了320"),
        Pair("房间号是一百零五", "房间号是105"), Pair("一共三千零五元", "一共3005元"), Pair("一共两万零三百", "一共20300"),
        Pair("一共一百五十二个", "一共152个"),
    ]

    @Test(arguments: colloquialAmounts)
    func anAmountWithoutItsLastUnitIsTheSameAmount(_ pair: Pair) { Self.quiet(pair) }

    static let changedColloquialAmounts: [Changed] = [
        Changed("人均一百五", "人均160", "一百五", "150", "160"), Changed("人均一百五", "人均一百八", "一百五", "一百八"),
        Changed("人均150", "人均一百六", "150", "一百六"), Changed("人均一百五", "人均105", "一百五", "105"),
        Changed("编号一百零五", "编号150", "一百零五", "150"), Changed("押金三千五", "押金3050", "三千五", "3050"),
        Changed("押金三千五", "押金三千六", "三千五", "三千六"), Changed("月薪两万三", "月薪2300", "两万三", "2300"),
        Changed("月薪两万三", "月薪20300", "两万三", "20300"), Changed("尾款两千三百五", "尾款2305", "两千三百五", "2305"),
        Changed("尾款两千三百五", "尾款2530", "两千三百五", "2530"), Changed("预算一万二", "预算1.02万", "一万二", "1.02万"),
    ]

    @Test(arguments: changedColloquialAmounts)
    func aChangedColloquialAmountWarns(_ row: Changed) { Self.warns(row) }

    static let mixedDigitsAndUnits: [Pair] = [
        Pair("预算2万5千元", "预算25000元"), Pair("预算2万5千元", "预算2.5万元"), Pair("预算2万5千", "预算两万五千"),
        Pair("大约2万5", "大约25000"), Pair("收了3千5百元", "收了3500元"), Pair("收了3千5", "收了3500"),
        Pair("估值1亿2千万", "估值1.2亿"), Pair("1-2天能好", "一两天能好"), Pair("1到2天能好", "一两天能好"),
        Pair("2-3个人就够", "两三个人就够"), Pair("3-4次", "三四次"), Pair("买5-6个", "买五六个"),
    ]

    @Test(arguments: mixedDigitsAndUnits)
    func digitsWithChineseUnitsAndShortRangesNeverWarn(_ pair: Pair) { Self.quiet(pair) }

    static let changedMixedDigitsAndUnits: [Changed] = [
        Changed("预算2万5千元", "预算52000元", "2万5千", "52000"), Changed("预算2万5千元", "预算25500元", "2万5千", "25500"),
        Changed("收了3千5", "收了5300", "3千5", "5300"), Changed("一两天能好", "3-4天能好", "一两天", "3", "4"),
        Changed("1-2天能好", "两三天能好", "1", "2天", "两三"), Changed("两三个人就够", "4-5个人就够", "两三", "4", "5"),
    ]

    @Test(arguments: changedMixedDigitsAndUnits)
    func aChangedMixedAmountOrShortRangeWarns(_ row: Changed) { Self.warns(row) }

    static let changedRoundRanges: [Changed] = [
        Changed("来了三四百人", "来了五六百人", "三四百", "五六百"), Changed("花了两三千元", "花了五六千元", "两三千", "五六千"),
        Changed("大概二三十个", "大概四五十个", "二三十", "四五十"), Changed("预算七八万", "预算三四万", "七八万", "三四万"),
        Changed("来了三四百人", "来了三四千人", "三四百", "三四千"),
    ]

    @Test(arguments: changedRoundRanges)
    func aChangedRangeOfRoundNumbersWarns(_ row: Changed) { Self.warns(row) }

    static let sameRoundRanges: [Pair] = [
        Pair("来了三四百人", "大约来了三四百人"), Pair("花了两三千元", "花了两三千块"), Pair("大概二三十个", "二三十个左右"),
        Pair("预算七八万", "预算大约七八万元"),
    ]

    @Test(arguments: sameRoundRanges)
    func aRangeOfRoundNumbersKeptNeverWarns(_ pair: Pair) { Self.quiet(pair) }

    static let aBit: [Pair] = [
        Pair("你盯着点", "你盯紧一点"), Pair("进度盯着点", "进度请盯紧一点"), Pair("早一点来", "早点来"),
        Pair("明天早一点到", "明天早点到"), Pair("快一点走", "快点走"), Pair("快一点走", "赶快走"),
        Pair("晚一点再说", "稍后再说"), Pair("我有一点累", "我有点累"), Pair("我有一点累", "我稍微有些累"),
        Pair("一点都不难", "完全不难"), Pair("一点也不贵", "一点都不贵"), Pair("声音小一点", "请把声音调小些"),
        Pair("差一点迟到", "差点迟到"), Pair("便宜一点吧", "能否便宜些"), Pair("好一点了吗", "好些了吗"),
        Pair("路上小心一点", "路上小心"), Pair("注意点安全", "请注意一点安全"), Pair("懂一点日语", "略懂日语"),
        Pair("多穿一点", "多穿点"), Pair("这一点很重要", "这点很重要"), Pair("下午早一点出发", "下午早点出发"),
        Pair("3点开会，早一点到", "3点开会，请提前到"),
    ]

    @Test(arguments: aBit)
    func aLittleBitIsNoTime(_ pair: Pair) { Self.quiet(pair) }

    static let oneOClock: [Pair] = [
        Pair("下午一点开会", "下午1点开会"), Pair("下午一点开会", "13:00开会"), Pair("一点开会", "1点开会"),
        Pair("一点半出发", "1:30出发"), Pair("明天一点见", "明天1点见"), Pair("一点半出发", "1点30分出发"),
    ]

    @Test(arguments: oneOClock)
    func oneOClockWrittenAnotherWayNeverWarns(_ pair: Pair) { Self.quiet(pair) }

    static let changedOneOClock: [Changed] = [
        Changed("下午一点出发", "下午两点出发", "一点", "两点"), Changed("一点开会", "两点开会", "一点", "两点"),
        Changed("一点半到", "两点半到", "一点半", "两点半"), Changed("明天一点见", "明天两点见", "一点", "两点"),
        Changed("一点半到", "一点到", "一点半", "一点"), Changed("中午一点吃饭", "中午12点吃饭", "一点", "12点"),
        Changed("凌晨一点上线", "凌晨两点上线", "一点", "两点"), Changed("一点钟集合", "两点钟集合", "一点", "两点"),
        Changed("周五一点面试", "周五三点面试", "一点", "三点"), Changed("请在一点前交", "请在两点前交", "一点", "两点"),
        Changed("早一点来，下午一点开会", "早点来，下午两点开会", "一点", "两点"),
    ]

    @Test(arguments: changedOneOClock)
    func aChangedOneOClockStillWarns(_ row: Changed) { Self.warns(row) }

    static let fixedDayTypos: [Pair] = [
        Pair("See you on Wensday.", "See you on Wednesday."), Pair("Due Thrusday.", "Due Thursday."),
        Pair("Call me tommorow.", "Call me tomorrow."), Pair("Ship it on Wensday, please.", "Please ship it on Wednesday."),
    ]

    @Test(arguments: fixedDayTypos)
    func aFixedDayTypoNeverWarns(_ pair: Pair) {
        let warnings = RewriteCheck.compare(original: pair.first, rewrite: pair.second).warnings
        #expect(warnings.isEmpty, "\(pair): \(warnings)")
    }

    @Test func aMisspeltDayMovedToAnotherDayWarns() {
        Self.warns(Changed("See you on Wensday.", "See you on Thursday.", "Wensday", "Thursday"))
    }
}
