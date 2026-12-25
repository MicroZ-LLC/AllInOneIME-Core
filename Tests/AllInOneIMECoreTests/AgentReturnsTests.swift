import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsTests {
    static let slack = "com.tinyspeck.slackmacgap"
    static let ann = FieldPlace(window: "Ann (DM) - Team - Slack", label: "Message Ann")
    static let general = FieldPlace(window: "general (Channel) - Team - Slack", label: "Message #general")
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func field(_ text: String?, _ place: FieldPlace? = ann, front: Bool = false, secure: Bool = false, composing: Bool = false,
                      justUsed: Bool = false) -> AgentField {
        AgentField(app: slack, place: place, text: text, secure: secure, inFront: front, composing: composing, justUsed: justUsed)
    }

    final class Kept {
        var state = AgentReturns()
        var isEmpty: Bool { state.isEmpty }
        func began(_ id: String, now: Date = AgentReturnsTests.start) throws {
            state.began(id, at: try #require(AgentPlace(app: slack, place: ann)), now: now)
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
        #expect(!returns.state.isPut("a") && returns.draft(for: Self.field("")) != nil)
        #expect(returns.draft(for: Self.field("It timed out.")) == nil && returns.state.isPut("a"))
        #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty, "not put twice")
    }

    @Test func aReplyWaitsWhileTheUserIsStillAtTheKeys() throws {
        let returns = try Self.finished()
        #expect(returns.draft(for: Self.field("", front: true, justUsed: true)) == nil && returns.state.wasEmptyWhenLeft("a"))
        #expect(returns.draft(for: Self.field("", front: true)) == Self.reply)
    }

    static let boxes: [(String?, String, Bool)] = [
        ("One\n\nTwo\n\u{FEFF}", "One\nTwo", true), ("xIt broke.", "It broke.", true), ("• one\n• two", "- one\n- two", true),
        ("👍\n", "👍", true), ("Lunch?", "It broke.", false), ("\n", "It broke.", false), ("\n", "👍", false), (nil, "It broke.", false),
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

    static let threads = [AgentPane.thread("C024BE91L-1766690000.000100"), .thread("C024BE91L-1766690000.000200"), .chat, .unknown]

    @Test func aReplyAskedInAThreadGoesBackToThatThreadOnly() throws {
        let returns = Kept()
        try returns.began("a")
        returns.state.found("a", in: Self.threads[0])
        #expect(returns.ended("a", reply: Self.reply.text, succeeded: true))
        for pane in Self.threads.dropFirst() {
            #expect(returns.draft(for: AgentField(app: Self.slack, place: Self.ann, pane: pane, text: "", inFront: true)) == nil, "\(pane)")
        }
        let same = AgentField(app: Self.slack, place: Self.ann, pane: Self.threads[0], text: "", inFront: true)
        #expect(returns.draft(for: same) == Self.reply)
        #expect(AgentField(app: Self.slack, place: Self.ann, pane: Self.threads[1], text: "Lunch?", inFront: true, selected: 0..<0)
            .caretMove(sincePutIn: same) == .stays)
    }

    @Test func aBoxThatIsNeitherAChatsNorAThreadsIsNotKept() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
        var returns = AgentReturns()
        returns.asked("token", at: place, now: Self.start)
        returns.found("token", in: .unknown)
        returns.began("a", asked: "token", at: place, now: Self.start + 1)
        let kept = returns.ended("a", reply: "Done.", succeeded: true)
        #expect(!kept && returns.isEmpty, "the usual notification tells it")
    }

    static let panes: [([AgentPane.Holder], AgentPane)] = [
        ([.init(classes: ["ql-container"]), .init(classes: ["p-workspace__input", "p-workspace__input--message_pane"])], .chat),
        ([.init(classes: ["p-threads_footer__input"]), .init(id: "C024BE91L-1766690000.000100-thread-list-Thread_input")],
         .thread("C024BE91L-1766690000.000100")),
        ([.init(classes: ["p-threads_footer__input"]), .init(id: "C024BE91L")], .unknown),
        ([.init(classes: ["p-threads_footer__input"]), .init(id: "-thread-list-Thread_input")], .unknown),
        ([.init(id: "C024BE91L-1766690000.000100-thread-list-Thread_input", classes: ["p-workspace__input--message_pane"])], .unknown),
        ([.init(classes: ["p-workspace__input--message_pane--other"]), .init(classes: ["p-sidebar_text_filter_input_header"])], .unknown),
        ([], .unknown),
    ]

    @Test(arguments: panes)
    func aBoxIsToldByWhatHoldsIt(holders: [AgentPane.Holder], pane: AgentPane) {
        #expect(AgentPane(holders: holders) == pane)
    }

    @Test func theInstructionAddedForClaudeIsNotPartOfTheQuestion() {
        #expect(AgentPlace.question(in: AgentPlace.asked("why did it fail")) == "why did it fail")
        #expect(AgentPlace.question(in: "why did it fail") == "why did it fail")
    }

    @Test func itWaitsForItsConversation() throws {
        let returns = try Self.finished()
        for place in [Self.general, FieldPlace(window: Self.ann.window, label: Self.general.label),
                      FieldPlace(window: "Ann (DM) - Other - Slack", label: Self.ann.label), nil] {
            #expect(returns.draft(for: Self.field("", place, front: true)) == nil, "\(String(describing: place))")
        }
        #expect(returns.draft(for: Self.field("", front: true)) != nil)
    }

    @Test(arguments: ["Ann (DM) - Team - 3 new items - Slack", "! Ann (DM) - Team - 1 new item - Slack", "* Ann (DM) - Team - Slack"])
    func unreadMarksInTheTitleAreTheSameConversation(_ title: String) throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
        #expect(place.isSame(as: FieldPlace(window: title, label: "Message Ann")))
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

    @Test func aFieldNeverSeenInFrontIsNotWrittenOutOfSight() throws {
        let returns = Kept()
        try returns.began("a")
        #expect(returns.ended("a", reply: "Done.", succeeded: true) && returns.draft(for: Self.field("")) == nil)
    }

    @Test func leavingBeforeTheTaskHasStartedStillLetsItInOutOfSight() throws {
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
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
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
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
        let place = try #require(AgentPlace(app: Self.slack, place: Self.ann))
        var returns = AgentReturns()
        returns.asked("token", at: place, now: Self.start)
        returns.expire(now: Self.start + 119)
        #expect(!returns.isEmpty)
        returns.expire(now: Self.start + 121)
        #expect(returns.isEmpty)
        returns.began("a", asked: "token", at: place, now: Self.start + 122)
        #expect(returns.ids == ["a"] && !returns.wasEmptyWhenLeft("a"), "a slow start still counts, unseen")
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
        #expect(AgentSession(sessionId: "x", state: "done").succeeded && !AgentSession(sessionId: "x", state: "failed").succeeded)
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
            let now = AgentField(app: Self.slack, place: place, text: text, secure: secure, inFront: front, selected: selected)
            #expect(now.caretMove(sincePutIn: Self.field("", front: front)) == wanted, "\(text ?? "nil"), \(String(describing: selected))")
        }
    }

    @Test(arguments: ["com.tencent.xinWeChat", "com.google.Chrome", "com.apple.Notes"])
    func onlyAnAppWhoseFieldNamesItsChat(_ app: String) {
        #expect(AgentPlace(app: app, place: Self.ann) == nil && AgentPlace(app: Self.slack, place: FieldPlace(window: "Slack")) == nil)
    }

    @Test(arguments: [true, false])
    func whatWasHiddenFromClaudeIsShownAgainInTheBox(inSlack: Bool) throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        world.config.redaction = RedactionSettings(enabled: true)
        let rig = KRRig(world, app: inSlack ? Self.slack : "com.apple.Notes")
        let (sent, shown) = (Box(), Box())
        rig.host.session.services.startAgent = { prompt in
            sent.add(prompt)
            return "9b90f24f"
        }
        rig.host.session.services.showInAgentReply = { id, hidden in shown.add(id + ": " + hidden.restore("Ask [EMAIL_1].")) }
        rig.host.session.services.keepAgentPlace = { _ in { _ in shown.add("kept") } }
        rig.host.type("@agent is ann@example.com right")
        rig.host.fieldTold(FieldTicket(element: 1, place: Self.ann))
        rig.host.press(FakeHost.enter)
        #expect(rig.host.settle { !sent.all.isEmpty && (!inSlack || shown.all.count == 2) })
        #expect(sent.all.first?.hasPrefix("is [EMAIL_1] right") == true, "\(sent.all)")
        #expect(shown.all == (inSlack ? ["9b90f24f: Ask ann@example.com.", "kept"] : []))
    }

    @Test(arguments: [true, false])
    func askingInSlackKeepsThePlace(_ told: Bool) throws {
        let world = KRWorld(language: "en")
        world.config.claudeInBackground = true
        let rig = KRRig(world, app: Self.slack)
        let (sent, kept) = (Box(), Box())
        var (places, composing): ([AgentPlace], [Bool]) = ([], [])
        rig.host.session.services.startAgent = { prompt in
            sent.add(prompt)
            return "9b90f24f"
        }
        rig.host.session.services.keepAgentPlace = { place in
            places.append(place)
            composing.append(rig.host.composer.isComposing)
            return { id in kept.add(id) }
        }
        rig.host.type("@agent why did it fail")
        if told { rig.host.fieldTold(FieldTicket(element: 1, place: Self.ann)) }
        rig.host.press(FakeHost.enter)
        #expect(rig.host.settle { !sent.all.isEmpty && (!told || !kept.all.isEmpty) })
        let prompt = try #require(sent.all.first)
        #expect(prompt.contains("why did it fail") && prompt.contains(AgentPlace.request) == told)
        #expect(places.map(\.place) == (told ? [Self.ann] : []) && kept.all == (told ? ["9b90f24f"] : []))
        #expect(!composing.contains(true) && !rig.host.composer.isComposing, "the box is looked at right after asking")
    }

    private final class Box: Sendable {
        private let texts = Locked(initialState: [String]())
        var all: [String] { texts.withLock { $0 } }
        func add(_ text: String) { texts.withLock { $0.append(text) } }
    }
}
