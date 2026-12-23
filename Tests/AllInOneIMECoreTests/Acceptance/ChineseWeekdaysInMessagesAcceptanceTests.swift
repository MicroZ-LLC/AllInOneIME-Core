import Foundation
import Testing
@testable import AllInOneIMECore

struct ChineseWeekdaysInMessagesAcceptanceTests {
    typealias Days = MessageDaysAcceptanceTests
    typealias Cut = ConversationCutUnderItsDateAcceptanceTests
    typealias Place = Days.WindowPlace

    static let weekdays = ["一", "二", "三", "四", "五", "六"].flatMap { ["星期" + $0, "周" + $0] }
    static let lines = weekdays + ["星期三 14:32", "周三 14:32", "12月16日 星期三 14:32", "十二月十六日", "星期三14:32"]
    static let dividers = ["星期三", "周三", "星期三 14:32", "周三 14:32", "星期三14:32"]
    static let timesBetween = [["星期三 14:33"], ["周三", "14:33"], ["12月16日 星期三 14:33"], ["星期三14:33"]]

    static let shots = (dividers + ["星期一", "周六", "12月16日 星期三 14:32"]).map {
        Days.Shot(days: .aDay, lines: [.centred($0), .them("周报什么时候交？"), .me("今天下班前")],
                  labelled: "them: [\($0)] 周报什么时候交？\nme: 今天下班前")
    }

    @Test(arguments: lines)
    func theLineIsATimeAndTellsTheDay(_ line: String) {
        #expect(MessageDates.isTime(line), "a time")
        #expect(MessageDates.isDayLine(line), "a day line")
    }

    @Test(arguments: lines, Place.allCases)
    func aWindowWithThatLineSaysNothingAboutUnknownDays(_ line: String, _ place: Place) {
        Days.expectWindow([line, "Ann: hi", "Bob: ok"], .aDay, place)
        MessageDaysOwnWordsAcceptanceTests.expectAnywhere(line, in: Days.clockConversation, .aDay, place)
    }

    @Test(arguments: lines)
    func aMessageWithThatStampSaysNothingAboutUnknownDays(_ line: String) {
        let text = "them: [\(line)] 周报什么时候交？\nme: 今天下班前"
        #expect(MessageDates.note(on: text) == nil)
        Days.expectSaid(.aDay, in: Prompt.replyMessage(ReplyContext(intent: "say yes", screenshot: text)))
    }

    @Test(arguments: shots)
    func aScreenshotWithThatTimeSaysNothingAboutUnknownDays(_ shot: Days.Shot) throws {
        let suite = Days()
        suite.aReplyToAScreenshotSaysWhatItsTimesTell(shot)
        try suite.aQuestionAboutAChatScreenshotSaysWhatItsTimesTell(shot)
        for destination in QuestionScreenshotDatesTests.Destination.allCases {
            try suite.aHandOffOfAChatScreenshotSaysWhatItsTimesTell(shot, destination)
        }
    }

    @Test(arguments: dividers)
    func aCutInsideThatDayNeverGetsTheDateOfAnOlderDay(_ divider: String) {
        let date = "2026/12/14", day = [divider] + (1...6).map { "Ann: message \($0) of that day" }
        let messages = [date, "Bob: an older message", "Ann: another older one"] + day
        for limit in day[6].count...(Cut.joined(day).count + 1 + date.count) {
            let kept = day.indices.lazy.map { Cut.joined(day[$0...]) }.first { $0.count <= limit }
            #expect(Cut.text(messages, limit: limit) == kept, "limit \(limit)")
        }
    }

    @Test(arguments: TranscriptTimesRedactionTests.splitValues, timesBetween)
    func aValueSplitAroundThatTimeIsHiddenWhole(_ value: SplitValue, _ between: [String]) throws {
        let suite = TranscriptTimesRedactionTests()
        try suite.aValueSplitAroundATimeIsHiddenInAQuestionPrompt(value: value, between: between)
        try suite.aValueSplitAroundATimeIsHiddenInAReplyPrompt(value: value, between: between)
        try suite.aValueSplitAroundATimeIsHiddenInAHandOff(value: value, between: between)
        try suite.aTimeDoesNotChangeTheHiddenCountSoTheImageStaysBack(value: value, between: between)
    }

    @Test(arguments: timesBetween)
    func aCardNumberSentInTwoMessagesIsHiddenWhole(_ between: [String]) throws {
        let times = between.map { Days.Shot.Line.centred($0) }
        let shot = Days.Shot(days: .aDay, lines: [.them("卡号多少？"), .me("我的卡号是 4111 1111")] + times + [.me("1111 1111")], labelled: "")
        let screen = shot.screen, rig = TranscriptTimesRedactionTests()
        let reply = ReplyContext.make(intent: "say yes", selection: nil, message: nil, screen: screen, field: nil, provider: .anthropic)
        for prompt in [rig.questionPrompt(screen.text), Prompt.replyMessageWithLayers(reply)] {
            let (sent, redaction) = try rig.hidden(prompt)
            #expect(!sent.contains("1111") && redaction.count == 1, "\(sent)")
            rig.expectTimes(between, in: sent)
        }
        let handedOff = try rig.handOff(screen.text)
        #expect(!handedOff.sent.contains("1111") && handedOff.count == 1, "\(handedOff.sent)")
        rig.expectTimes(between, in: handedOff.sent)
    }
}
