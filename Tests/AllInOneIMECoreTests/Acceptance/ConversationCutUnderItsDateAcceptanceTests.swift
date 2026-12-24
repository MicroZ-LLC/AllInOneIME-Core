import Foundation
import Testing
@testable import AllInOneIMECore

struct ConversationCutUnderItsDateAcceptanceTests {
    typealias Suite = MessageDaysAcceptanceTests

    struct Chat: Sendable, CustomTestStringConvertible {
        let name: String
        let messages: [String]

        var testDescription: String { name }
        var all: String { ConversationCutUnderItsDateAcceptanceTests.joined(messages) }
    }

    static let monday = "Monday, December 21st"
    static let tuesday = "Tue 2026-12-22"
    static let wednesday = "12月23日"
    static let dateLines = [monday, tuesday, wednesday]

    static let calendarDates = [
        "Tue 2026-12-22", "2026-12-22", "Monday, December 21st", "12月21日", "December 22nd", "Dec 23rd, 2026", "21st December 2026",
        "2026年12月21日", "Tue 2026-12-22 14:32", "Monday, December 21st at 9:10 PM", "12月21日 下午 2:23",
    ]
    static let noCalendarDates = [
        "Today", "Yesterday", "Monday", "今天", "昨天", "星期一", "Yesterday 2:23 PM", "昨天 14:32", "14:32", "2:23 PM",
        "Alice: 2026-12-22", "Alice 2:23 PM Dec 21st is fine", "[12/21, 10:32] Bob: hi", "the 21st works", "1st", "ok", "",
    ]

    static func joined(_ messages: some Sequence<String>) -> String { messages.joined(separator: "\n") }

    static func text(_ messages: [String], limit: Int) -> String {
        FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages)).text(limit: limit)
    }

    static func day(_ name: String, _ count: Int) -> [String] {
        (1...count).map { index in
            let filler = String(repeating: "a", count: index * 7 % 23 + 1)
            return "Bob 14:\(10 + index % 50) \(name) \(index) \(filler)"
        }
    }

    static func chat(_ name: String, _ parts: [[String]]) -> Chat { Chat(name: name, messages: parts.flatMap { $0 }) }

    static let shortChats: [Chat] = [
        chat("one day", [[monday], day("m", 9)]),
        chat("two days", [[monday], day("m", 5), [tuesday], day("t", 5)]),
        chat("three days", [[monday], day("m", 4), [tuesday], day("t", 4), [wednesday], day("w", 4)]),
        chat("messages above the first date", [day("before", 4), [monday], day("m", 5)]),
        chat("a day of one message", [[monday], day("m", 3), [tuesday], day("t", 1), [wednesday], day("w", 3)]),
    ]

    static let longChats: [Chat] = [
        chat("one day, 120 messages", [[monday], day("m", 120)]),
        chat("two days, 120 messages", [[monday], day("m", 60), [tuesday], day("t", 60)]),
        chat("three days, 120 messages", [[monday], day("m", 40), [tuesday], day("t", 40), [wednesday], day("w", 40)]),
    ]

    static func dateLine(above start: Int, in messages: [String]) -> String? {
        messages[start...].first.map(dateLines.contains) == true ? nil : messages[..<start].last(where: dateLines.contains)
    }

    static func longestThatFits(_ messages: [String], limit: Int) -> String? {
        messages.indices.lazy.map { start in
            joined([dateLine(above: start, in: messages)].compactMap { $0 } + messages[start...])
        }.first { $0.count <= limit }
    }

    static func expectCut(_ chat: Chat, limit: Int) {
        let sent = text(chat.messages, limit: limit)
        #expect(sent.count <= limit, "\(chat.name), limit \(limit)")
        var kept = sent.components(separatedBy: "\n")
        let top = dateLines.contains(kept[0]) ? kept.removeFirst() : nil
        #expect(!kept.isEmpty && kept == Array(chat.messages.suffix(kept.count)), "\(chat.name), limit \(limit): \(sent)")
        #expect(top == dateLine(above: chat.messages.count - kept.count, in: chat.messages), "\(chat.name), limit \(limit): \(sent)")
        #expect(sent == longestThatFits(chat.messages, limit: limit), "\(chat.name), limit \(limit)")
    }

    static func roomForTheLast(_ chat: Chat) -> Int {
        joined([dateLine(above: chat.messages.count - 1, in: chat.messages) ?? "", chat.messages.last ?? ""]).count
    }
}

