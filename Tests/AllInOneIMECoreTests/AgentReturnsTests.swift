import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsTests {
    static let slack = "com.tinyspeck.slackmacgap"
    static let ann = FieldPlace(window: "Ann (DM) - Team - Slack", label: "Message Ann")
    static let general = FieldPlace(window: "general (Channel) - Team - Slack", label: "Message #general")
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static func field(_ text: String?, _ place: FieldPlace? = ann, front: Bool = false, secure: Bool = false, composing: Bool = false) -> AgentField {
        AgentField(app: slack, place: place, text: text, secure: secure, inFront: front, composing: composing)
    }

    final class Kept {
        var state = AgentReturns()
        var isEmpty: Bool { state.isEmpty }
        func began(_ id: String, now: Date = AgentReturnsTests.start) throws {
            state.began(id, at: try #require(AgentPlace(app: slack, place: ann)), now: now)
        }
        func ended(_ id: String, reply: String?, succeeded: Bool) -> Bool { state.ended(id, reply: reply, succeeded: succeeded) }
        func draft(for field: AgentField) -> AgentReturns.Draft? { state.draft(for: field) }
        func put(_ draft: AgentReturns.Draft?, wrote: Bool) throws { state.put(try #require(draft), wrote: wrote) }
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

    @Test func aReplyThatIsNotThereOnComingBackIsPutOnceMore() throws {
        let returns = try Self.finished()
        try returns.put(returns.draft(for: Self.field("")), wrote: true)
        let again = try #require(returns.draft(for: Self.field("", front: true)))
        try returns.put(again, wrote: true)
        #expect(returns.draft(for: Self.field("", front: true)) == nil && returns.isEmpty, "sent or deleted since: left alone")
    }

    @Test func aFailedWriteIsTriedAgain() throws {
        let returns = try Self.finished()
        try returns.put(returns.draft(for: Self.field("")), wrote: false)
        #expect(!returns.state.isPut("a") && returns.draft(for: Self.field("")) != nil)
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
