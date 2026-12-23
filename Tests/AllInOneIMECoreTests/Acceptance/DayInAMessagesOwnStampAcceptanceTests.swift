import Foundation
import Testing
@testable import AllInOneIMECore

struct DayInAMessagesOwnStampAcceptanceTests {
    typealias Days = MessageDaysAcceptanceTests
    typealias Cut = ConversationCutUnderItsDateAcceptanceTests

    struct Chat: Sendable, CustomTestStringConvertible {
        let date: String
        let middle: String
        var tellsItsDay = true

        static let older = (1...4).map { "Bob: an older message \($0)" }
        static let newer = (1...4).map { "Bob: a newer message \($0)" }

        var testDescription: String { "\(date), \(middle)".debugDescription }
        var messages: [String] { [date] + Self.older + [middle] + Self.newer }
        var middlePlace: Int { 1 + Self.older.count }

        func isUnderTheDate(_ start: Int) -> Bool { start > 0 && !(tellsItsDay && start >= middlePlace) }

        func kept(from start: Int) -> String { Cut.joined((isUnderTheDate(start) ? [date] : []) + messages[start...]) }

        func longestThatFits(_ limit: Int) -> String? {
            let plain = messages.indices.lazy.map { Cut.joined(messages[$0...]) }
            return messages.indices.lazy.map(kept).first { $0.count <= limit } ?? plain.first { $0.count <= limit }
        }
    }

    static let newerDays = [
        Chat(date: "Mon, Dec 14 at 2:23 PM", middle: "them: [Today 9:10 AM] are you coming?"),
        Chat(date: "December 14, 2026", middle: "Ann Yesterday 9:30 PM the file is ready"),
        Chat(date: "12/14/2026", middle: "[12/22, 9:12] Ann: the file is ready"),
        Chat(date: "Monday, December 21st", middle: "[Yesterday 21:30] Ann: the file is ready"),
        Chat(date: "Monday, December 21st", middle: "Ann Yesterday 9:30 PM\nthe file is ready"),
        Chat(date: "December 14, 2026", middle: "Ann, Dec 22 at 10:32 AM: the file is ready"),
        Chat(date: "December 14, 2026", middle: "Ann: the file is ready [12/22 10:32]"),
        Chat(date: "2026/12/14", middle: "them: [星期三 14:32] 周报什么时候交？"),
        Chat(date: "12月14日", middle: "王芳 昨天 14:32 你好"),
    ]
    static let ordinaryMessages = (Days.wordsThatAreNoStamp + Days.clockMessagesWithOwnWords + [
        "Ann: ok", "[9:10 AM] Ann: the file is ready", "Ann 9:30 PM the file is ready", "them: [14:32] 周报什么时候交？",
        "Ann: two lines\nYesterday 9:30 PM", "9/10",
    ]).map { Chat(date: "Monday, December 21st", middle: $0, tellsItsDay: false) }

    static func expectAtEveryLimit(_ chat: Chat) {
        for limit in (chat.messages.last ?? "").count...Cut.joined(chat.messages).count {
            #expect(Cut.text(chat.messages, limit: limit) == chat.longestThatFits(limit), "limit \(limit)")
        }
    }

    @Test(arguments: newerDays)
    func cutAtThatMessageOrAfterItNothingStandsOnTop(_ chat: Chat) {
        for start in chat.middlePlace..<chat.messages.count {
            let kept = Cut.joined(chat.messages[start...])
            #expect(Cut.text(chat.messages, limit: kept.count) == kept, "from \(chat.messages[start])")
        }
    }

    @Test(arguments: newerDays)
    func cutBeforeThatMessageTheDateStandsOnTop(_ chat: Chat) {
        for start in 1..<chat.middlePlace {
            let kept = Cut.joined([chat.date] + chat.messages[start...])
            #expect(Cut.text(chat.messages, limit: kept.count) == kept, "from \(chat.messages[start])")
        }
    }

    @Test(arguments: newerDays)
    func atNoLimitTheOlderDateStandsAboveTheNewerDay(_ chat: Chat) { Self.expectAtEveryLimit(chat) }

    @Test(arguments: ordinaryMessages)
    func aMessageWithoutADayOfItsOwnLeavesTheDateOnTop(_ chat: Chat) { Self.expectAtEveryLimit(chat) }

    @Test(arguments: newerDays)
    func aLaterDateLineStandsAboveItsOwnMessages(_ chat: Chat) {
        let date = "Wednesday, December 23rd", latest = (1...4).map { "Ann: message \($0) of today" }
        for start in 1..<latest.count {
            let kept = Cut.joined([date] + latest[start...])
            #expect(Cut.text(chat.messages + [date] + latest, limit: kept.count) == kept, "from \(latest[start])")
        }
    }
}
