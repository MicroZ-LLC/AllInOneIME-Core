import Foundation
import Testing
@testable import AllInOneIMECore

struct DaysAndClockWordsAcceptanceTests {
    typealias Days = MessageDaysAcceptanceTests
    typealias Place = MessageDaysAcceptanceTests.WindowPlace
    typealias OwnWords = MessageDaysOwnWordsAcceptanceTests

    static let timesOfDay = ["早", "早上", "中午", "晚上", "5pm", "5 PM", "三点", "晚上八点", "晚点", "may", "May", "午前", "午後"]
    static let daysWithATimeOfDay = [
        "昨天晚上", "今天早上", "前天中午", "周一早上", "星期三晚上", "週一早上", "Yesterday 2:23 PM", "Monday 9:10 AM", "昨日 午後2:23",
    ]
    static let messagesThatBeginWithTheirClock = [
        "2:24 December 31st", "2:24 Monday", "2:24 Today", "14:24 Yesterday", "2:24 PM December 31st", "下午2:24 12月25日", "14:24 昨天",
        "午後2:24 昨日",
    ]
    static let dateLines = [
        "12/21/2026", "12/21/26", "21.12.2026", "Monday, 12/21", "12月21日星期一", "十二月二十一日",
        "12月21日(月)", "12/21(月)", "12月21日（週一）", "2026年12月21日(月)",
    ]
    static let namedDays = [
        "昨日", "今日", "一昨日", "月曜日", "火曜日", "水曜日", "木曜日", "金曜日", "土曜日", "日曜日",
        "週一", "週二", "週三", "週四", "週五", "週六", "週日",
    ]
    static let eastAsianClocks = ["午前10:30", "午後2:23", "午前 10:30", "午後 2:23"]
    static let messagesWithADayCharacter = [
        "水", "火", "金土", "土曜の会議", "周一例会", "週一例會", "月曜は休みです", "水曜日に会いましょう", "火を消して",
    ]

    static func joined(_ messages: some Sequence<String>) -> String { messages.joined(separator: "\n") }

    static func front(_ messages: [String]) -> FrontContext {
        FrontContext(app: "Slack", source: .conversation(name: nil, messages: messages))
    }

    static func cut(_ messages: [String], toFit kept: [String]) -> String { front(messages).text(limit: joined(kept).count) }

    static func messagesCounted(_ messages: [String]) -> String { front(messages).chip(InterfaceWords(language: "en")) }

    @Test(arguments: timesOfDay, Place.allCases)
    func aTimeOfDayWithoutADateTellsNoDay(_ line: String, _ place: Place) {
        #expect(!MessageDates.isDayLine(line))
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .clockOnly, place)
        Days.expectWindow([line], .clockOnly, place)
    }

    @Test(arguments: Place.allCases)
    func onlyTimesOfDayTellNoDay(_ place: Place) {
        Days.expectWindow(Self.timesOfDay, .clockOnly, place)
    }

    @Test(arguments: daysWithATimeOfDay, Place.allCases)
    func aDayWithATimeOfDaySaysTheDay(_ line: String, _ place: Place) {
        #expect(MessageDates.isDayLine(line))
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .aDay, place)
    }

    @Test(arguments: messagesThatBeginWithTheirClock, Place.allCases)
    func aLineThatBeginsWithItsClockTellsNoDay(_ line: String, _ place: Place) {
        #expect(!MessageDates.isDayLine(line) && !MessageDates.isDateLine(line))
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .clockOnly, place)
    }

    @Test(arguments: messagesThatBeginWithTheirClock)
    func theDateAboveALineThatBeginsWithItsClockStaysTheDateOfWhatFollows(_ line: String) {
        let date = "Monday, December 21st", newest = ["Bob 14:30 ok", "Ann 14:31 good"]
        let messages = [date, "Ann 14:01 the oldest message of the day", line] + newest
        for kept in [[date, line] + newest, [date] + newest] {
            #expect(Self.cut(messages, toFit: kept) == Self.joined(kept))
        }
    }

    @Test(arguments: messagesThatBeginWithTheirClock)
    func aLineThatBeginsWithItsClockIsCountedAsAMessage(_ line: String) {
        #expect(Self.messagesCounted(["Monday, December 21st", line, "Bob: ok"]) == "Slack: conversation, 2 messages")
    }

    @Test(arguments: dateLines)
    func theseAreDateLines(_ line: String) {
        #expect(MessageDates.isDateLine(line) && MessageDates.isDayLine(line))
        #expect(Self.messagesCounted([line, "Ann: hi", "Bob: ok"]) == "Slack: conversation, 2 messages")
    }

    @Test(arguments: dateLines)
    func aCutPutsTheseDatesBackOnTopUnchanged(_ line: String) {
        let kept = [line, "Bob 14:30 ok", "Ann 14:31 good"]
        #expect(Self.cut([line, "Ann 14:01 the oldest message of the day"] + kept.dropFirst(), toFit: kept) == Self.joined(kept))
    }

    @Test(arguments: dateLines + namedDays, Place.allCases)
    func theseLinesSayTheDay(_ line: String, _ place: Place) {
        #expect(MessageDates.isDayLine(line))
        OwnWords.expectAnywhere(line, in: Days.clockConversation, .aDay, place)
    }

    @Test(arguments: namedDays)
    func aNamedDayIsNoDate(_ line: String) { #expect(!MessageDates.isDateLine(line)) }

    @Test(arguments: eastAsianClocks, Place.allCases)
    func aJapaneseClockIsReadAsTheChineseOneIs(_ clock: String, _ place: Place) {
        let chinese = clock.replacingOccurrences(of: "午前", with: "上午").replacingOccurrences(of: "午後", with: "下午")
        #expect(MessageTime(clock) == MessageTime(chinese) && MessageTime(clock)?.hadMeridiem == true)
        #expect(ChatTranscript.isTime(clock) && AutoLanguage.isTimeOrDate(clock) && !MessageDates.isDayLine(clock))
        for message in [clock, "[\(clock)] 田中: はい", "田中 \(clock) はい"] { Days.expectWindow([message], .clockOnly, place) }
    }

    @Test(arguments: messagesWithADayCharacter)
    func aMessageWithADayCharacterIsAMessage(_ message: String) {
        #expect(!MessageDates.isTime(message) && !MessageDates.isDayLine(message) && !AutoLanguage.isTimeOrDate(message))
        #expect(!ChatTranscript.isTime(message) && AutoLanguage.messageText("はい\n" + message) == "はい\n" + message)
        #expect(Self.messagesCounted([message, "Bob: ok"]) == "Slack: conversation, 2 messages")
        Days.expectWindow([message, "Bob: ok"], .noDateOrTime, .question)
    }
}

