import Foundation
import Testing
@testable import AllInOneIMECore

struct MessagesThatAreOnlyADayAcceptanceTests {
    typealias Cut = ConversationCutUnderItsDateAcceptanceTests
    typealias Days = MessageDaysAcceptanceTests
    typealias WindowPlace = Days.WindowPlace

    static let messages = ["5号", "21号", "3月", "12月", "2026年", "5号 14:32"]
    static let dateLines = [
        "12月21日", "12/21/2026", "21.12.2026", "Monday, 12/21", "12/21 14:32", "Tue 2026-12-22", "Dec 21 14:32", "Dec 21 at 2:23 PM",
        "12月21日(月)", "12月21日（週一）", "十二月二十一日",
    ]
    static let around = ["Ann: which day is it due?", "Bob: let me look", "Ann: thanks", "Bob: here it is", "Ann: good"]

    static func with(_ line: String, at position: Int, in messages: [String] = around) -> [String] {
        var messages = messages
        messages.insert(line, at: position)
        return messages
    }

    static func chip(_ messages: [String]) -> String {
        FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages)).chip(InterfaceWords(language: "en"))
    }

    @Test(arguments: messages)
    func itIsNoDateLine(_ message: String) { #expect(!MessageDates.isDateLine(message)) }

    @Test(arguments: messages)
    func aCutNeverPutsItOnTop(_ message: String) {
        for position in 0...Self.around.count {
            let all = Self.with(message, at: position)
            for limit in (all.last ?? "").count...Cut.joined(all).count {
                let plain = all.indices.lazy.map { Cut.joined(all[$0...]) }.first { $0.count <= limit }
                #expect(Cut.text(all, limit: limit) == plain, "at \(position), limit \(limit)")
            }
        }
    }

    @Test(arguments: messages)
    func underADateTheCutKeepsThatDateAndNotTheMessage(_ message: String) {
        let kept = ["Bob: here it is", "Ann: good"]
        let wanted = Cut.joined([Cut.monday] + kept)
        func cut(_ middle: String) -> String {
            let all = [Cut.monday, "Ann: a long first message of the day, cut away", middle, "Bob: also a long one, cut away"] + kept
            return Cut.text(all, limit: wanted.count)
        }
        #expect(cut("ok") == wanted, "the premise")
        #expect(cut(message) == wanted)
    }

    @Test(arguments: messages, WindowPlace.allCases)
    func amongClockTimesTheDaysStayUnknown(_ message: String, _ place: WindowPlace) {
        for position in 0...Days.clockConversation.count {
            Days.expectWindow(Self.with(message, at: position, in: Days.clockConversation), .clockOnly, place)
        }
    }

    @Test(arguments: messages, WindowPlace.allCases)
    func amongMessagesWithoutTimesTheDaysStayUnknown(_ message: String, _ place: WindowPlace) {
        for position in 0...Self.around.count {
            let prompt = place.prompt(Self.with(message, at: position))
            let notes = [Days.noDateSentence, Days.clockOnlySentence].map { Days.times($0, in: prompt) }
            #expect(notes.reduce(0, +) == 1, "\(prompt)")
        }
    }

    @Test(arguments: messages, WindowPlace.allCases)
    func theNoteStaysWhenTheMessageIsWhatACutLeaves(_ message: String, _ place: WindowPlace) {
        let kept = [message, "Bob Jones 14:25 ok"]
        let prompt = place.prompt(["Alice Smith 14:23 a long first message, cut away"] + kept, limit: Cut.joined(kept).count)
        #expect(prompt == place.expected(Cut.joined(kept), .clockOnly))
    }

    @Test(arguments: messages)
    func thePanelCountsItAsAMessage(_ message: String) {
        for position in 0...Self.around.count {
            #expect(Self.chip(Self.with(message, at: position)) == "Slack: conversation, 6 messages", "at \(position)")
        }
        #expect(Self.chip([message]) == "Slack: conversation, 1 message")
    }

    @Test(arguments: dateLines)
    func aCalendarDateStaysADateLine(_ line: String) {
        #expect(MessageDates.isDateLine(line))
        let kept = ["Bob: here it is", "Ann: good"]
        let wanted = Cut.joined([line] + kept)
        #expect(Cut.text([line, "Ann: a long first message of the day, cut away"] + kept, limit: wanted.count) == wanted)
        #expect(Self.chip(Self.with(line, at: 0)) == "Slack: conversation, 5 messages")
        for place in WindowPlace.allCases { Days.expectWindow(Self.with(line, at: 0), .aDay, place) }
    }
}
