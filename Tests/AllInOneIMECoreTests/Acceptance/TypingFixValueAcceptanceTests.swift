import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

enum ToldValues {
    static func ghost(
        _ typed: String, _ told: String, language: String? = nil, region: String = "CN", withRates: Bool = false
    ) async -> String? {
        let language = language ?? (typed.containsHan ? "zh-Hans" : "en")
        return await withInterfaceLanguage(language) {
            let place = InlineAnswer.Place(timeZone: TimeZone(identifier: "Asia/Shanghai") ?? .gmt, region: region)
            let r = TypingFixPauses.rig(
                told, account: "li@example.com", change: { $0.uiLanguage = language }, services: { $0.inlineAnswerPlace = { place } })
            if withRates {
                let rates = CurrencyRatesStore(file: nil) { InlineAnswerMoreKindsTests.rates }
                r.host.session.services.currencyRates = rates
                rates.wanted {}
                r.host.settle(timeout: 10) { rates.current(now: Platform.current.clock.now) != nil }
            }
            r.start(String(typed.dropLast()))
            r.host.type(String(typed.suffix(1)))
            r.pauseEnds()
            #expect(r.model.requests.count == 1, "\(typed) wasn't asked about")
            return TypingFixPauses.told(r)
        }
    }

    static func expectNothing(
        _ typed: String, _ value: String, withRates: Bool = false, sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let shown = await ghost(typed, "<value>\(value)</value>", withRates: withRates)
        #expect(shown == nil, "\(typed) + \(value) shows \(shown ?? "")", sourceLocation: sourceLocation)
    }

    static func expect(
        _ whole: String, _ typed: String, _ value: String, language: String? = nil, region: String = "CN", withRates: Bool = false,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        let shown = await ghost(typed, "<value>\(value)</value>", language: language, region: region, withRates: withRates)
        #expect(shown == whole, "\(typed) + \(value) shows \(shown ?? "nothing")", sourceLocation: sourceLocation)
    }
}

@Suite(.serialized) struct TypingFixValueAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        ("我三天前就交了，也就是", "in 3 days"), ("我们两周后交初稿，即", "in 2 weeks"), ("We ship in two weeks, so on", "in 2 weeks"),
        ("北京时间下午三点的会，纽约那边是", "3pm EST"), ("他们纽约下午两点开始，我们这儿就是", "2pm EST"), ("The call is at 9am in Tokyo, so for me it's", "9am JST"),
        ("早上九点到下午六点，午休半小时，实际上班", "9am-6pm"), ("It runs from 9:30 to 11:15, so it lasts", "9:30-11:15"),
        ("时间戳是 1735689600，也就是", "1735689600"),
    ])
    func daysTimesAndLengthsAreNeverFilledIn(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("柏林下午四点的会，换成伦敦那边是", "<value>4pm CET</value><continuation>下午三点。</continuation>"),
        ("I was in from 9:15 to 17:50, a total of", "<continuation> 8 hours.</continuation><value>9:15-17:50</value>"),
        ("老板的邮箱是", "<value>mail</value><continuation>boss@example.com</continuation>"),
        ("他身高六英尺两英寸，也就是", "<value>6 feet</value><continuation>1.83 米。</continuation>"),
        ("今天的气温大概", "<value>the weather</value><continuation>二十度。</continuation>"),
    ])
    func theModelsWordsBesideAValueNotFilledIn(_ typed: String, _ told: String) async {
        let shown = await T.ghost(typed, told)
        #expect(shown == nil, "shows \(shown ?? "")")
    }

    @Test func aFixBesideAValueNotFilledInStandsAlone() async {
        let shown = await T.ghost(
            "我们三天后在见，也就是", "<fix>在见→再见</fix><value>in 3 days</value><continuation>周日。</continuation>")
        #expect(shown == nil || shown == "在见→再见", "shows \(shown ?? "")")
    }

    @Test(arguments: [("I'll see you ther", "ther→the"), ("I sent it to everyon", "everyon→everyone")])
    func aWordStillBeingTypedIsNoSlip(_ typed: String, _ fix: String) async {
        let shown = await T.ghost(typed, "<fix>\(fix)</fix>")
        #expect(shown == nil, "shows \(shown ?? "")")
    }

    @Test func oddValuesShowNothing() async {
        let odd = [
            "in 0 days", "in 99999999999999999999 days", "25:99-30:00", "9:30-", "-", "=", "/0=", "1/0=", "10^400=", "0/0=", "(((((1+1=",
            String(repeating: "(", count: 5000) + "1=", "PST", "USD to CNY", "0 USD to CNY", "300 USD to", "300 XXX to CNY", "300 to CNY",
            "1e5 miles", "٣ miles", "0 miles", "miles", "°F", "🙂", "mail link", "Mail", "→", "\u{0}", " ",
        ]
        for value in odd { await T.expectNothing("还有 300 就到了，也就是", value, withRates: true) }
    }

    @Test(arguments: [
        ("The trail is 5 miles long, or about", "5 miles", " 8 km"), ("The bill is 480 for three, so each pays", "480/3=", " 160"),
        ("The camera is 300 USD, or about", "300 USD to CNY", " ≈ ¥2,100"),
    ])
    func anEnglishTextGetsAnEnglishValue(_ typed: String, _ value: String, _ whole: String) async {
        for language in ["zh-Hans", "zh-Hant", "en"] { await T.expect(whole, typed, value, language: language, withRates: true) }
    }

    @Test(arguments: [
        String(repeating: "五英里", count: 500), String(repeating: "5 miles ", count: 187), String(repeating: "a", count: 1490) + " 5 miles",
        String(repeating: "300 美元 ", count: 250), String(repeating: "1", count: 1490) + " USD", String(repeating: "一", count: 1490) + "英里",
        String(repeating: "👨‍👩‍👧‍👦米", count: 750), String(repeating: "usd ", count: 370), "", "米", "$", "e\u{301}磅", "\u{200D}元",
    ])
    func aLongOrOddLineIsReadFast(_ line: String) {
        let took = ContinuousClock().measure {
            _ = ToldMeasure(line: line).holds("9.99 km")
            _ = ToldMoney(line: line, ownCurrency: "CNY").holds("301 USD to CNY")
            _ = MailOwner.isTheUser(in: line)
        }
        #expect(took < .seconds(2), "\(line.prefix(8)), \(line.count) characters, took \(took)")
    }
}

