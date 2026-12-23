import Testing
@testable import AllInOneIMECore

struct RewriteNumbersLengthTests {
    @Test(arguments: [19, 20, 60, 400]) func aLongChineseNumberIsReadOrLeftNeverACrash(_ count: Int) {
        let nines = String(repeating: "九", count: count)
        #expect(RewriteNumbers.chineseValue("九十九点" + nines).map { $0 > 99.9 && $0 <= 100 } == true)
        #expect(RewriteNumbers.chineseValue(nines + "点五") == nil)
    }

    @Test(arguments: ["hundred", "million"]) func aLongRunOfEnglishNumberWordsIsNoCrash(_ word: String) {
        let run = Array(repeating: word, count: 200).joined(separator: " ")
        #expect(!RewriteCheck.compare(original: "We need " + run + " parts", rewrite: "We need five hundred parts").changed.isEmpty)
    }

    static let nines = String(repeating: "9", count: 400)

    static let huge: [String] = [
        "两三万亿亿颗", "一两千亿亿颗", "三五亿亿亿颗", "2到3万亿亿颗", "\(String(repeating: "亿", count: 60))颗",
        "\(String(repeating: "九", count: 400))颗", "\(nines) parts", "\(nines)月\(nines)日", "$\(nines)", "\(nines)%", "\(nines):\(nines)",
    ]

    @Test(arguments: huge)
    func aHugeNumberIsNoCrash(_ number: String) {
        for (long, short) in [("大概\(number)", "大概三颗"), ("About \(number)", "About 3")] {
            _ = RewriteCheck.compare(original: long, rewrite: short)
            _ = RewriteCheck.compare(original: short, rewrite: long)
        }
    }

    @Test func shortDecimalsStayAsTheyWere() {
        #expect(RewriteNumbers.chineseValue("三点零五") == 3.05 && RewriteNumbers.chineseValue("九十九点九") == 99.9)
    }
}
