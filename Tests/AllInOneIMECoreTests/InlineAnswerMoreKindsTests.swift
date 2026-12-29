import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct InlineAnswerMoreKindsTests {
    static let rates = CurrencyRates(
        perDollar: ["USD": 1, "EUR": 0.9, "JPY": 150, "CNY": 7, "TWD": 32, "SEK": 9, "KWD": 0.3], fetchedAt: Platform.current.clock.now)

    static func text(_ before: String, region: String = "CN", language: String = "zh-Hans") -> String? {
        var setting = InlineAnswerTests.setting(region: region, language: language, now: "2026-12-29T04:00:00Z")
        setting.rates = CurrencyRates(perDollar: rates.perDollar, fetchedAt: setting.now)
        (setting.mail, setting.link) = ("li@example.com", "https://example.com/a")
        return InlineAnswer.answer(before: before, after: "", in: setting)?.text
    }

    @Test(arguments: [
        ("3 万美元", "（约 21 万元）"), ("三万美元", "（约 21 万元）"), ("十五万美元", "（约 105 万元）"), ("两三万美元", nil), ("几万美元", nil), ("1亿美元", "（约 7 亿元）"),
        ("999999999999亿美元", nil),
        ("100 SEK", "（约 77.78 元）"), ("100 usd to SEK", "（约 900 SEK）"), ("100 USD to USD", nil), ("0 USD", nil),
    ])
    func moreAmounts(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test(arguments: [
        "周三美元", "下周一欧元", "统一日元", "唯一欧元", "上百美元", "200到300美元", "200~300 USD", "1 300 USD", "负300美元", "每周三打八折", "周五打八折", "双十一打八折",
        "双11打八折", "满300打八折", "买2打8折", "唯一的 15%", "其中之一的15%", "周三 三个人分", "480两三个人分", "3 days until Christmas", "A few days until Christmas",
        "two days until Halloween", "三点一二五元，大写：", "差一点到三点", "问题就出在这里：", "没有链接：", "这不是我的邮箱：", "1 300元，大写：", "12 300元，大写：", "100到200元，大写：",
        "1 300 打八折", "1 300 的 15%", "2 300 split 3 ways", "满 300 打八折", "买 2 打 8 折", "消费300元打八折", "十一打八折", "618打八折", "200 to 300 EUR",
        "between 200 and 300 EUR", "200或300美元", "每一美元", "There aren't many days until Christmas", "3+ days until Christmas",
        "(3) days until Christmas", "问题在这里：", "Not sure if my email is", "What my email is", "-¥3200元，大写：", "−￥3200，大写：", "－¥3200元，大写：", "－3200元，大写：", "-¥ 3200元，大写：", "- 3200 元，大写：", "- ¥ 3200 元，大写：", "1 050% of 200", "1 050%的200", "10 - 15% of 200", "10到15%的200", "负 3200元，大写：", "− 15% of 200", "15% of 1 300", "15% off 1 300", "15% of 200 to 300", "15% of - 200", "15% off – 200", "Total:1 300 USD", "1，200元，大写：", "1．5元，大写：", "1。5元，大写：", "1，200美元", "1．5万美元", "1，200的15%", "1，200打八折", "1’200 USD", "1， 200元，大写：", "1， 200美元", "1， 200的15%", "1 ，200美元", "1, 200美元", "15% of 1, 200", "1， 234， 567元，大写：", "1’ 200 USD", "1’234’567 USD", "1’234’567 的 15%", "1’234’567元，大写：", "1，234，567元，大写：", "(1 300 USD", "合计:1 300 的 15%", "合计:1 300元，大写：", "Total:1 300 split 3 ways", "− 15%的200", "− 300美元", "− 200 split 2 ways", "负 ¥3200元，大写：", "負 300美元", "负¥3200元，大写：", "¥-3200元，大写：", "100到¥200元，大写：",
        "周三 300美元", "12/29 300美元", "12:30 300美元", "PS5 500美元", "到2026，300美元", "到2026, 300美元", "1、300美元", "1) 300美元", "3:15 300美元", "#1 300美元", "两万 5000元，大写：", "12，5美元", "3;50 USD", "3/50 USD", "3_50 USD", "3*50 USD", "3\u{200B}50 USD",
    ])
    func wordsThatOnlyLookLikeIt(_ typed: String) { #expect(Self.text(typed) == nil) }

    @Test(arguments: [
        ("每周300美元", "（约 2100 元）"), ("合同300美元", "（约 2100 元）"), ("涨到300美元", "（约 2100 元）"), ("再加上一百美元", "（约 700 元）"), ("480三个人分", "，每人 160"),
        ("480十二个人分", "，每人 40"), ("480 100个人分", "，每人 4.8"), ("15% of 230.5", " = 34.58"), ("999999999999 split 2 ways", " = 499999999999.5 each"), ("15% of 999999999999", " = 149999999999.85"), ("3% of 9999999994.5", " = 299999999.84"), ("35% off 230.1", " = 149.57"), ("480 split 100 ways", " = 4.8 each"), ("我的 email 是", "li@example.com"),
        ("How many days until Christmas", " = 361"),
        ("How many more days until Christmas", " = 361"), ("Number of days until Christmas", " = 361"),
        ("好。300美元", "（约 2100 元）"), ("加上十美元", "（约 70 元）"),
        ("每单三美元", "（约 21 元）"), ("同期三美元", "（约 21 元）"), ("输出链接：", "https://example.com/a"), ("学费3000打八折", " = 2400"), ("- 300美元", "（约 2100 元）"), ("- 15% of 200", " = 30"), ("一双 300美元", "（约 2100 元）"), ("合计¥3200元，大写：", "叁仟贰佰元整"), ("合计 ￥ 3200，大写：", "叁仟贰佰元整"),
    ])
    func wordsAroundIt(_ typed: String, _ answer: String) { #expect(Self.text(typed) == answer) }

    @Test func spacesBeforeTheWordsStay() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.accountMail = { "li@example.com" } }
            r.start("  我的邮")
            r.host.type("箱")
            #expect(r.host.ghost == "：li@example.com")
            r.take()
            #expect(r.host.document == "  我的邮箱：li@example.com")
        }
    }

    @Test func theClipboardsHistoryIsReadOnlyAfterItsWords() async {
        await withInterfaceLanguage("en") {
            let reads = Locked(initialState: 0)
            let r = Self.rig {
                $0.clipboardHistory = ClipboardHistoryServices(
                    state: { .recording },
                    items: {
                        reads.withLock { $0 += 1 }
                        return [ClipboardHistoryItem(text: "https://example.com/a", copiedAt: Platform.current.clock.now)]
                    })
            }
            for typed in ["他是", "Note:", "我们说：", "3+5=", "https:", "blink:", "没有链接：", "问题就出在这里：", "看链接"] {
                r.start()
                r.host.type(typed)
            }
            #expect(reads.withLock { $0 } == 0)
            r.start()
            r.host.type("链接：")
            #expect(r.host.ghost == "https://example.com/a" && reads.withLock { $0 } > 0)
        }
    }

    @Test func aTraditionalAmountNamesTheYuan() {
        #expect(Self.text("300美元", language: "zh-Hant") == "（約 2100 人民幣）")
        #expect(Self.text("3萬美元", region: "TW", language: "zh-Hant") == "（約 96 萬新台幣）")
    }

    @Test(arguments: [("下午3点到2点", "（11 小时）"), ("晚上10点到6点", "（8 小时）"), ("上午9点到9点", nil), ("12:00 到 0:00", "（12 小时）"),
        ("1:00-3:00pm", nil), ("2:00 - 3:30pm", nil), ("8:00 to 10:00pm", nil), ("1点到下午3点", nil), ("8点到晚上10点", nil), ("9:00-9:00pm", nil), ("12:00-1:00pm", nil),
        ("9:30-5pm", "（7 小时 30 分钟）"), ("11:00-1:00pm", "（2 小时）"), ("9点到下午5点", "（8 小时）"), ("10:00-2:00am", "（4 小时）"), ("13:00-3:00pm", "（2 小时）"), ("1pm-3:00", "（2 小时）"), ("下午1点到3点", "（2 小时）"),
    ])
    func moreTimes(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test func aDayThatIsOnlyInALeapYear() {
        #expect(Self.text("离2月29日还有") != nil)
        #expect(Self.text("离4月31日还有") == nil)
    }

    static let cutNumbers: [String] = {
        let marks: [(String, String)] = [("，", "200"), (",", "200"), ("’", "200"), (" ", "200"), (".", "50"), ("．", "50"), ("，", "50"), (",", "5"), ("’", "50"), ("。", "5"), ("·", "50")]
        let spaces: [(String, String)] = [("", ""), (" ", ""), ("", " "), (" ", " "), ("", "\u{3000}"), ("\u{A0}", "\u{A0}")]
        var numbers: [String] = []
        for (mark, rest) in marks {
            for (before, after) in spaces {
                for first in ["1", "12", "１"] { numbers.append("\(first)\(before)\(mark)\(after)\(rest)") }
            }
        }
        return numbers.filter { !["1,200", "12,200", "1.50", "12.50", "1,5", "12,5"].contains($0) }
    }()

    @Test(arguments: cutNumbers) func aNumberWrittenInPartsIsNotCut(_ number: String) {
        for typed in ["\(number)元，大写：", "\(number)美元", "\(number) USD", "\(number)的15%", "\(number)打八折", "\(number)三个人分", "15% of \(number)", "\(number) split 2 ways"] {
            #expect(Self.text("共 " + typed) == nil && Self.text(typed) == nil, "\(typed)")
        }
    }

    static func rig(_ adjust: @escaping (inout SessionServices) -> Void) -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(services: adjust)
    }

    static func update(_ update: AutocompleteUpdate, to host: FakeHost) {
        host.send(.task(TaskID(slot: nil, serial: 0), .suggested(update)))
    }
}
