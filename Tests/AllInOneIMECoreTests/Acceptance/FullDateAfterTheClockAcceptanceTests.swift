import Foundation
import Testing
@testable import AllInOneIMECore

struct FullDateAfterTheClockAcceptanceTests {
    typealias Days = MessageDaysAcceptanceTests
    typealias Place = MessageDaysAcceptanceTests.WindowPlace
    typealias OwnWords = MessageDaysOwnWordsAcceptanceTests
    typealias Words = DaysAndClockWordsAcceptanceTests

    static let stamps = [
        "9:41 AM · Dec 21, 2026", "14:32 2026-12-22", "10:32, 12/21/2026", "下午2:23 2026年12月21日", "9:41 AM, December 21, 2026",
    ]
    static let hoursWithADay = ["Yesterday at 9 AM", "Monday 5pm", "Today at 9 a.m.", "Dec 21 at 5 PM"]
    static let hoursAlone = ["5pm", "5 PM", "9 a.m."]
    static let wordsAfterTheClock = ["Alice 2:23 PM Today I can't come", "2:24 December 31st", "14:24 昨天", "Bob 14:23 the deadline is 2026-12-31"]
    static let bareFractions = ["9/10", "24/7", "1/2", "10/10", "12/21"]
    static let datesWithASlash = ["Monday, 12/21", "12/21(月)", "12/21/2026", "12/21/26", "12/21 14:32"]
    static let monday = "Monday, December 21st"
    static let newest = ["Bob 14:30 ok", "Ann 14:31 good"]
    static let oldest = "Ann 14:01 the oldest message of the day"

    static func expectKeptOnTop(_ date: String) {
        let kept = [date] + newest
        #expect(Words.cut([date, oldest] + newest, toFit: kept) == Words.joined(kept))
    }

    @Test(arguments: stamps, Place.allCases)
    func aLineThatIsAClockAndAFullDateTellsTheDay(_ stamp: String, _ place: Place) {
        Days.expectWindow([stamp, "Bob: ok"], .aDay, place)
        OwnWords.expectAnywhere(stamp, in: Days.clockConversation, .aDay, place)
    }

    @Test(arguments: stamps, Place.allCases)
    func aMessageStampedWithAClockAndAFullDateTellsTheDay(_ stamp: String, _ place: Place) {
        for message in ["Bob \(stamp)", "Bob \(stamp) hi", "张三 \(stamp) 你好"] {
            Days.expectWindow([message], .aDay, place)
            OwnWords.expectAnywhere(message, in: Days.clockConversation, .aDay, place)
        }
    }

    @Test(arguments: stamps)
    func aLineThatIsAClockAndAFullDateIsADateLine(_ stamp: String) {
        #expect(MessageDates.isDateLine(stamp) && MessageDates.isDayLine(stamp))
        #expect(Words.messagesCounted([stamp, "Ann: hi", "Bob: ok"]) == "Slack: conversation, 2 messages")
    }

    @Test(arguments: stamps)
    func aCutKeepsAClockAndAFullDateOnTop(_ stamp: String) { Self.expectKeptOnTop(stamp) }

    @Test(arguments: hoursWithADay, Place.allCases)
    func aDayWithAnHourTellsTheDay(_ line: String, _ place: Place) {
        #expect(MessageDates.isDayLine(line))
        Days.expectWindow([line, "Alice: are you there?", "Bob: ok"], .aDay, place)
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .aDay, place)
    }

    @Test(arguments: hoursAlone, Place.allCases)
    func anHourAloneTellsNoDay(_ line: String, _ place: Place) {
        #expect(!MessageDates.isDayLine(line) && !MessageDates.isDateLine(line))
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .clockOnly, place)
    }

    @Test(arguments: wordsAfterTheClock, Place.allCases)
    func aDayWithoutAYearAfterTheClockBelongsToTheMessage(_ message: String, _ place: Place) {
        #expect(!MessageDates.isDayLine(message) && !MessageDates.isDateLine(message))
        Days.expectWindow([message], .clockOnly, place)
        OwnWords.expectAnywhere(message, in: Days.clockConversation, .clockOnly, place)
    }

    @Test(arguments: Place.allCases)
    func aBracketedClockAndDateTellsTheDay(_ place: Place) {
        Days.expectWindow(["[14:32, 2026-12-22] Bob: hi"], .aDay, place)
        OwnWords.expectAnywhere("[14:32, 2026-12-22] Bob: hi", in: Days.clockConversation, .aDay, place)
    }
}

extension FullDateAfterTheClockAcceptanceTests {
    @Test(arguments: bareFractions)
    func aMessageThatIsOnlyTwoNumbersIsCounted(_ message: String) {
        #expect(!MessageDates.isDateLine(message))
        #expect(Words.messagesCounted([message, "Bob: ok"]) == "Slack: conversation, 2 messages")
        #expect(Words.messagesCounted([Self.monday, "Ann: how was it?", message]) == "Slack: conversation, 2 messages")
    }

    @Test(arguments: bareFractions)
    func aMessageThatIsOnlyTwoNumbersIsNeverPutOnTopOfACut(_ message: String) {
        let messages = [message, Self.oldest] + Self.newest
        #expect(Words.cut(messages, toFit: [message] + Self.newest) == Words.joined(Self.newest))
    }

    @Test(arguments: bareFractions)
    func theDateAboveAMessageThatIsOnlyTwoNumbersIsTheOneACutKeeps(_ message: String) {
        let messages = [Self.monday, Self.oldest, message] + Self.newest
        for kept in [[Self.monday, message] + Self.newest, [Self.monday] + Self.newest] {
            #expect(Words.cut(messages, toFit: kept) == Words.joined(kept))
        }
    }

    @Test(arguments: datesWithASlash)
    func aDateWithMoreThanTwoNumbersIsADateLine(_ line: String) {
        #expect(MessageDates.isDateLine(line) && MessageDates.isDayLine(line))
        #expect(Words.messagesCounted([line, "Ann: hi", "Bob: ok"]) == "Slack: conversation, 2 messages")
        Self.expectKeptOnTop(line)
    }
}
