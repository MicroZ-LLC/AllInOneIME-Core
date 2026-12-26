import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsTests {
    static let slack = "com.tinyspeck.slackmacgap"
    static let ann = FieldPlace(window: "Ann (DM) - Team - Slack", label: "Message Ann")
    static let general = FieldPlace(window: "general (Channel) - Team - Slack", label: "Message #general")
    static let annChat = AgentPane.chat("D024BE91L", in: "T024BE7LD")
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func field(_ text: String?, _ place: FieldPlace? = ann, front: Bool = false, secure: Bool = false, composing: Bool = false,
                      justUsed: Bool = false, justTyped: Bool = false) -> AgentField {
        AgentField(app: slack, place: place, pane: annChat, text: text, secure: secure, inFront: front, composing: composing, justUsed: justUsed,
                   justTyped: justTyped)
    }

    final class Kept {
        var state = AgentReturns()
        var isEmpty: Bool { state.isEmpty }
        func began(_ id: String, in pane: AgentPane = annChat, now: Date = AgentReturnsTests.start) throws {
            state.began(id, at: try #require(AgentPlace(app: slack, place: ann, pane: pane)), now: now)
        }
        func ended(_ id: String, reply: String?, succeeded: Bool) -> Bool { state.ended(id, reply: reply, succeeded: succeeded) }
        func draft(for field: AgentField) -> AgentReturns.Draft? { state.draft(for: field) }
        func put(_ draft: AgentReturns.Draft?, wrote: Bool, seen: Bool = true) throws {
            state.put(try #require(draft), wrote: wrote, seen: seen)
        }
    }

    static func finished(_ replies: [String: String] = ["a": "It timed out."], left text: String = "") throws -> Kept {
        let returns = Kept()
        for id in replies.keys.sorted() { try returns.began(id) }
        #expect(returns.draft(for: field(text, front: true)) == nil, "nothing to put before the task ends")
        for id in replies.keys.sorted() { #expect(returns.ended(id, reply: replies[id], succeeded: true)) }
        return returns
    }

    @Test func theReplyGoesBackWhileAnotherAppIsInFront() throws {
        let returns = try Self.finished()
        let draft = try #require(returns.draft(for: Self.field("\u{FEFF}\n")))
        #expect(draft == .init(id: "a", text: "It timed out."))
        try returns.put(draft, wrote: true)
        #expect(returns.state.isPut("a"))
        #expect(returns.draft(for: Self.field("")) == nil, "a field out of sight may still read as empty: not written twice")
        #expect(returns.draft(for: Self.field("It timed out.", front: true)) == nil && returns.isEmpty)
    }

    static let reply = AgentReturns.Draft(id: "a", text: "It timed out.")

    static func unseen() throws -> Kept {
        let returns = try finished()
        try returns.put(returns.draft(for: field("")), wrote: true, seen: false)
        #expect(!returns.state.isPut("a") && returns.state.isWaiting(in: slack), "nobody saw it in the box")
        return returns
    }

    @Test func aReplyTheBoxSaidItTookButNeverShowedIsPutOnceMoreThenTold() throws {
        for secondWasTaken in [true, false] {
            let returns = try Self.unseen()
            #expect(returns.draft(for: Self.field("")) == nil, "behind, an empty read may be old")
            #expect(returns.draft(for: Self.field("", front: true, justUsed: true)) == nil && !returns.isEmpty)
            let again = returns.draft(for: Self.field("", front: true))
            #expect(again == Self.reply && returns.state.takeGivenUp().isEmpty)
            try returns.put(again, wrote: secondWasTaken, seen: false)
            #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty)
            #expect(returns.state.takeGivenUp() == [Self.reply] && returns.state.takeGivenUp().isEmpty)
        }
    }

    @Test func aReplyNeverSeenIsNotPutAgainOnceTheUserPressedSomethingThere() throws {
        let press: [(inout AgentReturns) -> Void] = [{ $0.typed(in: Self.slack) }, { $0.used(Self.slack) }]
        for press in press {
            let returns = try Self.unseen()
            press(&returns.state)
            #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty, "they may have sent it")
            #expect(returns.state.takeGivenUp() == [Self.reply], "or it never was there: they are told")
        }
        let elsewhere = try Self.unseen()
        elsewhere.state.typed(in: "com.apple.Notes")
        #expect(elsewhere.draft(for: Self.field("", front: true)) == Self.reply)
    }

    @Test func aKeyPressedWhileTheReplyIsBeingPutCounts() throws {
        for press in [{ $0.typed(in: Self.slack) }, { $0.used(Self.slack) }] as [(inout AgentReturns) -> Void] {
            let returns = try Self.finished()
            let draft = returns.draft(for: Self.field("", front: true))
            press(&returns.state)
            try returns.put(draft, wrote: true, seen: false)
            #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty, "they may have sent it")
            #expect(returns.state.takeGivenUp() == [Self.reply])
        }
    }

    @Test func aReplyFoundInItsBoxLaterIsIn() throws {
        for front in [true, false] {
            let returns = try Self.unseen()
            #expect(returns.draft(for: Self.field("It timed out.\n", front: front)) == nil)
            #expect(returns.state.isPut("a") != front && returns.isEmpty == front)
            #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty && returns.state.takeGivenUp().isEmpty)
        }
        let replaced = try Self.unseen()
        #expect(replaced.draft(for: Self.field("my own words", front: true)) == nil && replaced.isEmpty)
        #expect(replaced.state.takeGivenUp() == [Self.reply])
    }

    @Test func textThatShowsUpAfterThePutWithNobodyAtTheKeysIsTheReply() throws {
        for (text, isIn) in [(":thumbsup: It timed out", true), ("\n", false), (nil, false)] as [(String?, Bool)] {
            let returns = try Self.unseen()
            returns.state.saw(Self.field(text))
            #expect(!returns.state.isPut("a"))
            returns.state.saw(Self.field(text), untouchedSincePut: true)
            #expect(returns.state.isPut("a") == isIn, "\(text ?? "nil")")
        }
    }

    @Test func aReplySeenInItsBoxAndSentAtOnceDoesNotComeBack() throws {
        let returns = try Self.unseen()
        returns.state.saw(Self.field("Lunch?"))
        #expect(!returns.state.isPut("a"))
        returns.state.saw(Self.field("It timed out.", front: true))
        #expect(returns.state.isPut("a") && !returns.state.isWaiting(in: Self.slack))
        #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty && returns.state.takeGivenUp().isEmpty)
    }

    @Test func aFailedWriteIsTriedAgainUnlessTheBoxTookItAfterAll() throws {
        let returns = try Self.finished()
        try returns.put(returns.draft(for: Self.field("")), wrote: false)
        #expect(!returns.state.isPut("a") && returns.draft(for: Self.field("")) == nil, "the empty read behind may be older than the write")
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        #expect(returns.draft(for: Self.field("It timed out.")) == nil && returns.state.isPut("a"))
        #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty, "not put twice")
    }

    @Test func aBoxThatKeepsRefusingIsGivenUpAndTheReplyTold() throws {
        let returns = try Self.finished()
        for _ in 0..<AgentReturns.mostRefusals { try returns.put(returns.draft(for: Self.field("", front: true)), wrote: false) }
        #expect(returns.isEmpty && returns.state.takeGivenUp() == [Self.reply])
    }

    @Test func aBoxFoundOnlyAfterTheTaskStartedIsStillItsBox() throws {
        var returns = AgentReturns()
        returns.asked("token", at: try #require(AgentPlace(app: Self.slack, place: Self.ann)), now: Self.start)
        returns.began("a", asked: "token", at: try #require(AgentPlace(app: Self.slack, place: Self.ann)), now: Self.start + 1)
        returns.found("token", in: Self.annChat)
        let (ended, draft) = (returns.ended("a", reply: Self.reply.text, succeeded: true), returns.draft(for: Self.field("", front: true)))
        #expect(ended && draft == Self.reply)
    }

    static let untold: [(FieldPlace?, AgentPane)] = [(nil, annChat), (FieldPlace(window: ann.window), annChat), (FieldPlace(label: ann.label), annChat),
                                                    (ann, .unknown)]

    @Test(arguments: untold)
    func textInABoxThatCannotBeToldMayBeTheUsersInThisOne(place: FieldPlace?, pane: AgentPane) throws {
        for front in [true, false] {
            let returns = try Self.finished()
            #expect(returns.draft(for: AgentField(app: Self.slack, place: place, pane: pane, text: "my own note", inFront: front)) == nil)
            #expect(returns.draft(for: Self.field("")) == nil, "the empty read may be older than the note")
            #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        }
    }

    @Test func aReplyWaitsWhileTheUserIsStillAtTheKeys() throws {
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("", front: true, justUsed: true)) == nil && returns.state.wasEmptyWhenLeft("a"))
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
    }

    static let boxes: [(String?, String, Bool)] = [
        ("One\n\nTwo\n\u{FEFF}", "One\nTwo", true), ("xIt broke.", "It broke.", false), ("• one\n• two", "- one\n- two", true),
        ("one\ntwo", "1. one\n2) two", true), ("Meet at 10", "Meet at 11", false), ("Meet at 100", "Meet at 10", false), ("1.5 kg", "2.5 kg", false), ("-", "-", true), (" ", "-", false),
        ("2025. Revenue increased", "2026. Revenue increased", false), ("1. one", "1) one", true), ("- one", "1. one", true),
        ("now here", "nowhere", false), ("nowhere", "now here", false), ("now  here ", "now here", true), ("now\nhere", "now here", false),
        ("👍\n", "👍", true), ("Yes, see you then", "Yes.", false), ("👍👍👍👍👍", "👍", false), ("Lunch?", "It broke.", false), ("\n", "It broke.", false), ("\n", "👍", false), (nil, "It broke.", false),
    ]

    @Test(arguments: boxes)
    func aBoxHoldsAReplyHoweverItsLinesAreShown(text: String?, reply: String, holds: Bool) {
        #expect(Self.field(text).holds(reply) == holds)
        #expect(!Self.field(text, secure: true).holds(reply))
    }

    @Test func aSpaceInTheBoxIsTheUsers() throws {
        let returns = try Self.finished()
        for text in [" ", "\t", "\u{3000}", " \n"] { #expect(returns.draft(for: Self.field(text, front: true)) == nil, "\(text.debugDescription)") }
        #expect(returns.draft(for: Self.field("\n\u{FEFF}", front: true)) != nil)
    }

    @Test func aReplyThatNeverGotInIsToldAfterADay() throws {
        let (waiting, unseen) = (try Self.finished(), try Self.unseen())
        for returns in [waiting, unseen] {
            returns.state.expire(now: Self.start + 86_401)
            #expect(returns.isEmpty && returns.state.takeGivenUp() == [Self.reply])
        }
        let seen = try Self.finished()
        try seen.put(seen.draft(for: Self.field("")), wrote: true)
        seen.state.expire(now: Self.start + 86_401)
        #expect(seen.isEmpty && seen.state.takeGivenUp().isEmpty)
    }

    static let threads = [AgentPane.thread("C024BE91L-1766690000.000100", in: "T024BE7LD"), .thread("C024BE91L-1766690000.000200", in: "T024BE7LD"),
                          .thread("C024BE91L-1766690000.000100", in: "T024BE7LE"), annChat, .unknown]

    @Test func aReplyAskedInAThreadGoesBackToThatThreadOnly() throws {
        let returns = Kept()
        try returns.began("a", in: Self.threads[0])
        #expect(returns.ended("a", reply: Self.reply.text, succeeded: true))
        for pane in Self.threads.dropFirst() {
            #expect(returns.draft(for: AgentField(app: Self.slack, place: Self.ann, pane: pane, text: "", inFront: true)) == nil, "\(pane)")
        }
        let same = AgentField(app: Self.slack, place: Self.ann, pane: Self.threads[0], text: "", inFront: true)
        #expect(returns.draft(for: same) == Self.reply)
        #expect(AgentField(app: Self.slack, place: Self.ann, pane: Self.threads[1], text: "Lunch?", inFront: true, selected: 0..<0)
            .caretMove(sincePutIn: same) == .stays)
    }

    @Test(arguments: [true, false])
    func aLaterLookupDoesNotSendTheReplyToAnotherConversation(isDone: Bool) throws {
        let returns = Kept()
        try returns.began("a")
        if !isDone { returns.state.found("a", in: Self.threads[0]) }
        #expect(returns.ended("a", reply: Self.reply.text, succeeded: true))
        if isDone { returns.state.found("a", in: Self.threads[0]) }
        let other = AgentField(app: Self.slack, place: Self.ann, pane: Self.threads[0], text: "", inFront: true)
        #expect(returns.draft(for: other) == nil)
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
    }

    @Test func aBoxThatIsNeitherAChatsNorAThreadsIsNotKept() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
        var returns = AgentReturns()
        returns.asked("token", at: place, now: Self.start)
        returns.found("token", in: AgentPane(holders: []))
        returns.began("a", asked: "token", at: place, now: Self.start + 1)
        let kept = returns.ended("a", reply: "Done.", succeeded: true)
        #expect(!kept && returns.isEmpty, "the usual notification tells it")
    }

    static let chatBox = [AgentPane.Holder(classes: ["ql-container"]), .init(classes: ["p-workspace__input", "p-workspace__input--message_pane"])]
    static let threadBox = [AgentPane.Holder(classes: ["p-threads_footer__input"]), .init(id: "C024BE91L-1766690000.000100-thread-list-Thread_input")]
    static let thread = AgentPane.thread("C024BE91L-1766690000.000100", in: "T024BE7LD")
    static let panes: [([AgentPane.Holder], String?, AgentPane)] = [
        (chatBox, "https://app.slack.com/client/T024BE7LD/D024BE91L", annChat),
        (chatBox, "https://app.slack.com/client/T024BE7LD/D024BE91L/thread/D024BE91L-1766690000.000100?x=1", annChat),
        (chatBox, "https://app.slack.com/client/E024BE7LD/G024BE91L", .chat("G024BE91L", in: "E024BE7LD")),
        (chatBox, "https://app.slack.com/client/T024BE7LD/threads", .unknown), (chatBox, "https://app.slack.com/client/T024BE7LD", .unknown),
        (chatBox, "https://app.slack.com/client/later/D024BE91L", .unknown), (chatBox, "https://app.slack.com/T024BE7LD/D024BE91L", .unknown),
        (chatBox, "https://app.slack.com.example.com/client/T024BE7LD/D024BE91L", .unknown), (chatBox, "https://app.slack.com/", .unknown), (chatBox, nil, .unknown),
        (threadBox, "https://app.slack.com/client/T024BE7LD/threads", thread), (threadBox, "https://app.slack.com/client/T024BE7LD/C024BE91L", thread),
        (threadBox, nil, .unknown), (threadBox + chatBox, "https://app.slack.com/client/T024BE7LD/C024BE91L", .unknown),
        ([threadBox[0]], "https://app.slack.com/client/T024BE7LD/C024BE91L", .unknown),
        ([threadBox[0], .init(id: "-thread-list-Thread_input")], "https://app.slack.com/client/T024BE7LD/C024BE91L", .unknown),
        ([threadBox[0], .init(id: "C024BE91L-x-thread-list-Thread_input")], "https://app.slack.com/client/T024BE7LD/C024BE91L", .unknown),
        ([.init(classes: ["p-sidebar_text_filter_input_header"])], "https://app.slack.com/client/T024BE7LD/C024BE91L", .unknown), ([], nil, .unknown),
    ]

    @Test(arguments: panes)
    func aBoxIsToldByWhatHoldsItAndItsPage(holders: [AgentPane.Holder], page: String?, pane: AgentPane) {
        #expect(AgentPane(holders: holders + [.init(page: page.flatMap(URL.init(string:)))]) == pane)
    }

    @Test func theInstructionAddedForClaudeIsNotPartOfTheQuestion() {
        #expect(AgentPlace.question(in: AgentPlace.asked("why did it fail")) == "why did it fail")
        #expect(AgentPlace.question(in: "why did it fail") == "why did it fail")
    }

    @Test func aRefusedResultThatMayHaveBeenSentIsToldAndNotPutAgain() throws {
        var returns = try Self.finished().state
        let first = returns.draft(for: Self.field("", front: true))
        let draft = try #require(first)
        returns.put(draft, wrote: false)
        returns.used(Self.slack)
        let (again, told) = (returns.draft(for: Self.field("", front: true)), returns.takeGivenUp())
        #expect(again == nil && returns.isEmpty && told == [draft], "it may have gone in all the same")
    }

    @Test func aSecondAnnsBoxUnderThisAnnsAddressGetsNothing() throws {
        var (returns, boxes) = (try Self.finished().state, AgentBoxesSeen<String>(settling: 1))
        let looks: [(AgentPane, TimeInterval, puts: Bool)] = [(Self.annChat, 0, false), (Self.annChat, 1, true), (Self.others[0], 2, false),
                                                              (Self.annChat, 3, false), (Self.annChat, 3.5, false), (Self.annChat, 4, true)]
        for (pane, uptime, puts) in looks {
            var field = AgentField(app: Self.slack, place: Self.ann, pane: pane, text: "", inFront: true)
            boxes.startLook()
            field.justOpened = boxes.hasJustOpened("box", as: field, at: uptime)
            let draft = returns.draft(for: field)
            #expect((draft != nil) == puts, "the address may be ahead of the box, at \(uptime)")
        }
    }

    @Test func aBoxLeftWhileItWasStillOpeningGetsNothingBehind() throws {
        for wasEmptyBefore in [true, false] {
            let returns = Kept()
            try returns.began("a")
            if wasEmptyBefore { #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.state.wasEmptyWhenLeft("a")) }
            var opening = Self.field("", front: true)
            opening.justOpened = true
            #expect(returns.draft(for: opening) == nil && !returns.state.wasEmptyWhenLeft("a"), "a draft kept there may not be shown yet")
            returns.state.left(Self.field(""))
            #expect(returns.ended("a", reply: "It timed out.", succeeded: true))
            #expect(returns.draft(for: Self.field("")) == nil, "behind, an empty read may be old")
            #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        }
    }

    @Test func aBoxThatOpensAgainBehindGetsNothingUntilItIsSeenInFront() throws {
        let returns = try Self.finished()
        #expect(returns.state.wasEmptyWhenLeft("a"))
        var opening = Self.field("")
        opening.justOpened = true
        #expect(returns.draft(for: opening) == nil && !returns.state.wasEmptyWhenLeft("a"))
        #expect(returns.draft(for: Self.field("")) == nil, "it may hold a draft that isn't shown yet")
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        let searching = try Self.finished()
        var search = AgentField(app: Self.slack, place: nil, text: "", inFront: true)
        search.justOpened = true
        #expect(searching.draft(for: search) == nil && searching.state.wasEmptyWhenLeft("a"), "another box says nothing of this one")
    }

    @Test func aBoxUnderAnotherNameIsStillTheSameConversations() throws {
        let renamed = FieldPlace(window: Self.ann.window, label: "Message Ann Lee")
        for front in [true, false] {
            let returns = try Self.finished()
            #expect(returns.draft(for: Self.field("my own words", renamed, front: front)) == nil && !returns.state.wasEmptyWhenLeft("a"))
            #expect(returns.draft(for: Self.field("")) == nil, "the empty read may be older than the user's words")
        }
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("", renamed, front: true)) == nil && !returns.state.wasEmptyWhenLeft("a"), "not the box it was asked in")
        let unread = try Self.finished()
        #expect(unread.draft(for: Self.field(nil, front: true)) == nil && !unread.state.wasEmptyWhenLeft("a"), "nobody knows what it holds")
    }

    @Test func aRefusedWriteThatMayStillComeInIsNotWrittenOverByAnotherResult() throws {
        let returns = try Self.finished(["a": "It timed out.", "b": "It works now."])
        for _ in 0..<AgentReturns.mostRefusals {
            #expect(returns.state.wasEmptyWhenLeft("a") && returns.state.wasEmptyWhenLeft("b"))
            let draft = returns.draft(for: Self.field(""))
            #expect(draft == Self.reply)
            try returns.put(draft, wrote: false)
            #expect(returns.draft(for: Self.field("")) == nil && !returns.state.wasEmptyWhenLeft("b"), "the first may show up late")
            #expect(returns.draft(for: Self.field("", front: true, justUsed: true)) == nil)
        }
        #expect(returns.state.ids == ["b"])
    }

    @Test(arguments: ["", " \n", "\u{200D}", "\u{FEFF}\n\u{200B} \u{2060}"])
    func aReplyWithNothingToSeeIsNotADraft(reply: String) throws {
        let returns = Kept()
        try returns.began("a")
        #expect(!returns.ended("a", reply: reply, succeeded: true) && returns.isEmpty, "the usual notification tells it")
    }

    @Test func theBoxTheUserAskedInIsNotOpening() throws {
        var boxes = AgentBoxesSeen<String>(settling: 1)
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann, pane: Self.annChat))
        boxes.wasTypedIn("box", at: place)
        boxes.startLook()
        let asked = boxes.hasJustOpened("box", as: Self.field("", front: true), at: 0)
        var elsewhere = Self.field("", front: true)
        elsewhere.pane = Self.others[0]
        boxes.startLook()
        let (moved, back) = (boxes.hasJustOpened("box", as: elsewhere, at: 1), boxes.hasJustOpened("box", as: Self.field("", front: true), at: 2))
        #expect(!asked && moved && back)
    }

    @Test func aBoxNotSeenInALookOpensAnew() {
        var boxes = AgentBoxesSeen<String>(settling: 1)
        let field = AgentField(app: Self.slack, place: Self.ann, pane: Self.annChat, text: "", inFront: true)
        let opened = boxes.hasJustOpened("box", as: field, at: 0)
        boxes.startLook()
        let stayed = boxes.hasJustOpened("box", as: field, at: 5)
        let other = boxes.hasJustOpened("another box", as: field, at: 5)
        boxes.startLook()
        boxes.startLook()
        let returned = boxes.hasJustOpened("box", as: field, at: 9)
        #expect(opened && !stayed && other && returned)
    }

    @Test func itWaitsForItsConversation() throws {
        let returns = try Self.finished()
        for place in [Self.general, FieldPlace(window: Self.ann.window, label: Self.general.label), nil] {
            #expect(returns.draft(for: Self.field("", place, front: true)) == nil, "\(String(describing: place))")
        }
        #expect(returns.draft(for: Self.field("", front: true)) != nil)
    }

    static func place(_ window: String, _ label: String = "Message Ann", _ pane: AgentPane = annChat) throws -> AgentPlace {
        try #require(AgentPlace(app: slack, place: FieldPlace(window: window, label: label), pane: pane))
    }

    @Test(arguments: ["Ann (DM) - Team - 3 new items - Slack", "! Ann (DM) - Team - 12 个新项目 - Slack", "* Ann (DM) - New name - Slack"])
    func theTitleDoesNotTellAConversation(_ title: String) throws {
        let (now, asked) = (try Self.place(title), try Self.place("Ann (DM) - Team - Slack"))
        #expect(now.isSame(as: asked) && asked.isSame(as: now))
    }

    static let others: [AgentPane] = [.chat("D024BE91M", in: "T024BE7LD"), .chat("D024BE91L", in: "T024BE7LE"),
                                      .thread("D024BE91L-1766690000.000100", in: "T024BE7LD"), .unknown]

    @Test(arguments: others)
    func anotherAnnIsAnotherConversation(other: AgentPane) throws {
        let (ann, theOther) = (try Self.place("Ann (DM) - Team - Slack"), try Self.place("Ann (DM) - Team - Slack", "Message Ann", other))
        #expect(!ann.isSame(as: theOther) && !theOther.isSame(as: ann))
        #expect(try !ann.isSame(as: Self.place("Ann (DM) - Team - Slack", "Message Bob")), "the page may be ahead of the box")
    }

    @Test func aBoxThatWasNeverToldIsNotKept() throws {
        let untold = try Self.place("Ann (DM) - Team - Slack", "Message Ann", .unknown)
        var returns = AgentReturns()
        returns.began("a", at: untold, now: Self.start)
        let kept = returns.ended("a", reply: "Done.", succeeded: true)
        #expect(!kept && returns.isEmpty && !untold.isSame(as: untold), "the usual notification tells it")
    }

    @Test func whatTheUserWroteStays() throws {
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("my own words")) == nil)
        #expect(returns.draft(for: Self.field("my own words", front: true)) == nil)
        #expect(returns.draft(for: Self.field("")) == nil, "it held text when last seen: an empty read out of sight isn't trusted")
        #expect(returns.draft(for: Self.field("", front: true, composing: true)) == nil)
        #expect(returns.draft(for: Self.field("", front: true, secure: true)) == nil && returns.draft(for: Self.field(nil, front: true)) == nil)
        #expect(returns.draft(for: Self.field("", front: true)) != nil)
    }

    @Test func textSeenFromBehindKeepsTheBoxForTheUser() throws {
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("my own note")) == nil)
        #expect(returns.draft(for: Self.field("")) == nil, "the empty read may be older than the note")
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
    }

    @Test func aFieldNeverSeenInFrontIsNotWrittenOutOfSight() throws {
        let returns = Kept()
        try returns.began("a")
        #expect(returns.ended("a", reply: "Done.", succeeded: true) && returns.draft(for: Self.field("")) == nil)
    }

    @Test func leavingBeforeTheTaskHasStartedStillLetsItInOutOfSight() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann, pane: Self.annChat))
        var returns = AgentReturns()
        returns.asked("token", at: place, now: Self.start)
        returns.sawInFront(Self.field("", front: true))
        returns.left(Self.field(""))
        returns.began("a", asked: "token", at: place, now: Self.start + 1)
        #expect(returns.ids == ["a"] && returns.wasEmptyWhenLeft("a"))
        let (ended, draft) = (returns.ended("a", reply: "Done.", succeeded: true), returns.draft(for: Self.field("")))
        #expect(ended && draft?.text == "Done.")
    }

    @Test func whatWasTypedJustBeforeLeavingStays() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann, pane: Self.annChat))
        for typed in [Self.field("my own note"), Self.field(nil)] {
            var returns = AgentReturns()
            returns.asked("token", at: place, now: Self.start)
            returns.sawInFront(Self.field("", front: true))
            returns.left(typed)
            returns.began("a", asked: "token", at: place, now: Self.start + 1)
            let ended = returns.ended("a", reply: "Done.", succeeded: true)
            let (behind, inFront) = (returns.draft(for: Self.field("")), returns.draft(for: Self.field("", front: true)))
            #expect(ended && behind == nil, "an empty read out of sight may be old")
            #expect(inFront != nil)
        }
    }

    @Test func aKeyTypedSinceTheBoxWasSeenEmptyKeepsItForTheUser() throws {
        let returns = try Self.finished()
        returns.state.typed(in: "com.apple.Notes")
        #expect(returns.state.wasEmptyWhenLeft("a"), "typed elsewhere")
        returns.state.typed(in: Self.slack)
        returns.state.left(Self.field(""))
        #expect(returns.draft(for: Self.field("")) == nil, "the read on leaving may be older than the key")
        #expect(returns.draft(for: Self.field("", front: true)) != nil)
    }

    @Test(arguments: [true, false])
    func anEmptyReadRightAfterAKeyDoesNotSayTheBoxIsEmpty(keyIsTold: Bool) throws {
        let returns = try Self.finished()
        if keyIsTold { returns.state.typed(in: Self.slack) }
        #expect(returns.draft(for: Self.field("", front: true, justUsed: true, justTyped: true)) == nil)
        returns.state.left(Self.field(""))
        #expect(!returns.state.wasEmptyWhenLeft("a") && returns.draft(for: Self.field("")) == nil, "both reads may be older than the key")
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
    }

    @Test func aBoxInFrontThatCannotBeToldTakesThePermissionBackUnlessItIsQuietAndEmpty() throws {
        let inUse: [(inout AgentField) -> Void] = [{ $0.justTyped = true }, { $0.composing = true }, { $0.justOpened = true }, { $0.text = nil }]
        for use in inUse {
            let returns = try Self.finished()
            var untold = AgentField(app: Self.slack, place: Self.ann, text: "", inFront: true)
            use(&untold)
            #expect(returns.draft(for: untold) == nil)
            returns.state.left(Self.field(""))
            #expect(returns.draft(for: Self.field("")) == nil, "both empty reads may be older than the user's words")
            #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        }
        let quiet = try Self.finished()
        #expect(quiet.draft(for: AgentField(app: Self.slack, place: Self.ann, text: "", inFront: true)) == nil)
        #expect(quiet.draft(for: Self.field("")) == Self.reply)
    }

    @Test(arguments: [(true, false), (false, true), (true, true)])
    func aBoxInUseGetsNothingNorASecondTry(justUsed: Bool, justTyped: Bool) throws {
        for returns in [try Self.finished(), try Self.unseen()] {
            #expect(returns.draft(for: Self.field("", front: true, justUsed: justUsed, justTyped: justTyped)) == nil)
            #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
        }
    }

    @Test func aTaskToldAsEndedTwiceIsPutOnce() throws {
        let (waiting, put) = (try Self.finished(), try Self.finished())
        try put.put(put.draft(for: Self.field("")), wrote: true)
        for returns in [waiting, put] { #expect(returns.ended("a", reply: "Something else.", succeeded: true)) }
        #expect(waiting.draft(for: Self.field("")) == Self.reply)
        #expect(put.state.isPut("a") && put.draft(for: Self.field("", front: true)) == nil && put.isEmpty, "the user sent it")
    }

    @Test func aDraftStillBeingTypedWhenLeavingKeepsTheBoxForTheUser() throws {
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("", front: true, composing: true)) == nil)
        #expect(returns.draft(for: Self.field("")) == nil)
    }

    @Test func leavingAnEmptyBoxNeverSeenInFrontProvesNothing() throws {
        let returns = Kept()
        try returns.began("a")
        returns.state.left(Self.field(""))
        #expect(returns.ended("a", reply: "Done.", succeeded: true) && returns.draft(for: Self.field("")) == nil)
    }

    @Test func aTaskThatNeverStartedIsForgottenSoon() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann, pane: Self.annChat))
        var returns = AgentReturns()
        returns.asked("token", at: place, now: Self.start)
        returns.expire(now: Self.start + 119)
        #expect(!returns.isEmpty)
        returns.expire(now: Self.start + 121)
        #expect(returns.isEmpty)
        returns.began("a", asked: "token", at: place, now: Self.start + 122)
        let kept = returns.ended("a", reply: "Done.", succeeded: true)
        #expect(!kept && returns.isEmpty, "which box it was is no longer known: the usual notification tells it")
    }

    @Test func twoRepliesDoNotReplaceEachOther() throws {
        let returns = try Self.finished(["a": "First.", "b": "Second."])
        try returns.put(returns.draft(for: Self.field("")), wrote: true)
        #expect(returns.draft(for: Self.field("")) == nil)
        #expect(returns.draft(for: Self.field("First.", front: true)) == nil && returns.state.ids == ["b"])
        #expect(returns.draft(for: Self.field("")) == nil, "the first one was still there when last seen")
        #expect(returns.draft(for: Self.field("", front: true))?.text == "Second.")
    }

    @Test func whatIsNotPutBack() throws {
        for (reply, succeeded) in [("It broke.", false), ("  \n", true), (nil, true), (String(repeating: "x", count: 4001), true)] as [(String?, Bool)] {
            let returns = Kept()
            try returns.began("a")
            #expect(!returns.ended("a", reply: reply, succeeded: succeeded) && returns.isEmpty)
        }
        let returns = try Self.finished()
        #expect(!returns.ended("other", reply: "Hi", succeeded: true))
        returns.state.expire(now: Self.start + 3600)
        #expect(!returns.isEmpty)
        returns.state.expire(now: Self.start + 86_401)
        #expect(returns.isEmpty)
        for state in ["done", "exited"] { #expect(AgentSession(sessionId: "x", state: state).succeeded, "\(state)") }
        for state in ["failed", "stopped", "working"] { #expect(!AgentSession(sessionId: "x", state: state).succeeded, "\(state)") }
    }

    static let caretMoves: [(String?, FieldPlace, Bool, Range<Int>?, AgentField.CaretMove)] = [
        ("Meeting at ten", ann, false, 0..<0, .to(14)),
        ("Meeting at ten\n", ann, false, 0..<0, .to(14)),
        ("Meeting at ten \n", ann, false, 0..<0, .to(15)),
        ("会议十点 👍\n\u{FEFF}", ann, false, 0..<0, .to(7)),
        ("One\nTwo\n", ann, false, 0..<0, .to(7)),
        ("Meeting at ten", ann, false, 14..<14, .stays),
        ("xMeeting at ten", ann, false, 1..<1, .stays),
        ("Meeting at ten", ann, false, 0..<14, .stays),
        ("Meeting at ten", ann, false, nil, .notYet),
        ("\n", ann, false, 0..<0, .notYet),
        (nil, ann, false, 0..<0, .notYet),
        ("Lunch?", general, false, 0..<0, .stays),
        ("Meeting at ten", ann, true, 0..<0, .stays),
    ]

    @Test(arguments: caretMoves)
    func theCaretGoesBehindTheResultUnlessTheUserMovedIt(
        text: String?, place: FieldPlace, secure: Bool, selected: Range<Int>?, wanted: AgentField.CaretMove
    ) {
        for front in [true, false] {
            let now = AgentField(app: Self.slack, place: place, pane: Self.annChat, text: text, secure: secure, inFront: front, selected: selected)
            #expect(now.caretMove(sincePutIn: Self.field("", front: front)) == wanted, "\(text ?? "nil"), \(String(describing: selected))")
        }
    }

    @Test(arguments: ["com.tencent.xinWeChat", "com.google.Chrome", "com.apple.Notes"])
    func onlyAnAppWhoseFieldNamesItsChat(_ app: String) {
        #expect(AgentPlace(app: app, place: Self.ann) == nil && AgentPlace(app: Self.slack, place: FieldPlace(window: "Slack")) == nil)
    }
}