@Suite(.serialized) struct TypingFixSumAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        ("今年 320 万，去年 256 万，同比涨了", "(320-256)/256="), ("120 个访客 6 个下单，转化率是", "6/120="), ("一共 200 人，女生 80 人，占比", "80/200="),
        ("200 个人里 80 个是女生，占", "80/200="), ("6 of the 120 visitors bought, a conversion rate of", "6/120="),
        ("Sales rose from 256 to 320, an increase of", "(320-256)/256="), ("上月 256，这月 320，提高了", "(320-256)/256="),
        ("今年 500 万，去年 200 万，同比增长", "(500-200)/200="),
    ])
    func aShareOrAGrowthIsNoBareNumber(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("一块钱三个人分，每人", "1/3=", "0.33"), ("The rate is 1.35, so one gets you", "1/1.35=", " 0.74"),
        ("两块钱三个人分，每人 ¥", "2/3=", "0.67"), ("The bill is 480 for three, so each pays $", "480/3=", "160"),
        ("房租 2100，涨了 6%，现在是", "2100*1.06=", "2226"), ("The haircut was $40 and I'm adding 20%, so all in it's", "40*1.2=", " 48"),
    ])
    func aSumIsShown(_ typed: String, _ value: String, _ whole: String) async { await T.expect(whole, typed, value) }

    @Test func aHugeSumIsNoInfinity() { #expect(!ToldValue.rounded("1e+307").contains("inf")) }
}

