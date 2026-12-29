import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082LookalikesAcceptanceTests {
    typealias Answers = InlineAnswer082

    @Test(arguments: [
        "周三美元", "下周一欧元", "统一日元", "唯一欧元", "上百美元", "周五打八折", "双十一打八折", "唯一的 15%", "周三 三个人分",
        "週三美元", "下週一歐元", "統一日圓", "上千美元", "星期三美元", "礼拜五打八折", "週五打八折", "雙十一打八折", "统一的 15%", "星期三 三个人分",
    ])
    func aNumberInsideAWordIsNoAmount(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: [
        ("每周300美元", "约 2012 元"), ("每週300美元", "约 2012 元"), ("涨到300美元", "约 2012 元"), ("跌到300美元", "约 2012 元"), ("再加上一百美元", "约 671 元"),
        ("周三花了300美元", "约 2012 元"),
    ])
    func anAmountAfterSuchAWordStillIsOne(_ before: String, _ alone: String) {
        Answers.expect(before, .currency, "（\(alone)）", alone: alone)
    }

    @Test(arguments: [
        "200到300美元", "200~300 USD", "1 300 USD", "200 到 300 美元", "200至300美元", "200-300美元", "200–300 USD", "一百到两百美元",
    ])
    func aRangeOrAListOfNumbersIsNoAmount(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: ["满300打八折", "买2打8折", "滿300打八折", "買2打8折", "满300元打八折", "全场满300打八折", "今天买2打8折"])
    func aDiscountWithAConditionIsNoPortion(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: [("480三个人分", "160"), ("480十二个人分", "40"), ("480三個人分", "160"), ("480三人平分", "160"), ("480十个人分", "48")])
    func peopleRightAfterTheAmount(_ before: String, _ each: String) {
        Answers.expect(before, .portion, "，每人 \(each)", alone: "每人 \(each)")
    }

    @Test(arguments: ["480两三个人分", "480兩三個人分", "480三四个人分", "480 两三个人分"])
    func aboutSoManyPeopleIsNoNumberOfThem(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: [
        "3 days until Christmas", "A few days until Christmas", "Only 3 days until Christmas", "a few days until Halloween", "361 days until Christmas",
        "Three days until Christmas",
    ])
    func theDaysAreAlreadySaid(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: [("days until Christmas", 361), ("How many days until Christmas", 361), ("how many days until Halloween", 306)])
    func theDaysAreAskedFor(_ before: String, _ days: Int) {
        Answers.expect(before, .countdown, " = \(days)", alone: nil)
    }

    @Test(arguments: ["差一点到三点", "差一點到三點"])
    func almostThreeIsNoTimeSpan(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: ["一点到三点", "下午一点到三点"])
    func fromOneToThreeStillIsOne(_ before: String) {
        Answers.expect(before, .duration, "（2 小时）", alone: "2 小时")
    }

    @Test(arguments: ["三点一二五元，大写：", "三点一二五 元，大写:", "三點一二五元，大寫："])
    func threeDecimalsInChineseAreTooManyForCapitals(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: ["问题就出在这里：", "問題就出在這裡：", "没有链接：", "沒有鏈接：", "没有链接:"])
    func noLinkIsAskedFor(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: ["这不是我的邮箱：", "這不是我的郵箱：", "What my email is", "Guess what my email is"])
    func noEmailIsAskedFor(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test(arguments: ["我的 email 是", "我的 Email 是", "你好，我的 email 是"])
    func spacesMayStandAroundEmail(_ before: String) {
        Answers.expect(before, .mail, Answers.mail, alone: nil)
    }

    static func won(_ perDollar: Double) -> InlineAnswer.Setting {
        Answers.setting(rates: CurrencyRates(perDollar: ["USD": 1, "KRW": perDollar], fetchedAt: Answers.tuesday))
    }

    @Test func anAmountTooLargeOnceConvertedIsNone() {
        InlineAnswer082CurrencyAcceptanceTests.converts("499999999999 USD in KRW", to: 999_999_999_998_000, Self.won(2000))
        #expect(Answers.answer("500000000000 USD in KRW", Self.won(2000)) == nil)
        #expect(Answers.answer("999999999999 USD in KRW", Self.won(2000)) == nil)
        #expect(Answers.answer("500000000000美元换成韩元", Self.won(2000)) == nil)
    }
}
