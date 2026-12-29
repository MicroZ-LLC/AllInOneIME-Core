import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082PortionAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let shares: [(String, String)] = [
        ("2300 的 15%", "345"), ("2300的15%", "345"), ("1,500 的 20%", "300"), ("80 的 12.5%", "10"), ("预算是 2300 的 15%", "345"),
        ("15% of 230", "34.5"), ("20% of 1,500", "300"), ("15.5% of 200", "31"), ("A tip of 15% of 230", "34.5"),
        ("30% off 200", "140"), ("12.5% off 80", "70"), ("It's 30% off 200", "140"), ("15% of 99.99", "15"),
    ]

    @Test(arguments: shares)
    func aShareOfAnAmount(_ before: String, _ alone: String) {
        for ui in ["en", "zh-Hans", "zh-Hant"] {
            Answers.expect(before, .portion, " = \(alone)", alone: alone, Answers.knowingAll(ui: ui))
        }
    }

    static let discounts: [(String, String)] = [
        ("399 打八折", "319.2"), ("399打8折", "319.2"), ("399 打 8 折", "319.2"), ("399打八折", "319.2"), ("399元打八折", "319.2"),
        ("399块打八折", "319.2"), ("399块钱打八折", "319.2"), ("399 元打 8 折", "319.2"), ("399塊錢打八折", "319.2"), ("200 打 75 折", "150"),
        ("200打七五折", "150"), ("200打7.5折", "150"), ("100 打九折", "90"), ("100 打八八折", "88"), ("1,200 打九五折", "1140"),
        ("200打1折", "20"), ("99.99打8折", "79.99"), ("这件 399 打八折", "319.2"), ("first line\n399 打八折", "319.2"),
    ]

    @Test(arguments: discounts)
    func aDiscountTheChineseWay(_ before: String, _ alone: String) {
        Answers.expect(before, .portion, " = \(alone)", alone: alone)
    }

    static let splits: [(String, String)] = [
        ("480 三个人分", "160"), ("480 3个人平分", "160"), ("480 三人平分", "160"), ("480 三個人分", "160"), ("480元三个人分", "160"),
        ("480块钱三个人平分", "160"), ("480 两个人分", "240"), ("480 2个人分", "240"), ("480 十个人分", "48"), ("100 三个人分", "33.33"),
        ("200 三个人分", "66.67"), ("5000 1000个人分", "5"), ("晚饭 480 三个人分", "160"),
    ]

    @Test(arguments: splits)
    func anAmountSharedAmongPeople(_ before: String, _ each: String) {
        Answers.expect(before, .portion, "，每人 \(each)", alone: "每人 \(each)")
        Answers.expect(before + "，", .portion, "每人 \(each)", alone: "每人 \(each)")
    }

    @Test(arguments: [
        ("480 split 3 ways", "160"), ("Dinner was 480 split 3 ways", "160"), ("100 split 8 ways", "12.5"), ("1,000 split 3 ways", "333.33"),
        ("5000 split 1000 ways", "5"),
    ])
    func anAmountSplit(_ before: String, _ each: String) {
        Answers.expect(before, .portion, " = \(each) each", alone: "\(each) each")
    }

    @Test(arguments: [
        "打折", "全场打八折", "打八折", "八折", "全场八折起", "100%", "15%", "的 15%", "2300 的", "百分之十五", "我 100% 同意", "30% off", "Up to 30% off",
        "15% of", "15% of people", "15% off for 2 days only", "三个人分", "我们三个人分", "三个人", "480 个人", "480 三个人", "480 1个人分",
        "480 一个人分", "480 1001个人分", "480 split 1 ways", "480 split 1001 ways", "split 3 ways", "480 ways", "第3章打八折",
        "https://example.com/15%", "width: 50%", "版本 2.0 打八折了", "电量还有 15%",
    ])
    func nothingWithoutAnAmountAndAPortion(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherTextOrInAnotherLanguage() {
        Answers.nothingInAnySetting("399 打八折", after: "，包邮")
        Answers.nothingInAnySetting("15% of 230", after: " people")
        Answers.nothingInAnySetting("これは 15% of 230")
    }
}