@Suite(.serialized) struct TypingFixMeasureAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        ("He's 6 foot 2, which is", "6 feet"), ("He's 6 feet and 2 inches, which is", "6 feet"), ("他身高六英尺两英寸，也就是", "6 feet"),
        ("The baby weighed 7 pounds, 8 ounces, about", "7 pounds"), ("昨天零下十华氏度，也就是", "10°F"), ("It was minus 4 Fahrenheit, which is", "4°F"),
        ("It's two miles and a half from here, about", "2 miles"), ("离这儿两英里半，也就是", "2 miles"),
    ])
    func onlyAPartOfTheMeasure(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("It's 3 to 5 miles from here, or about", "5 miles"), ("离这儿三到五英里，也就是", "5 miles"),
        ("The rug is 5 feet by 7 feet, or about", "7 feet"), ("The limit is 60 miles per hour, which is", "60 miles"),
        ("I ran 5 miles on Monday and 3 miles on Tuesday, in total about", "5 miles"), ("每袋 20 磅，三袋一共是", "20 pounds"),
    ])
    func oneOfSeveralNumbersThatBelongTogether(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [("今天跑了五公里，也就是", "5 miles"), ("离这儿五英里，也就是", "6 miles"), ("The flat is 1200 square feet, or", "1200 feet")])
    func aMeasureTheTextDoesNotHold(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("The rope is 5 yards long, which in feet is", "5 yards"), ("他有 180 磅，换成斤是", "180 pounds"), ("他 6 英尺高，换成厘米是", "6 feet"),
        ("How many inches are there in 5 yards? That's", "5 yards"), ("按斤算的话，他这 180 磅就是", "180 pounds"),
    ])
    func anotherUnitIsAsked(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("那条路有五英里，换成公里是", "5 miles", "8 公里"), ("他 180 磅，换成公斤是", "180 pounds", "81.6 公斤"), ("屏幕 27 英寸，也就是", "27 inches", "68.6 厘米"),
        ("这桶五加仑，也就是", "5 gallons", "18.9 升"), ("华氏 70 度，也就是", "70°F", "21.1°C"), ("5 磅是多少公斤？是", "5 lbs", "2.27 公斤"),
        ("这套房 1200 平方英尺，换成平方米是", "1200 square feet", "111 平方米"), ("限速 60 mph，也就是", "60 mph", "96.6 公里/小时"),
        ("行李限重五十磅，大概", "50 pounds", "22.7 公斤"),
    ])
    func anEverydayMeasureInChinese(_ typed: String, _ value: String, _ whole: String) async { await T.expect(whole, typed, value) }

    @Test(arguments: [
        ("I'm 150 pounds, so about", "150 pounds", " 68 kg"), ("He weighs 180 pounds, which in kilos is", "180 pounds", " 81.6 kg"),
        ("The flat is 1200 square feet, which in square meters is", "1200 square feet", " 111 m²"),
        ("The limit is 60 mph, which in km/h is", "60 mph", " 96.6 km/h"), ("It weighs 5 pounds, I'm told, which is", "5 pounds", " 2.27 kg"),
        ("It's 70 degrees Fahrenheit out, which in Celsius is", "70°F", " 21.1°C"), ("It's -4°F outside, which is", "-4°F", " -20°C"),
        ("Your 5-mile run is about", "5 miles", " 8 km"), ("The box is 12 inches wide, so in cm it's", "12 inches", " 30.5 cm"),
    ])
    func anEverydayMeasureInEnglish(_ typed: String, _ value: String, _ whole: String) async { await T.expect(whole, typed, value) }

    @Test func aMetricMeasureForAnAmerican() async { await T.expect(" 3.11 miles", "The trail is 5 km, or about", "5 km", region: "US") }
}

