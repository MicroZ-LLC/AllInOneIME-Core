import Foundation
import Testing
@testable import AllInOneIMECore

struct DaysBesideAClockInMessagesAcceptanceTests {
    typealias OnlyADay = MessagesThatAreOnlyADayAcceptanceTests
    typealias Days = MessageDaysAcceptanceTests
    typealias Cut = ConversationCutUnderItsDateAcceptanceTests

    struct ClockFirst: Sendable, CustomTestStringConvertible {
        let clock: String
        let day: String
        var hoursEarlier = "08:00"
        var aMinuteLater = "14:33"

        var message: String { clock + " " + day }
        var testDescription: String { message }
    }

    static let clockFirst = [
        ClockFirst(clock: "14:32", day: "5号"), ClockFirst(clock: "14:32", day: "21号"), ClockFirst(clock: "14:32", day: "12月"),
        ClockFirst(clock: "2:23 PM", day: "5号", hoursEarlier: "8:00 AM", aMinuteLater: "2:24 PM"),
        ClockFirst(clock: "下午 2:23", day: "5号", hoursEarlier: "上午 8:00", aMinuteLater: "下午 2:24"),
        ClockFirst(clock: "14:32", day: "５号"), ClockFirst(clock: "14:32", day: "２１号"), ClockFirst(clock: "１４：３２", day: "５号"),
    ]
    static let dayWords = ["昨天 14:32", "周三", "月曜日", "Yesterday", "昨天 １４：３２"]
    static let inWideDigits: [(wide: String, narrow: String)] = [
        ("５号", "5号"), ("２１号", "21号"), ("３月", "3月"), ("１２月", "12月"), ("２０２６年", "2026年"), ("５号 14:32", "5号 14:32"), ("５号 １４：３２", "5号 14:32"),
    ]

    static func expectAMessage(_ message: String) {
        let suite = OnlyADay()
        suite.itIsNoDateLine(message)
        suite.aCutNeverPutsItOnTop(message)
        suite.underADateTheCutKeepsThatDateAndNotTheMessage(message)
        suite.thePanelCountsItAsAMessage(message)
    }

    static func notes(_ messages: [String], _ place: Days.WindowPlace) -> [Int] {
        let prompt = place.prompt(messages)
        return [Days.noDateSentence, Days.clockOnlySentence].map { Days.times($0, in: prompt) }
    }

    @Test(arguments: clockFirst)
    func aMessageThatBeginsWithItsClockIsAMessageAndItsClockIsKnown(_ stamped: ClockFirst) {
        #expect(MessageDates.time(of: stamped.message) == stamped.clock)
        Self.expectAMessage(stamped.message)
        for place in Days.WindowPlace.allCases {
            Days.expectWindow([stamped.message], .clockOnly, place)
            for messages in [OnlyADay.around, Days.clockConversation] {
                for position in 0...messages.count { Days.expectWindow(OnlyADay.with(stamped.message, at: position, in: messages), .clockOnly, place) }
            }
        }
    }

    @Test(arguments: clockFirst)
    func theLongPauseBeforeItIsFound(_ stamped: ClockFirst) {
        let earlier = (1...3).map { "[\(stamped.hoursEarlier)] Bob: an earlier message \($0)" }
        let later = [stamped.message] + (1...9).map { "[\(stamped.aMinuteLater)] Bob: message \($0)" }
        let messages = [Cut.monday, "Ann: the oldest message"] + earlier + later
        #expect(Cut.text(messages, limit: Cut.joined(messages).count - 1) == Cut.joined([Cut.monday] + later))
    }

    @Test(arguments: ["08:00 5号", "08:00 ５号", "８：００ ５号"])
    func theLongPauseAfterItIsFound(_ message: String) {
        let later = (1...10).map { "[12:00] Bob: message \($0)" }
        let messages = [Cut.monday, "Ann: the oldest message", "[07:58] Bob: early", "[07:59] Bob: early too", message] + later
        #expect(Cut.text(messages, limit: Cut.joined(messages).count - 1) == Cut.joined([Cut.monday] + later))
    }

    @Test(arguments: dayWords, Days.WindowPlace.allCases)
    func aDayWordStillTellsTheDay(_ word: String, _ place: Days.WindowPlace) {
        #expect(!MessageDates.isDateLine(word))
        Days.expectWindow([word, "Ann: good"], .aDay, place)
        for messages in [OnlyADay.around, Days.clockConversation, OnlyADay.with("5号", at: 2), OnlyADay.with("14:32 5号", at: 2)] {
            for position in 0...messages.count { Days.expectWindow(OnlyADay.with(word, at: position, in: messages), .aDay, place) }
        }
    }

    @Test(arguments: inWideDigits.indices)
    func inWideDigitsAMessageThatIsOnlyADayIsTheSame(_ index: Int) {
        let message = Self.inWideDigits[index].wide
        Self.expectAMessage(message)
        for place in Days.WindowPlace.allCases {
            OnlyADay().amongClockTimesTheDaysStayUnknown(message, place)
            OnlyADay().amongMessagesWithoutTimesTheDaysStayUnknown(message, place)
            OnlyADay().theNoteStaysWhenTheMessageIsWhatACutLeaves(message, place)
        }
    }

    @Test(arguments: inWideDigits.indices, Days.WindowPlace.allCases)
    func inWideDigitsTheSameNoteIsSent(_ index: Int, _ place: Days.WindowPlace) {
        let (wide, narrow) = Self.inWideDigits[index]
        let different = (0...OnlyADay.around.count).filter { position in
            Self.notes(OnlyADay.with(wide, at: position), place) != Self.notes(OnlyADay.with(narrow, at: position), place)
        }
        #expect(different.isEmpty, "\(wide) and \(narrow) at \(different): \(Self.notes([wide], place)), \(Self.notes([narrow], place))")
    }
}
