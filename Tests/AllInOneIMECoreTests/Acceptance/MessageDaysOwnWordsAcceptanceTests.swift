import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct MessageDaysOwnWordsAcceptanceTests {
    typealias Suite = MessageDaysAcceptanceTests
    typealias WindowPlace = Suite.WindowPlace
    typealias Shot = Suite.Shot

    struct Stamped: Sendable, CustomTestStringConvertible {
        let message: String
        let stamp: String

        var testDescription: String { message }
    }

    static let dayWordsAfterTheClock: [Stamped] = [
        Stamped(message: "Alice 2:23 PM Today I can't come", stamp: "2:23 PM"),
        Stamped(message: "Alice Smith 2:23 PM Monday works for me", stamp: "2:23 PM"),
        Stamped(message: "Bob 14:23 December 21 is fine", stamp: "14:23"),
        Stamped(message: "Bob 14:23 Dec 21st is fine", stamp: "14:23"),
        Stamped(message: "张三 14:23 今天 不行", stamp: "14:23"),
        Stamped(message: "Bob 10:31 Friday works for me.", stamp: "10:31"),
    ]

    static let daysOfTheStamp: [Stamped] = [
        Stamped(message: "Bob Yesterday 9:10 PM hi", stamp: "Yesterday 9:10 PM"),
        Stamped(message: "Bob Dec 21st 9:10 PM hi", stamp: "Dec 21st 9:10 PM"),
        Stamped(message: "Bob Monday, December 21st at 9:10 PM hi", stamp: "Monday, December 21st at 9:10 PM"),
        Stamped(message: "[10:32, Dec 21st] Bob: hi", stamp: "10:32, Dec 21st"),
        Stamped(message: "[Dec 21st, 10:32] Bob: hi", stamp: "Dec 21st, 10:32"),
    ]

    static let ordinalDayLines = [
        "Monday, December 21st", "December 22nd", "Dec 23rd, 2026", "Thursday, December 24th", "21st December 2026",
    ]

    static let ordinalsThatAreNoDate = ["the 21st works", "1st", "2nd try", "4th of July party?"]

    static let undatedConversation = ["Alice: are you there?", "Bob: ok"]

    static func expectAnywhere(_ line: String, in conversation: [String], _ days: Suite.Days, _ place: WindowPlace) {
        for position in 0...conversation.count {
            var messages = conversation
            messages.insert(line, at: position)
            Suite.expectWindow(messages, days, place)
        }
    }

    @Test(arguments: dayWordsAfterTheClock, WindowPlace.allCases)
    func aDayWordRightAfterTheClockOfASingleMessageTellsNoDay(_ stamped: Stamped, _ place: WindowPlace) {
        Suite.expectWindow([stamped.message], .clockOnly, place)
    }

    @Test(arguments: dayWordsAfterTheClock, WindowPlace.allCases)
    func aDayWordRightAfterTheClockAmongClockTimesTellsNoDay(_ stamped: Stamped, _ place: WindowPlace) {
        Self.expectAnywhere(stamped.message, in: Suite.clockConversation, .clockOnly, place)
    }

    @Test(arguments: daysOfTheStamp, WindowPlace.allCases)
    func aDayBeforeTheClockOrInItsBracketsIsTheMessagesDay(_ stamped: Stamped, _ place: WindowPlace) {
        Suite.expectWindow([stamped.message], .aDay, place)
    }

    @Test(arguments: daysOfTheStamp, WindowPlace.allCases)
    func aDayBeforeTheClockOrInItsBracketsCountsAmongClockTimes(_ stamped: Stamped, _ place: WindowPlace) {
        Self.expectAnywhere(stamped.message, in: Suite.clockConversation, .aDay, place)
    }

    @Test(arguments: ordinalDayLines, WindowPlace.allCases)
    func aDayLineWithAnOrdinalAmongClockTimesSaysNothing(_ day: String, _ place: WindowPlace) {
        Self.expectAnywhere(day, in: Suite.clockConversation, .aDay, place)
    }

    @Test(arguments: ordinalDayLines, WindowPlace.allCases)
    func aDayLineWithAnOrdinalAmongUndatedMessagesSaysNothing(_ day: String, _ place: WindowPlace) {
        Self.expectAnywhere(day, in: Self.undatedConversation, .aDay, place)
    }

    @Test(arguments: ordinalsThatAreNoDate, WindowPlace.allCases)
    func anOrdinalThatIsNoDateLeavesTheConversationUndated(_ words: String, _ place: WindowPlace) {
        Self.expectAnywhere(words, in: Self.undatedConversation, .noDateOrTime, place)
    }

    @Test(arguments: ordinalsThatAreNoDate, WindowPlace.allCases)
    func anOrdinalThatIsNoDateAmongClockTimesTellsNoDay(_ words: String, _ place: WindowPlace) {
        Self.expectAnywhere(words, in: Suite.clockConversation, .clockOnly, place)
    }

    @Test(arguments: dayWordsAfterTheClock + daysOfTheStamp)
    func theStampIsTheTimeReadWithTheMessageAndNoneOfItsWords(_ stamped: Stamped) {
        #expect(MessageDates.time(of: stamped.message) == stamped.stamp)
    }

    @Test func aDayLineWithAnOrdinalDoesntDecideTheMessagesLanguage() {
        let conversation = "好\nMonday, December 21st\n行"
        #expect(AutoLanguage.language(ofText: conversation) == .english, "as read, the day line wins")
        #expect(AutoLanguage.messageText(conversation) == "好\n行")
        #expect(AutoLanguage.decide(before: nil, remembered: nil, messages: conversation, among: [.chinese, .english]) == .chinese)
    }
}