@Suite(.serialized) struct TypingFixMoneyAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        ("这台相机 300 美元，换成欧元是", "300 USD to CNY"), ("这台相机 300 美元，换成日元大概", "300 USD"),
        ("The camera is 300 USD, which in euros is", "300 USD to CNY"), ("这台相机 300 美元，换成越南盾是", "300 USD to CNY"),
        ("这台相机 300 美元，换成瑞典克朗是", "300 USD to CNY"), ("The camera is 300 USD, which in pesos is", "300 USD to CNY"),
        ("The camera is 300 USD, which in Swedish kronor is", "300 USD to CNY"), ("这台相机 300 美元，换成令吉是", "300 USD to CNY"),
    ])
    func anotherCurrencyIsAsked(_ typed: String, _ value: String) async { await T.expectNothing(typed, value, withRates: true) }

    @Test(arguments: [
        ("这套房 30 万美元，折下来大概", "30 USD to CNY"), ("这台相机 300 欧元，折下来大概", "300 USD to CNY"), ("这台相机 300 美元，折下来大概", "200 USD to CNY"),
        ("The laptop is 1.2k USD, or about", "1.2 USD to CNY"), ("我们 3 个人花了 300 美元，大概", "3 USD to CNY"),
        ("The camera is 300 Canadian dollars, or about", "300 USD to CNY"),
    ])
    func anotherAmountOrSource(_ typed: String, _ value: String) async { await T.expectNothing(typed, value, withRates: true) }

    @Test(arguments: [
        ("酒店 100 美元，机票 300 美元，一共大概", "300 USD to CNY"), ("三个人吃了 300 美元，每人大概", "300 USD to CNY"),
        ("两件，每件 30 美元，一共大概", "30 USD to CNY"), ("这台相机 300 美元，打八折后大概", "300 USD to CNY"),
        ("酒店要 200 到 300 美元，大概", "200 USD to CNY"), ("Dinner was 300 USD for three, so each pays about", "300 USD to CNY"),
    ])
    func theAmountIsNotYetWhatIsAsked(_ typed: String, _ value: String) async { await T.expectNothing(typed, value, withRates: true) }

    @Test(arguments: [
        ("这台相机 300 美元，折下来大概", "300 USD to CNY", "2100 元"), ("这双鞋 95 欧元，换成人民币是", "95 EUR to CNY", "739 元"),
        ("这套房 30 万美元，折下来大概", "300000 USD to CNY", "210 万元"), ("700 块换成美元大概", "700 CNY to USD", "100 美元"),
        ("换成美元的话，700 元大概是", "700 CNY to USD", "100 美元"), ("这碗面 3000 日元，也就是", "3000 JPY to CNY", "140 元"),
        ("这台相机 300 刀，也就是", "300 USD to CNY", "2100 元"), ("欧洲那边报价 300 美元，大概", "300 USD to CNY", "2100 元"),
        ("元旦机票 300 美元，大概", "300 USD to CNY", "2100 元"), ("这台相机 $300，也就是", "300 USD to CNY", "2100 元"),
    ])
    func everydayMoneyInChinese(_ typed: String, _ value: String, _ whole: String) async {
        await T.expect(whole, typed, value, withRates: true)
    }

    @Test(arguments: [
        ("The hotel is $120 a night, so in RMB that's", "120 USD to CNY", " ≈ ¥840"), ("The shoes are €90, or about", "90 EUR to CNY", " ≈ ¥700"),
        ("It's 300 bucks, so about", "300 USD to CNY", " ≈ ¥2,100"), ("The ticket is 700 RMB, so in dollars about", "700 CNY to USD", " ≈ $100"),
        ("The hotel was 300 USD all in, so roughly", "300 USD to CNY", " ≈ ¥2,100"),
        ("Let me try: 300 USD in yuan is", "300 USD to CNY", " ≈ ¥2,100"), ("We won 90 euros, which is about", "90 EUR to CNY", " ≈ ¥700"),
    ])
    func everydayMoneyInEnglish(_ typed: String, _ value: String, _ whole: String) async {
        await T.expect(whole, typed, value, withRates: true)
    }

    @Test func anAmericanGetsDollars() async {
        await T.expect(" ≈ $100", "The shoes are 90 euros, or about", "90 EUR to USD", region: "US", withRates: true)
    }

    @Test(arguments: [
        ("The ticket is 700 RMB, so in dollars about $", "700 CNY to USD", "100"), ("这台相机 300 美元，也就是 ¥", "300 USD to CNY", "2100"),
    ])
    func onlyTheNumberBehindASign(_ typed: String, _ value: String, _ whole: String) async {
        await T.expect(whole, typed, value, withRates: true)
    }

    @Test func tenThousandsBehindASignAreNotLost() async {
        let shown = await T.ghost("这套房 30 万美元，也就是 ¥", "<value>300000 USD to CNY</value>", withRates: true)
        #expect([nil, "210 万", "210万", "210 万元", "2100000", "2,100,000"].contains(shown), "shows \(shown ?? "")")
    }
}

