import Foundation
import Testing
@testable import AllInOneIMECore

struct RatingInMessagesAcceptanceTests {
    typealias OnlyADay = MessagesThatAreOnlyADayAcceptanceTests
    typealias Days = MessageDaysAcceptanceTests
    typealias Cut = ConversationCutUnderItsDateAcceptanceTests

    static let ratings = ["9/10", "24/7", "8/10", "10/10", "1/2"]
    static let clockLines = ["14:23", "Ann: how was it?", "14:26", "Ann: tell me"]
    static let earlier = ["07:58", "Ann: how was it?", "07:59", "Ann: tell me", "[08:00] Bob: wait"]
    static let later = ["12:00", "Bob: now"] + (1...5).map { "[12:01] Bob: message \($0)" } + (1...5).flatMap { ["12:02", "Ann: answer \($0)"] }

    static func cut(_ messages: [String]) -> String {
        let all = [Cut.monday, "Zed: the oldest message"] + messages
        return Cut.text(all, limit: Cut.joined(all).count - 1)
    }

    @Test(arguments: ratings, Days.WindowPlace.allCases)
    func amongClockTimesTheDaysStayUnknown(_ rating: String, _ place: Days.WindowPlace) {
        for messages in [Days.clockConversation, Self.clockLines] {
            for position in 0...messages.count { Days.expectWindow(OnlyADay.with(rating, at: position, in: messages), .clockOnly, place) }
        }
        OnlyADay().theNoteStaysWhenTheMessageIsWhatACutLeaves(rating, place)
    }

    @Test(arguments: ratings, Days.WindowPlace.allCases)
    func amongMessagesWithoutTimesTheDaysStayUnknown(_ rating: String, _ place: Days.WindowPlace) {
        OnlyADay().amongMessagesWithoutTimesTheDaysStayUnknown(rating, place)
    }

    @Test(arguments: ratings)
    func theLongPauseAfterItIsFound(_ rating: String) {
        let later = (1...10).map { "[12:00] Bob: message \($0)" }
        #expect(Self.cut(["[07:58] Bob: early", "08:00", rating] + later) == Cut.joined([Cut.monday] + later))
    }

    @Test(arguments: ratings)
    func theLongPauseBeforeItIsFound(_ rating: String) {
        let later = ["12:00", rating] + (1...9).map { "[12:01] Bob: message \($0)" }
        #expect(Self.cut(["[07:58] Bob: early", "[08:00] Bob: early too"] + later) == Cut.joined([Cut.monday] + later))
    }

    @Test(arguments: ratings)
    func theLongPauseIsFoundWhereverAnOrdinaryMessageLeavesIt(_ rating: String) throws {
        let ordinary = String(repeating: "x", count: rating.count), messages = Self.earlier + Self.later
        var found = 0
        for position in 0...messages.count {
            let wanted = Self.cut(OnlyADay.with(ordinary, at: position, in: messages))
            found += wanted.contains(Self.earlier[1]) ? 0 : 1
            let sent = Self.cut(OnlyADay.with(rating, at: position, in: messages))
            #expect(sent == wanted.replacingOccurrences(of: ordinary, with: rating), "at \(position)")
        }
        try #require(found > messages.count / 2, "the premise, the pause is found: \(found)")
    }
}
