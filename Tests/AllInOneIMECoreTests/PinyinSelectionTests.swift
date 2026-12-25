import Foundation
import Testing
@testable import AllInOneIMECore

struct PinyinSelectionTests {
    @Test(arguments: ["nihao\n", "nihao\r\n", "\n  nihao \n", "nihao\u{2029}"])
    func aWholeLineIsTakenWithItsLineBreak(line: String) throws {
        #expect(try #require(PinyinSelection(line) { _ in false }).typed == "nihao")
        #expect(PinyinSelection.keepingBlanks(of: line, around: "你好") == line.replacingOccurrences(of: "nihao", with: "你好"))
    }

    @Test(arguments: ["ni\nhao", "nihao\nma\n", "\n", "\r\n"])
    func aLineBreakInsideIsNotTaken(lines: String) {
        #expect(PinyinSelection(lines) { _ in false } == nil)
    }
}