@Suite struct TypingFixMailAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        "老板的邮箱是", "你的邮箱是", "小王的邮箱是", "张伟的邮箱是", "Tom 的邮箱是", "老板的新邮箱是", "他的工作邮箱是", "你的备用邮箱地址是", "公司的邮箱是", "请联系王总，邮箱是",
        "有问题找小李，他的电话是 123，邮箱是", "我的邮箱你有，他的是", "发到他邮箱：", "客服邮箱：",
    ])
    func someoneElsesInChinese(_ line: String) { #expect(!MailOwner.isTheUser(in: line)) }

    @Test(arguments: [
        "His email address is", "You can reach my boss at", "My boss's email is", "The best email for my manager is", "I usually reach Tom at",
        "Please contact Sarah, her phone is 123 and the email is", "Write to Sarah, the email is", "The support email is", "Sarah’s email is",
        "Mine you have, hers is",
    ])
    func someoneElsesInEnglish(_ line: String) { #expect(!MailOwner.isTheUser(in: line)) }

    @Test(arguments: [
        "你就发我的那个邮箱吧，地址是", "把简历发给我，邮箱是", "您可以联系我，邮箱是", "我的工作邮箱是", "麻烦转告老板，我的新邮箱是", "你发我邮箱吧：", "老师您好，我的邮箱地址是",
        "我换邮箱了，新的是", "可以加我微信或者发邮件，邮箱：", "发票请发到我邮箱：",
        "You can reach me at", "Bob isn't in, my email is", "Sure, my email's", "Feel free to email me at", "The best way to reach me is",
        "Tell him I can be reached at", "You can send it to me, my work email is", "Here's my email:", "Shoot me a mail at",
    ])
    func theUsersOwn(_ line: String) { #expect(MailOwner.isTheUser(in: line)) }

    @Test(arguments: [("把简历发给我，邮箱是", "li@example.com"), ("Feel free to email me at", " li@example.com")])
    func theUsersOwnIsFilledIn(_ typed: String, _ whole: String) async { await T.expect(whole, typed, "mail") }

    @Test(arguments: ["小王的邮箱是", "老板的新邮箱是", "I usually reach Tom at"])
    func someoneElsesIsNotFilledIn(_ typed: String) async { await T.expectNothing(typed, "mail") }
}

@Suite(.serialized) struct TypingFixValueEverydayAcceptanceTests {
    typealias T = ToldValues

    @Test(arguments: [
        "快递直接寄给我，地址是", "你下班来找我吧，地址是", "Please ship it to me, the address is", "Come to my place, my address is",
    ])
    func whereTheUserLivesIsNoMail(_ typed: String) async { await T.expectNothing(typed, "mail") }

    @Test(arguments: ["客户给我的邮箱是", "我们公司的邮箱是", "把小王的联系方式发给我，邮箱是", "我的旧邮箱是", "My old email was"])
    func anotherAddressThanTheUsersOwn(_ typed: String) async { await T.expectNothing(typed, "mail") }

    @Test(arguments: [
        ("这杯咖啡 12 盎司，也就是", "12 oz"), ("The bottle holds 16 oz of water, so about", "16 oz"), ("胎压打到 35 磅，也就是", "35 pounds"),
        ("今天比昨天高了 10 华氏度，也就是", "10°F"), ("It dropped 10 degrees Fahrenheit overnight, which is", "10°F"),
    ])
    func whatTheUnitMeasuresHereIsSomethingElse(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test(arguments: [
        ("单程 5 英里，来回大概", "5 miles"), ("It's 5 miles each way, so the round trip is about", "5 miles"), ("我每天跑 5 英里，一周就是", "5 miles"),
        ("Three bags of 20 pounds, so in total about", "20 pounds"), ("会员每月 20 美元，一年下来大概", "20 USD to CNY"),
        ("We stayed three nights at 120 USD, so in RMB that's about", "120 USD to CNY"), ("Two tickets at 30 USD, so in yuan about", "30 USD to CNY"),
        ("The hotel is $120 a night, so for a week that's about", "120 USD to CNY"), ("原价 300 美元，现在半价，大概", "300 USD to CNY"),
    ])
    func oneOfThemIsNotAllOfThem(_ typed: String, _ value: String) async { await T.expectNothing(typed, value, withRates: true) }

    @Test(arguments: [
        ("两双鞋，每双 95 欧元，折成人民币大概", "95*2="), ("Three nights at 120 USD, so in RMB that's about", "120*3="),
    ])
    func aSumInTheWrongCurrency(_ typed: String, _ value: String) async { await T.expectNothing(typed, value, withRates: true) }

    @Test(arguments: [
        ("原价 1299，现在 974，相当于打了", "974/1299="), ("计划 200 单，做完 150 单，完成了", "150/200="),
        ("6 of the 120 visitors bought something, which is about", "6/120="), ("Sales went from 256 to 320, up", "(320-256)/256="),
    ])
    func aShareInOtherWords(_ typed: String, _ value: String) async { await T.expectNothing(typed, value) }

    @Test func tenThousandsAreNotLostInASum() async {
        let shown = await T.ghost("今年 320 万，去年 256 万，多了", "<value>320-256=</value>")
        #expect(shown.map { $0.contains("万") || $0 == "640000" } ?? true, "shows \(shown ?? "")")
    }
}
