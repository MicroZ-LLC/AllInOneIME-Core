import Testing
@testable import AllInOneIMECore

@Suite struct InlineAnswer079SumAcceptanceTests {
    static let sums: [(String, String)] = [
        ("3+5=", "8"), ("3+5＝", "8"), ("23 * 17 =", " 391"), ("100-1=", "99"), ("2-5=", "-3"), ("10/4=", "2.5"),
        ("7×8=", "56"), ("9÷3=", "3"), ("2^10=", "1024"), ("200*15%=", "30"), ("50%=", "0.5"), ("(2+3)*4=", "20"),
        ("（2+3）×4＝", "20"), ("1/3=", "0.333333333333"), ("0.1+0.2=", "0.3"), ("12.5*4=", "50"), ("3 + 5 =", " 8"),
        ("一共 3+5=", "8"), ("合计：12.5*4=", "50"), ("总价是23*17=", "391"), ("The total is 3+5=", "8"), ("first line\n6*7=", "42"),
    ]

    @Test(arguments: sums)
    func aSumAfterAFinalEqualsSign(_ before: String, _ text: String) {
        InlineAnswer079.expect(before, .sum, text)
    }

    @Test(arguments: ["3+5=", "23 * 17 ="])
    func aSumReadsTheSameInEveryLanguageAndRegion(_ before: String) {
        let expected = InlineAnswer079.answer(before)?.text
        #expect(expected != nil)
        for (region, ui) in [("US", "en"), ("CN", "zh-Hans"), ("CN", "zh-Hant")] {
            #expect(InlineAnswer079.answer(before, InlineAnswer079.setting(region: region, ui: ui))?.text == expected)
        }
    }

    @Test func theRestOfTheTextMayBeOnLaterLines() {
        #expect(InlineAnswer079.answer("3+5=", after: "\nand more")?.text == "8")
    }

    @Test(arguments: [
        "3+5", "3+5 ", "23 * 17", "5=", "42 =", "=", "＝", "a=", "x=3=", "x = 5 =", "total =", "3+5==", "1+1 ==", "3!=",
        "1+1!=", "3+5<=", "3+5>=", "3+5=8", "3+5=\n", "3+=", "i += 1", "i+=", "C++=", "a+b=", "x+5=", "1/0=", "5/(3-3)=",
        "(2+3=", "2+3)=", "1.2.3=", "1+2.3.4=", "2026-12-22=", "12/25/2026=", "138-0013-8000=", "010-62781234=",
        "+86 138 0013 8000=", "let x = 3 + 5", "if (a == 1) {", "font-size=", "<a href=", "export PATH=", "?page=",
        "https://example.com/?q=1+1=", "http://a.com/p?x=1-2=", "www.example.com/a/1-1=", "等于=", "价格=",
    ])
    func nothingWhereThereIsNoSum(_ before: String) {
        InlineAnswer079.nothingInAnySetting(before)
    }

    @Test(arguments: ["3+5=8", " apples", "。", "x"])
    func nothingBeforeTheEndOfALine(_ after: String) {
        InlineAnswer079.nothing("3+5=", after: after)
    }
}
