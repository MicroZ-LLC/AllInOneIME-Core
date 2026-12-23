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

    @Test func shortDecimalsStayAsTheyWere() {
        #expect(RewriteNumbers.chineseValue("三点零五") == 3.05 && RewriteNumbers.chineseValue("九十九点九") == 99.9)
    }
}
