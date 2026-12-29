import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized) struct InlineAnswerPutInTests {
    static let shiftTab = KeyEvent(keyCode: VirtualKey.tab, characters: "\u{19}", modifiers: .shift)
    static let rates = CurrencyRates(perDollar: ["USD": 1, "CNY": 7, "TWD": 32, "SEK": 9, "KWD": 0.3], fetchedAt: Platform.current.clock.now)

    static func text(_ before: String, region: String = "CN", language: String = "zh-Hans") -> String? {
        var setting = InlineAnswerTests.setting(region: region, language: language)
        setting.now = rates.fetchedAt
        setting.rates = rates
        return InlineAnswer.answer(before: before, after: "", in: setting)?.text
    }

    @Test(arguments: [
        ("3 万美元", "（约 21 万元）"), ("三万美元", "（约 21 万元）"), ("十五万美元", "（约 105 万元）"), ("两三万美元", nil), ("几万美元", nil), ("1亿美元", "（约 70000 万元）"),
        ("100 SEK", "（约 77.78 元）"), ("100 usd to SEK", "（约 900 SEK）"), ("100 USD to USD", nil), ("0 USD", nil),
    ])
    func moreAmounts(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test func aTraditionalAmountNamesTheYuan() {
        #expect(Self.text("300美元", language: "zh-Hant") == "（約 2100 人民幣）")
        #expect(Self.text("3萬美元", region: "TW", language: "zh-Hant") == "（約 96 萬新台幣）")
    }

    @Test(arguments: [("下午3点到2点", "（11 小时）"), ("晚上10点到6点", "（8 小时）"), ("上午9点到9点", nil), ("12:00 到 0:00", "（12 小时）")])
    func moreTimes(_ typed: String, _ answer: String?) { #expect(Self.text(typed) == answer) }

    @Test func aDayThatIsOnlyInALeapYear() {
        #expect(Self.text("离2月29日还有") != nil)
        #expect(Self.text("离4月31日还有") == nil)
    }

    static func rig(_ adjust: @escaping (inout SessionServices) -> Void) -> InlineAnswerSessionTests.Rig {
        InlineAnswerSessionTests().rig(services: adjust)
    }

    @Test func selectedTextIsNotAnExpressionToReplace() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig { _ in }
            r.start()
            r.host.type("3+5=")
            #expect(r.host.ghost == "→ 8")
            r.clock.advance(0.5)
            var context = r.host.context
            context.selectedRange = 0..<2
            r.host.press(InlineAnswerSessionTests.tab, with: context)
            #expect(r.host.document == "3+5=8")
        }
    }

    @Test func theAnswerComesUpWhenTheRatesArrive() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig {
                $0.inlineAnswerPlace = { .init(timeZone: .gmt, region: "CN") }
                $0.currencyRates = CurrencyRatesStore(file: nil) { Self.rates }
            }
            r.start()
            r.host.type("300 USD")
            #expect(r.host.ghost == nil)
            #expect(r.host.settle(timeout: 10) { r.host.ghost != nil })
            #expect(r.host.ghost == " (≈ ¥2,100)")
            r.clock.advance(0.5)
            #expect(r.host.press(Self.shiftTab) && r.host.document == "≈ ¥2,100")
        }
    }

    @Test func aShellThatOnlyAddsShowsNoArrow() async {
        await withInterfaceLanguage("en") {
            let r = Self.rig { $0.inlineAnswersReplace = false }
            r.start()
            r.host.type("3+5=")
            #expect(r.host.ghost == "8")
            r.take()
            #expect(r.host.document == "3+5=8")
        }
    }
}