extension DaysAndClockWordsAcceptanceTests {
    static func message(_ length: Int) -> String { "Ann: " + String(repeating: "a", count: length - 5) }

    @Test(arguments: [201, 400, 3000])
    func aMessageLongerThan200CharactersIsNotGivenUpForTheDate(_ length: Int) {
        let kept = [Self.message(length), "Bob: ok"]
        #expect(Self.cut(["Tue 2026-12-22", "Ann: the oldest"] + kept, toFit: kept) == Self.joined(kept))
    }

    @Test(arguments: [15, 120, 200])
    func aMessageOfAtMost200CharactersIsGivenUpForTheDate(_ length: Int) {
        let kept = [Self.message(length), "Bob: ok"]
        #expect(Self.cut(["Tue 2026-12-22", "Ann: the oldest"] + kept, toFit: kept) == "Tue 2026-12-22\nBob: ok")
    }

    @Test func aShortMessageIsNotGivenUpEitherWhenALongOneWouldHaveToFollow() {
        let kept = ["A: ok", Self.message(201), "Bob: ok"]
        #expect(Self.cut(["Tue 2026-12-22", "Ann: the oldest"] + kept, toFit: kept) == Self.joined(kept))
    }

    @Test func aLongMessageStaysUnderTheDateWhenShortOnesMakeTheRoom() {
        let kept = ["Ann: a short one", Self.message(300), "Bob: ok"]
        #expect(Self.cut(["Tue 2026-12-22", "Ann: the oldest"] + kept, toFit: kept)
            == Self.joined(["Tue 2026-12-22"] + kept.dropFirst()))
    }
}

extension DaysAndClockWordsAcceptanceTests {
    static let pauses = [
        ("午前9:00", "午後1:00"), ("午前9:00", "午前10:00"), ("昨日 14:32", "今日 09:00"), ("一昨日 10:00", "昨日 10:00"),
        ("月曜日 23:00", "火曜日 08:00"), ("週一 10:00", "週二 10:00"), ("12月21日(月) 10:00", "12月22日(火) 10:00"),
        ("2026年12月21日(月) 23:00", "2026年12月22日(火) 08:00"), ("12月21日（週一） 10:00", "12月22日（週二） 10:00"),
        ("12/21(月) 10:00", "12/21(月) 15:00"), ("12月21日星期一 10:00", "12月21日星期一 12:00"),
    ]
    static let noPauses = [("午前10:00", "午前10:59"), ("午後0:30", "午後1:00"), ("昨日 14:32", "昨日 15:00"), ("午前9:00", "13:00")]
    static let dayPairs = [("昨日", "今日"), ("月曜日", "火曜日"), ("週一", "週二"), ("12月21日(月)", "12月22日(火)"), ("12月21日（週一）", "12月22日（週二）")]

    @Test(arguments: pauses)
    func aLongPauseBetweenTheseTimesIsSeen(_ before: String, _ after: String) {
        let span = ConversationSpanTests(), latest = span.stamped(after, 10)
        span.expectCut(span.stamped(before, 2) + latest, from: latest)
    }

    @Test(arguments: noPauses)
    func noLongPauseIsSeenBetweenTheseTimes(_ before: String, _ after: String) {
        let span = ConversationSpanTests(), all = span.stamped(before, 2) + span.stamped(after, 10)
        span.expectCut(all, from: all)
    }

    @Test(arguments: dayPairs)
    func theseDayLinesGiveTheirDayToTheClockTimesUnderThem(_ first: String, _ second: String) {
        let span = ConversationSpanTests(), latest = [second] + span.stamped("08:00", 10)
        span.expectCut([first, "[23:00] Ann: earlier"] + latest, from: latest)
    }

    @Test(arguments: messagesThatBeginWithTheirClock)
    func aLineThatBeginsWithItsClockCountsAmongTheTenMessagesAfterAPause(_ line: String) {
        let span = ConversationSpanTests(), latest = span.stamped("16:00", 9) + [line]
        span.expectCut(span.stamped("08:00", 2) + latest, from: latest)
    }

    @Test(arguments: ["8:02 December 31st", "8:02 Monday", "8:02 Today", "08:02 昨天", "08:02 12月25日"])
    func aLineThatBeginsWithItsClockDoesNotEndTheDayAboveIt(_ line: String) {
        let span = ConversationSpanTests(), date = "Monday, December 21st", latest = span.stamped("16:00", 10)
        let earlier = span.stamped("08:00", 2) + [line] + span.stamped("08:05", 1)
        let messages = ["Zed: the oldest message", date] + earlier + latest
        #expect(span.sent(messages, limit: Self.joined(messages).count - 1) == Self.joined([date] + latest))
    }
}