extension ConversationCutUnderItsDateAcceptanceTests {
    @Test(arguments: calendarDates)
    func aLineThatIsOnlyACalendarDateIsADateLine(_ line: String) { #expect(MessageDates.isDateLine(line)) }

    @Test(arguments: noCalendarDates)
    func aDayWordAClockTimeOrAMessageIsNoDateLine(_ line: String) { #expect(!MessageDates.isDateLine(line)) }

    @Test(arguments: shortChats)
    func atEveryLimitTheKeptMessagesStandUnderTheirDate(_ chat: Chat) {
        for limit in Self.roomForTheLast(chat)...chat.all.count + 1 { Self.expectCut(chat, limit: limit) }
    }

    @Test(arguments: longChats)
    func aLongConversationIsCutUnderItsDate(_ chat: Chat) {
        let limits = Array(stride(from: Self.roomForTheLast(chat), to: chat.all.count, by: 97))
        for limit in limits + [ReplyContext.Limits.screenshotOnDevice, chat.all.count - 1, chat.all.count] { Self.expectCut(chat, limit: limit) }
    }

    @Test func aCutInTheFirstSecondAndLastDayTakesThatDaysDate() {
        let (first, second, last) = (Self.day("m", 4), Self.day("t", 4), Self.day("w", 4))
        let messages: [String] = [[Self.monday], first, [Self.tuesday], second, [Self.wednesday], last].flatMap { $0 }
        let inTheLast: [String] = [[Self.wednesday], last.suffix(2)].flatMap { $0 }
        let inTheSecond: [String] = [[Self.tuesday], second.suffix(2), [Self.wednesday], last].flatMap { $0 }
        let inTheFirst: [String] = [[Self.monday], first.suffix(2), [Self.tuesday], second, [Self.wednesday], last].flatMap { $0 }
        let cuts: [[String]] = [inTheFirst, inTheSecond, inTheLast]
        for wanted in cuts.map(Self.joined) { #expect(Self.text(messages, limit: wanted.count) == wanted) }
    }

    @Test func aCutBeforeAtAndAfterADateLineNeverDoublesOrMisdatesIt() {
        let messages = [Self.monday, "Ann: a long first message of the day", "Ann: old", Self.tuesday, "Bob: new one", "Bob: new two"]
        let under = Self.joined([Self.tuesday, "Bob: new one", "Bob: new two"])
        let before = Self.joined([Self.monday, "Ann: old"]) + "\n" + under
        #expect(Self.text(messages, limit: before.count) == before)
        for limit in under.count..<before.count { #expect(Self.text(messages, limit: limit) == under, "limit \(limit)") }
        let after = Self.joined([Self.tuesday, "Bob: new two"])
        for limit in after.count..<under.count { #expect(Self.text(messages, limit: limit) == after, "limit \(limit)") }
    }

    @Test func withRoomForOneMessageAndNotItsDateTheMessageWins() {
        let messages = [Self.monday, "Ann: an older message that is long", "Bob: the newest message"]
        let both = Self.joined([Self.monday, "Bob: the newest message"])
        #expect(Self.text(messages, limit: both.count) == both)
        for limit in "Bob: the newest message".count..<both.count {
            #expect(Self.text(messages, limit: limit) == "Bob: the newest message", "limit \(limit)")
        }
    }

    @Test func aDateThatNeverFitsCostsNoMessage() throws {
        let messages = [Self.monday, "Ann: hello there", "A: ok", "B: no", "A: yes"]
        let kept = "A: ok\nB: no\nA: yes"
        try #require(kept.count < Self.joined([Self.monday, "A: yes"]).count)
        #expect(Self.text(messages, limit: kept.count) == kept)
    }

    @Test func aSingleMessageLongerThanTheLimitKeepsItsEnd() {
        let newest = "Bob: the start is left out and the end is kept"
        for limit in [10, 30, newest.count - 1] {
            #expect(Self.text([Self.monday, "Ann: a", newest], limit: limit) == String(newest.suffix(limit)), "limit \(limit)")
        }
    }

    @Test func withNoDateLineTheCutIsThePlainOne() {
        let twoDays: [String] = [["昨天"], Self.day("m", 4), ["今天"], Self.day("t", 4)].flatMap { $0 }
        let conversations: [[String]] = [Self.day("m", 12), ["Yesterday"] + Self.day("m", 8), twoDays]
        for messages in conversations {
            for limit in (messages.last ?? "").count...Self.joined(messages).count {
                let plain = messages.indices.lazy.map { Self.joined(messages[$0...]) }.first { $0.count <= limit }
                #expect(Self.text(messages, limit: limit) == plain, "limit \(limit)")
            }
        }
    }

    @Test(arguments: shortChats + longChats)
    func aConversationWithinTheLimitIsSentAsItIs(_ chat: Chat) {
        for limit in [chat.all.count, chat.all.count + 1, chat.all.count * 2] { #expect(Self.text(chat.messages, limit: limit) == chat.all) }
    }

    @Test(arguments: [10, 12])
    func thePartAfterALongPauseStandsUnderItsDate(_ count: Int) {
        let earlier = (1...3).map { "[08:00] Bob: an earlier message \($0)" }
        let later = (1...count).map { "[12:00] Bob: message \($0)" }
        let messages = [Self.monday, "Ann: the oldest message"] + earlier + later
        #expect(Self.text(messages, limit: Self.joined(messages).count - 1) == Self.joined([Self.monday] + later))
    }

    @Test func aPauseThatLeavesFewerThanTenMessagesCutsNothingMore() {
        let kept = (1...3).map { "[08:00] Bob: message \($0)" } + (1...9).map { "[12:00] Bob: message \($0)" }
        let messages = [Self.monday, "Ann: the oldest message"] + kept
        #expect(Self.text(messages, limit: Self.joined(messages).count - 1) == Self.joined([Self.monday] + kept))
    }

    @Test(arguments: ["Today", "Yesterday", "Tuesday", "今天", "昨天", "Today at 9:00 AM"])
    func theDateOfAnOlderDayNeverStandsAboveMessagesUnderANewerDayWord(_ word: String) {
        let today = Self.day("t", 6)
        let messages: [String] = [[Self.monday], Self.day("m", 4), [word], today].flatMap { $0 }
        let limit = Self.joined([Self.monday] + today.suffix(3)).count
        let sent = Self.text(messages, limit: limit)
        #expect(!sent.contains(Self.monday), "\(sent)")
        #expect(sent.hasSuffix(Self.joined(today.suffix(3))), "\(sent)")
    }
}

extension ConversationCutUnderItsDateAcceptanceTests {
    static func chips(_ messages: [String], rows: Bool = true, limit: Int = 4000) -> [String] {
        let front = FrontContext(app: "Slack", source: .conversation(name: nil, messages: messages, rows: rows))
        return ["en", "zh-Hans"].map { front.chip(InterfaceWords(language: $0), limit: limit) }
    }

    @Test func theChipCountsMessagesAndNotTheirDates() {
        let four = [Self.monday, "Ann: a", Self.tuesday, "Bob: b", "Ann: c", Self.wednesday, "Bob: d"]
        #expect(Self.chips(four) == ["Slack: conversation, 4 messages", "Slack：对话，4 条消息"])
        #expect(Self.chips([Self.monday, "Ann: a"]) == ["Slack: conversation, 1 message", "Slack：对话，1 条消息"])
        #expect(Self.chips(["Yesterday", "Ann: a"]) == ["Slack: conversation, 2 messages", "Slack：对话，2 条消息"])
    }

    @Test func theChipOfLinesCountsEveryLine() {
        #expect(Self.chips([Self.monday, "Ann", "a"], rows: false) == ["Slack: conversation, 3 lines", "Slack：对话，3 行"])
        #expect(Self.chips([Self.monday], rows: false) == ["Slack: conversation, 1 line", "Slack：对话，1 行"])
    }

    @Test func theChipOfACutConversationCountsTheMessagesSent() {
        let messages = [Self.monday] + Self.day("m", 8)
        let limit = Self.joined([Self.monday] + messages.suffix(3)).count
        #expect(Self.chips(messages, limit: limit) == ["Slack: conversation, 3 messages", "Slack：对话，3 条消息"])
    }

    @Test(arguments: dateLines, Suite.WindowPlace.allCases)
    func aCutConversationUnderItsDateSaysNothingAboutUnknownDays(_ date: String, _ place: Suite.WindowPlace) {
        let messages = [date, "Zed 14:01 the oldest message of the day"] + Suite.clockConversation
        let sent = Self.joined([date] + Suite.clockConversation)
        let prompt = place.prompt(messages, limit: sent.count)
        #expect(prompt == place.expected(sent, .aDay))
        Suite.expectSaid(.aDay, in: prompt)
    }

    @Test(arguments: Suite.WindowPlace.allCases)
    func aCutConversationWithNoRoomForItsDateSaysTheDaysAreUnknown(_ place: Suite.WindowPlace) {
        let newest = "Bob 14:23 ok"
        let messages = [Self.monday, "Alice 14:20 are you there?", newest]
        #expect(place.prompt(messages, limit: newest.count) == place.expected(newest, .clockOnly))
    }
}
