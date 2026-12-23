import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

private let numbersThatAreNoDates = [
    "1,000", "$1,000", "1,299.00", "¥1,000", "12.50",
    "42", "1,000,000",
    "212-555-0100", "555-0100", "212.555.0100", "138-0013-8000",
    "1.2.3", "10.2", "2.10.1", "v1.2.3",
    "3-2", "3:2", "102:98", "10-12",
    "192.168.1.10",
]

@Suite(FrontContextSwitchedOn())
struct MessageRowDatesTests {
    func saysDatesAreUnknown(_ prompt: String) -> Bool {
        prompt.contains(Prompt.undatedMessages)
    }

    func promptFor(_ messages: [String]) -> String {
        let front = FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages))
        return Prompt.withFrontContext("what now?", front, limit: 4000)
    }

    @Test(arguments: [
        "Bob 10:30 two lines",
        "Alice Smith 10:30 AM hello there",
        "张三 10:30 你好",
        "Bob Yesterday 9:10 PM ok",
        "王芳 昨天 14:32 明天见",
        "Ann 10:30 Can we move the review to Friday?",
        "Bob 2026-10-03 09:15 done",
    ])
    func aMessageRowWithSenderTimeAndTextIsDated(line: String) {
        #expect(MessageDates.isDated(line))
    }

    @Test(arguments: [
        "昨天 14:32",
        "October 3, 2026",
        "Yesterday 9:10 PM",
        "Alice 10:32: hi",
        "Bob, Oct 3 at 10:32 AM: ok",
        "[2026-10-03 09:15] Bob: ok",
        "Bob: ok [10:32]",
        "下午 2:23",
        "2026年11月30日",
        "3月5日",
        "11/30/26",
        "Nov 30, 2026",
        "Today at 3 PM",
        "今天",
        "Monday",
        "星期一",
        "12-05 14:32",
    ])
    func aDateOrTimeReadWithAMessageIsStillDated(line: String) {
        #expect(MessageDates.isDated(line))
    }

    @Test(arguments: numbersThatAreNoDates)
    func aNumberAloneOnALineIsNotADate(number: String) {
        #expect(!MessageDates.isDated(number))
    }

    @Test(arguments: numbersThatAreNoDates)
    func aNumberAfterASenderIsNotADate(number: String) {
        #expect(!MessageDates.isDated("Bob: \(number)"))
    }

    @Test(arguments: numbersThatAreNoDates)
    func aNumberInBracketsIsNotADate(number: String) {
        #expect(!MessageDates.isDated("[\(number)] ok"))
    }

    @Test(arguments: numbersThatAreNoDates)
    func aNumberAtTheHeadOfALineIsNotADate(number: String) {
        #expect(!MessageDates.isDated("\(number): ok"))
    }

    @Test(arguments: [
        "Alice: lunch at 12:30?",
        "see you at 14:30 by the door",
        "let's meet 10:30 tomorrow",
        "明天 10:30 开会",
        "Tomorrow 10:30 works for me",
    ])
    func aTimeInAMessagesOwnWordsIsNotADate(line: String) {
        #expect(!MessageDates.isDated(line))
    }

    @Test func anUndatedConversationWithAPriceKeepsTheNote() {
        let prompt = promptFor(["Alice: how much is it?", "1,000", "Bob: ok"])
        #expect(saysDatesAreUnknown(prompt), "\(prompt)")
    }

    @Test func aConversationDatedOnlyByMessageRowsHasNoNote() {
        let prompt = promptFor(["Bob 10:30 two lines", "Alice Smith 10:31 AM hello there", "张三 10:32 你好"])
        #expect(!saysDatesAreUnknown(prompt), "\(prompt)")
        #expect(prompt.contains("Bob 10:30 two lines"), "\(prompt)")
    }
}
