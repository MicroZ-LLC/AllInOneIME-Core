import Testing
@testable import AllInOneIMECore

struct ConversationSpanTests {
    func messages(_ count: Int, _ make: (Int) -> String = { "Bob: message \($0)" }) -> [String] {
        (1...count).map(make)
    }

    func joined(_ messages: [String]) -> String { messages.joined(separator: "\n") }

    func sent(_ messages: [String], limit: Int) -> String {
        FrontContext(app: "Slack", source: .conversation(name: "general", messages: messages)).text(limit: limit)
    }

    func expectCut(_ older: [String], from expected: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let all = ["Zed: the oldest message"] + older
        let limit = joined(all).count - 1
        let result = sent(all, limit: limit)
        #expect(result == joined(expected), sourceLocation: sourceLocation)
        #expect(result.count <= limit, sourceLocation: sourceLocation)
    }

    func stamped(_ time: String, _ count: Int) -> [String] {
        messages(count) { "[\(time)] Bob: message \($0)" }
    }

    @Test func everythingThatFitsIsSentPausesOrNot() {
        let all = stamped("08:00", 3) + stamped("12:00", 12)
        #expect(sent(all, limit: joined(all).count) == joined(all))
    }

    @Test func onlyWholeMessagesAreSentAndAMultiLineOneIsNeverSplit() {
        let all = ["Ann: first line\nsecond line", "Bob: b", "Ann: c"]
        let result = sent(all, limit: joined(all).count - 1)
        #expect(result == "Bob: b\nAnn: c")
    }

    @Test func lineBreaksCountTowardTheLimit() {
        let latest = ["Bob: b", "Ann: c"]
        let all = ["Ann: a"] + latest
        #expect(sent(all, limit: joined(latest).count) == joined(latest))
        #expect(sent(all, limit: joined(latest).count - 1) == "Ann: c")
    }

    @Test func theEndOfANewestMessageThatDoesNotFitIsSent() {
        let newest = "Bob: the start is left out and the end is kept"
        let limit = newest.count - 10
        #expect(sent(["Ann: a", newest], limit: limit) == String(newest.suffix(limit)))
    }

    @Test(arguments: [
        ("10:00", "11:00"),
        ("10:00", "12:00"),
        ("2026-10-02 23:00", "2026-10-03 08:00"),
        ("Oct 3 10:00", "Oct 4 10:00"),
        ("昨天 14:32", "今天 09:00"),
        ("yesterday 10:00", "today 10:00"),
        ("Monday 10:00", "Tuesday 10:00"),
        ("Oct 3 10:00", "Oct 3 12:00"),
        ("上午 9:00", "下午 1:00"),
        ("晚上 8:00", "晚上 10:00"),
        ("9:00 AM", "1:00 PM"),
        ("3/4 10:00", "3/4 15:00"),
    ])
    func thePartStartsAfterALongPause(before: String, after: String) {
        let latest = stamped(after, 10)
        expectCut(stamped(before, 2) + latest, from: latest)
    }

    @Test(arguments: [
        ("10:00", "10:59"),
        ("12:30 PM", "1:00 PM"),
        ("23:00", "08:00"),
        ("昨天 14:32", "18:00"),
        ("Monday 10:00", "Oct 6 12:00"),
        ("9:00", "1:00 PM"),
        ("昨天", "今天"),
        ("3/4 10:00", "5/4 10:00"),
    ])
    func noPauseIsSeenBetweenTheseTimes(before: String, after: String) {
        let all = stamped(before, 2) + stamped(after, 10)
        expectCut(all, from: all)
    }

    @Test(arguments: [
        ("Alice 10:00: hi", "Alice 12:00: hi"),
        ("Bob, Oct 3 at 10:00 AM: ok", "Bob, Oct 3 at 12:00 PM: ok"),
        ("[2026-10-03 09:15] Bob: ok", "[2026-10-03 11:15] Bob: ok"),
        ("Bob: ok [10:32]", "Bob: ok [12:32]"),
    ])
    func everyKnownFormOfATimeShowsAPause(before: String, after: String) {
        let latest = Array(repeating: after, count: 10)
        expectCut([before] + latest, from: latest)
    }

    @Test func aMessageWithNoTimeMakesNoPause() {
        let untimedFirst = messages(2) + stamped("12:00", 10)
        expectCut(untimedFirst, from: untimedFirst)
        let untimedLast = stamped("08:00", 2) + messages(10)
        expectCut(untimedLast, from: untimedLast)
    }

    @Test func theOldestPauseThatLeavesTenMessagesIsUsed() {
        let kept = stamped("10:00", 2) + stamped("12:00", 10)
        expectCut(stamped("08:00", 2) + kept, from: kept)
    }

    @Test func aPauseThatLeavesFewerThanTenMessagesIsNotUsed() {
        let all = stamped("08:00", 3) + stamped("12:00", 9)
        expectCut(all, from: all)
    }

    @Test func aTimeLineStaysWithTheMessageThePartStartsAt() {
        let latest = ["昨天 14:32"] + messages(10)
        expectCut(["昨天 10:00", "Ann: earlier"] + latest, from: latest)
    }

    @Test func aTimeLineIsNotCountedAsAMessage() {
        let all = ["昨天 10:00", "Ann: earlier", "昨天 14:32"] + messages(9)
        expectCut(all, from: all)
    }

    @Test(arguments: [("昨天", "今天"), ("October 2, 2026", "October 3, 2026")])
    func aLineWithOnlyADayGivesItsDayToTheClockTimesAfterIt(first: String, second: String) {
        let latest = [second] + stamped("08:00", 10)
        expectCut([first, "[23:00] Ann: earlier"] + latest, from: latest)
    }

    @Test func aTimeInAMessagesOwnWordsIsNotItsTime() {
        let all = messages(2) { "Ann: see you at 08:00 by door \($0)" } + messages(10) { "Bob: see you at 12:00 by door \($0)" }
        expectCut(all, from: all)
    }

    func transcript(_ messages: [ChatTranscript.Message]) -> ChatTranscript {
        ChatTranscript(messages: messages, labelled: true)
    }

    func spoken(_ count: Int, time: String) -> [ChatTranscript.Message] {
        (1...count).map { ChatTranscript.Message(speaker: .them, text: "message \($0)", time: $0 == 1 ? time : nil) }
    }

    @Test func aTranscriptStartsAfterALongPause() {
        let oldest = ChatTranscript.Message(speaker: .me, text: "the oldest message")
        let earlier = ChatTranscript.Message(speaker: .me, text: "earlier", time: "昨天 10:00")
        let latest = spoken(10, time: "昨天 14:32")
        let all = transcript([oldest, earlier] + latest)
        let limit = all.text.count - 1
        #expect(all.text(limit: limit) == transcript(latest).text)
        #expect(all.text(limit: limit).hasPrefix("them: [昨天 14:32] message 1\n"))
        #expect(all.text(limit: all.text.count) == all.text)
    }

    @Test func aTranscriptKeepsAMultiLineMessageWholeOrLeavesItOut() {
        let long = ChatTranscript.Message(speaker: .them, text: "first line\nsecond line")
        let short = ChatTranscript.Message(speaker: .me, text: "ok")
        let all = transcript([long, short])
        #expect(all.text(limit: all.text.count - 1) == "me: ok")
    }
}
