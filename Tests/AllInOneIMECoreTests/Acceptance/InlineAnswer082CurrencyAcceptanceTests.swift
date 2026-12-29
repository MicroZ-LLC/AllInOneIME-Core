import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082CurrencyAcceptanceTests {
    typealias Answers = InlineAnswer082

    static func amount(_ text: String?) -> Double? { text.flatMap { Double($0.filter { $0.isASCII && $0.isNumber || $0 == "." }) } }

    static func converts(_ before: String, to value: Double, _ setting: InlineAnswer.Setting = Answers.knowingAll(),
                         sourceLocation: SourceLocation = #_sourceLocation) {
        let answer = Answers.answer(before, setting), told: Comment = "\(before) gave \(answer?.text ?? "nil")"
        #expect(answer?.kind == .currency, told, sourceLocation: sourceLocation)
        #expect(amount(answer?.text) == value && amount(answer?.alone) == value, told, sourceLocation: sourceLocation)
        #expect(answer?.replaces == false, told, sourceLocation: sourceLocation)
    }

    @Test(arguments: [
        ("机票 300 USD", "约 2012 元"), ("300美元", "约 2012 元"), ("300 美元", "约 2012 元"), ("300美金", "约 2012 元"),
        ("300 美元兑人民币", "约 2012 元"), ("3万日元", "约 1271 元"), ("3万美元", "约 20.12 万元"), ("5美元", "约 33.53 元"),
        ("14.9美元", "约 99.93 元"), ("20美元", "约 134 元"), ("14910美元", "约 99999 元"), ("14911美元", "约 10 万元"),
        ("100万美元", "约 670.69 万元"), ("300美元换成日元", "约 47486 日元"), ("20美元换成日元", "约 3166 日元"),
        ("0.5美元换成日元", "约 79 日元"), ("机票 1,200.50 EUR", "约 8946 元"),
    ])
    func chineseInARegionOfTheYuan(_ before: String, _ alone: String) {
        for ui in ["en", "zh-Hans"] {
            Answers.expect(before, .currency, "（\(alone)）", alone: alone, Answers.knowingAll(ui: ui))
        }
    }

    @Test(arguments: [
        ("1491万美元", "约 9999.91 万元"), ("1500万美元", "约 1.01 亿元"), ("2000万美元", "约 1.34 亿元"), ("1000000000美元", "约 67.07 亿元"),
        ("100万美元换成日元", "约 1.58 亿日元"), ("300000000日元", "约 1271.14 万元"),
    ])
    func from100MillionOnInHundredMillions(_ before: String, _ alone: String) {
        Answers.expect(before, .currency, "（\(alone)）", alone: alone)
    }

    @Test func exactly100MillionIsOneYi() {
        let five = Answers.setting(rates: CurrencyRates(perDollar: ["USD": 1, "CNY": 5], fetchedAt: Answers.tuesday))
        Answers.expect("1999万美元", .currency, "（约 9995 万元）", alone: "约 9995 万元", five)
        Answers.expect("2000万美元", .currency, "（约 1 亿元）", alone: "约 1 亿元", five)
    }

    @Test(arguments: [("3萬美元", "約 95.88 萬新台幣"), ("1000萬美元", "約 3.2 億新台幣")])
    func largeAmountsInTraditionalCharacters(_ before: String, _ alone: String) {
        Answers.expect(before, .currency, "（\(alone)）", alone: alone, Answers.knowingAll(region: "TW", ui: "zh-Hant"))
    }

    @Test func anAmountOnItsOwnFollowsTheInterface() {
        Answers.expect("300 USD", .currency, "（约 2012 元）", alone: "约 2012 元", Answers.knowingAll(ui: "zh-Hans"))
        Self.converts("300 USD", to: 2012)
        #expect(Answers.answer("300 USD")?.text.hasPrefix(" (≈ ") == true)
    }

    @Test(arguments: ["機票 300 USD", "300美元", "300 美元兌新台幣"])
    func traditionalInTaiwan(_ before: String) {
        let taiwan = Answers.knowingAll(region: "TW", ui: "zh-Hant")
        Answers.expect(before, .currency, "（約 9588 新台幣）", alone: "約 9588 新台幣", taiwan)
    }

    @Test(arguments: [
        ("5000 JPY", "US", "≈ $31.59"), ("5000 yen", "US", "≈ $31.59"), ("300 RMB", "US", "≈ $44.73"), ("300 USD to TWD", "US", "≈ NT$9,588"),
        ("300 USD to TWD", "CN", "≈ NT$9,588"), ("The ticket is 300 USD", "TW", "≈ NT$9,588"), ("300 EUR", "US", "≈ $333"),
        ("300 euros", "US", "≈ $333"), ("1 euro", "US", "≈ $1.11"), ("300 USD", "DE", "≈ €270"), ("300 USD", "GB", "≈ £225"),
        ("300 GBP to USD", "CN", "≈ $400"), ("1,500,000 JPY", "US", "≈ $9,476"),
    ])
    func english(_ before: String, _ region: String, _ alone: String) {
        Answers.expect(before, .currency, " (\(alone))", alone: alone, Answers.knowingAll(region: region))
    }

    @Test(arguments: [
        ("300 USD in JPY", 47486), ("0.5 USD in JPY", 79), ("0.05 USD in KRW", 70), ("300 CNY to USD", 44.73), ("300 USD in EUR", 270),
    ])
    func aNamedTargetGoesBeforeTheRegion(_ before: String, _ value: Double) {
        for region in ["CN", "US", "JP", ""] { Self.converts(before, to: value, Answers.knowingAll(region: region)) }
    }

    static let codes: [(String, Double)] = [
        ("USD", 671), ("EUR", 745), ("GBP", 894), ("JPY", 4.24), ("HKD", 85.99), ("TWD", 20.99), ("KRW", 0.48), ("SGD", 516), ("AUD", 447),
        ("CAD", 479),
    ]

    @Test(arguments: codes)
    func theUsualCodesInCapitalOrSmallLetters(_ code: String, _ yuan: Double) {
        Self.converts("100 \(code)", to: yuan)
        Self.converts("100 \(code.lowercased())", to: yuan)
    }

    @Test(arguments: [("CHF", 838), ("THB", 20.32), ("INR", 7.62), ("RUB", 8.38), ("TRY", 16.77), ("ALL", 7.45)])
    func everyOtherCodeInCapitalsOnly(_ code: String, _ yuan: Double) {
        Self.converts("100 \(code)", to: yuan)
        Answers.nothingInAnySetting("100 \(code.lowercased())")
    }

    @Test(arguments: ["300 CNY", "300 cny", "300 RMB", "300 rmb", "300人民币", "300 人民幣"])
    func theYuanElsewhere(_ before: String) { Self.converts(before, to: 44.73, Answers.knowingAll(region: "US")) }

    @Test(arguments: [
        (["美元", "美金"], 671), (["欧元", "歐元"], 745), (["英镑", "英鎊"], 894), (["日元", "日圆", "日圓", "日币", "日幣"], 4.24),
        (["港币", "港元", "港幣"], 85.99), (["新台币", "台币", "新台幣", "台幣"], 20.99), (["韩元", "韩币", "韓元", "韓幣"], 0.48),
        (["加元", "加币", "加幣"], 479), (["澳元", "澳币", "澳幣"], 447), (["新加坡元", "新币", "新幣"], 516), (["瑞士法郎"], 838),
        (["泰铢", "泰銖"], 20.32), (["卢比", "盧比"], 7.62), (["卢布", "盧布"], 8.38),
    ] as [([String], Double)])
    func theChineseNames(_ names: [String], _ yuan: Double) {
        for name in names {
            Self.converts("100\(name)", to: yuan)
            Self.converts("押金 100 \(name)", to: yuan)
        }
    }

    @Test(arguments: [("300 USD", "US"), ("300美元", "US"), ("300 CNY", "CN"), ("300 rmb", "CN"), ("300人民币", "CN"), ("300 新台幣", "TW")])
    func nothingInTheRegionsOwnCurrency(_ before: String, _ region: String) {
        #expect(Answers.answer(before, Answers.knowingAll(region: region)) == nil)
    }

    @Test func nothingWithoutRatesOrWithOldOnes() {
        #expect(Answers.answer("300 USD", Answers.setting()) == nil)
        let days = { (days: Double) in Answers.setting(rates: Answers.rates(fetchedAt: Answers.tuesday - days * 86400)) }
        #expect(Answers.answer("300 USD", days(6.99))?.kind == .currency)
        #expect(Answers.answer("300 USD", days(7.01)) == nil)
        #expect(Answers.answer("300美元换成日元", days(7.01)) == nil)
    }

    @Test func aPoundIsAWeight() {
        for setting in [Answers.knowingAll(), Answers.knowingAll(region: "US")] {
            #expect(Answers.answer("100 pounds", setting)?.kind == .unit)
        }
    }

    @Test(arguments: [
        "$100", "$ 100", "¥100", "￥100", "€20", "£5", "100元", "100块钱", "5万元", "100 dollars", "USD", "美元", "the USD", "几美元",
        "A300 USD", "v2.0 USD", "3-5 USD", "300 USD.", "300 USD and", "300 USDT", "300 usdx", "300 美元的", "300 USD to", "300 USD to TW",
        "300 to USD", "I gave it 100 try", "That is 100 all", "https://example.com/?a=300 USD/", "let usd = 300",
    ])
    func nothingForOtherAmounts(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingInALineOfAnotherLanguageOrBeforeOtherText() {
        Answers.nothingInAnySetting("合計は300 USD")
        Answers.nothingInAnySetting("300 USD", after: " for the flight")
    }
}
