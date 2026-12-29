import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer082CapitalsAcceptanceTests {
    typealias Answers = InlineAnswer082

    static let amounts: [(String, String)] = [
        ("3200", "叁仟贰佰元整"), ("12800", "壹万贰仟捌佰元整"), ("12,800", "壹万贰仟捌佰元整"), ("3056.5", "叁仟零伍拾陆元伍角"), ("3056.50", "叁仟零伍拾陆元伍角"),
        ("100.05", "壹佰元零伍分"), ("100.55", "壹佰元伍角伍分"), ("0.5", "伍角"), ("0.05", "伍分"), ("0.55", "伍角伍分"), ("1", "壹元整"), ("10", "壹拾元整"),
        ("15", "壹拾伍元整"), ("105", "壹佰零伍元整"), ("110", "壹佰壹拾元整"), ("1005", "壹仟零伍元整"), ("3200.00", "叁仟贰佰元整"),
        ("10050", "壹万零伍拾元整"), ("120000", "壹拾贰万元整"), ("100100", "壹拾万零壹佰元整"), ("1000001", "壹佰万零壹元整"), ("67890", "陆万柒仟捌佰玖拾元整"),
        ("100000000", "壹亿元整"), ("100000001", "壹亿零壹元整"), ("120000000", "壹亿贰仟万元整"),
        ("999,999,999,999.99", "玖仟玖佰玖拾玖亿玖仟玖佰玖拾玖万玖仟玖佰玖拾玖元玖角玖分"),
    ]

    @Test(arguments: amounts)
    func anAmountInCapitals(_ amount: String, _ text: String) {
        for before in ["\(amount) 元，大写：", "¥\(amount)（大写：", "\(amount)元（大写:"] {
            for ui in ["en", "zh-Hans"] {
                Answers.expect(before, .capitals, text, alone: nil, Answers.knowingAll(ui: ui))
            }
        }
    }

    @Test(arguments: ["3200 大写：", "3200元大写：", "3200元整，大写：", "￥3200，大写：", "合计：3200 元，大写：", "合计3200元（大写：", "合同\n3200 元，大写："])
    func punctuationSpacesAndYuanMayStandBetween(_ before: String) {
        Answers.expect(before, .capitals, "叁仟贰佰元整", alone: nil)
    }

    @Test(arguments: [
        ("3200 元，大寫：", "參仟貳佰元整"), ("¥126800（大寫：", "壹拾貳萬陸仟捌佰元整"), ("100000000 元，大寫:", "壹億元整"), ("100.05 元，大寫：", "壹佰元零伍分"),
    ])
    func traditionalCharacters(_ before: String, _ text: String) {
        Answers.expect(before, .capitals, text, alone: nil, Answers.knowingAll(region: "TW", ui: "zh-Hant"))
    }

    @Test(arguments: [
        "大写：", "大写字母：", "金额大写：", "请用大写：", "0 元，大写：", "0.00 元，大写：", "3.456 元，大写：", "1000000000000 元，大写：",
        "3200 美元，大写：", "3200 元", "3200 元，大写", "3200 元的大写：", "3200 元，小写：", "3200 元，请写大写：", "3200 capitals:",
        "大写：3200", "全部大写", "HELLO，大写：",
    ])
    func nothingWithoutAnAmountInYuan(_ before: String) { Answers.nothingInAnySetting(before) }

    @Test func nothingBeforeOtherText() { Answers.nothingInAnySetting("3200 元，大写：", after: "叁仟贰佰元整") }
}