extension MessageDaysOwnWordsAcceptanceTests {
    static let chatShots: [Shot] = [
        Shot(days: .clockOnly, lines: [.centred("2:23 PM"), .them("Today I can't come"), .me("ok")],
             labelled: "them: [2:23 PM] Today I can't come\nme: ok"),
        Shot(days: .clockOnly, lines: [.centred("14:23"), .them("Dec 21st is fine"), .me("ok")],
             labelled: "them: [14:23] Dec 21st is fine\nme: ok"),
        Shot(days: .clockOnly, lines: [.centred("14:23"), .them("今天 不行"), .me("好的")],
             labelled: "them: [14:23] 今天 不行\nme: 好的"),
        Shot(days: .aDay, lines: [.centred("Monday, December 21st"), .centred("14:23"), .them("lunch?"), .me("ok")],
             labelled: "Monday, December 21st\nthem: [14:23] lunch?\nme: ok"),
        Shot(days: .aDay, lines: [.centred("Dec 23rd, 2026"), .them("lunch?"), .me("ok")],
             labelled: "Dec 23rd, 2026\nthem: lunch?\nme: ok"),
        Shot(days: .noDateOrTime, lines: [.them("the 21st works"), .me("2nd try")], labelled: "them: the 21st works\nme: 2nd try"),
        Shot(days: .noDateOrTime, lines: [.them("4th of July party?"), .me("1st")], labelled: "them: 4th of July party?\nme: 1st"),
        Shot(days: .clockOnly, lines: [.centred("14:23"), .them("the 21st works"), .me("2nd try")],
             labelled: "them: [14:23] the 21st works\nme: 2nd try"),
    ]

    static let oneSidedShots: [Shot] = dayWordsAfterTheClock.map {
        Shot(days: .clockOnly, lines: [.them($0.message)], labelled: $0.message)
    } + daysOfTheStamp.map {
        Shot(days: .aDay, lines: [.them($0.message)], labelled: $0.message)
    }

    @Test(arguments: chatShots + oneSidedShots)
    func aReplyToAScreenshotSaysWhatItsTimesTell(_ shot: Shot) {
        let input = Suite.replyInput(shot.screen)
        #expect(input == Suite.replyText(shot.labelled, shot.days))
        Suite.expectSaid(shot.days, in: input)
    }

    @Test(arguments: chatShots)
    func aQuestionAboutAChatScreenshotSaysWhatItsTimesTell(_ shot: Shot) throws {
        let input = try QuestionScreenshotDatesTests().asked("what did they mean", screenshot: shot.screen).input
        #expect(input == Suite.askedText("what did they mean", shot, shot.days))
        Suite.expectSaid(shot.days, in: input)
    }

    @Test(arguments: chatShots, QuestionScreenshotDatesTests.Destination.allCases)
    func aHandOffOfAChatScreenshotSaysWhatItsTimesTell(_ shot: Shot, _ destination: QuestionScreenshotDatesTests.Destination) throws {
        let rig = QuestionScreenshotDatesTests()
        let prompt = try rig.handedOn(rig.asked("what did they mean", screenshot: shot.screen).composer, to: destination)
        let ending = destination == .agent ? "\n\nLet's continue this discussion." : ""
        let shown = "\(Suite.quoted(shot.plain))\(Suite.paragraph(shot.days))\n\n\(Suite.shownRounds)\(ending)"
        #expect(prompt == "**Screenshot text:**\n\n\(shown)")
        Suite.expectSaid(shot.days, in: prompt)
    }
}
