import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentMailTests {
    static let outlook = "com.microsoft.Outlook"
    static let box = AgentPane.box(UUID())
    static let mail = "\n\nBest,\nAnn\n\nOn Monday Bob wrote:\nCan you send the numbers?"
    static let place = FieldPlace(window: "Re: Q3 - numbers", label: "Message body")
    static let result = "Hi Bob,\nhere they are."

    static let asked = AgentMailText(mail, selected: 0..<0)

    static func field(_ now: String, pane: AgentPane = box, front: Bool = false, caret: Int = 0) -> AgentField {
        AgentField(
            app: outlook, place: place, pane: pane, text: asked?.told(now, selected: caret..<caret), inFront: front,
            selected: caret..<caret)
    }

    static func finished(_ seen: String = mail) throws -> AgentReturns {
        var returns = AgentReturns()
        returns.began("a", at: try #require(AgentPlace(app: outlook, place: place, pane: box)), now: Date())
        let early = returns.draft(for: field(seen, front: true))
        let kept = returns.ended("a", reply: result, succeeded: true)
        #expect(early == nil && kept)
        return returns
    }

    @Test(arguments: [("", "Hi"), ("Hi\n", ""), ("\n", "x\n")])
    func whatWasAddedIsToldWhereverItStands(before: String, added: String) throws {
        let text = try #require(AgentMailText(before + Self.mail, selected: 0..<0))
        #expect(text.added(in: before + added + Self.mail)?.count == added.count)
        #expect(text.told(before + Self.mail, selected: 0..<0).isEmpty)
    }

    @Test func aMailThatLostOrChangedWordsIsTheUsers() throws {
        let text = try #require(Self.asked)
        #expect(text.added(in: Self.mail.replacingOccurrences(of: "Ann", with: "Bea")) == nil)
        #expect(text.told("Best,", selected: 0..<0) == "Best,", "told whole: it isn't free")
        for emptied in ["", "\n"] {
            #expect(!AgentField.isEmpty(text.told(emptied, selected: 0..<0)), "an emptied mail isn't the mail it was asked in")
        }
    }

    @Test func aCaretPutElsewhereKeepsTheResultOutOfTheQuote() throws {
        #expect(Self.field(Self.mail).isEmpty && !Self.field(Self.mail, caret: 30).isEmpty)
        #expect(Self.asked?.told("Hi" + Self.mail, selected: 2..<2) == "Hi", "the caret follows what was put in")
        #expect(AgentMailText(Self.mail, selected: 2..<5) == nil, "selected words would be replaced")
    }

    @Test func theResultGoesIntoAMailThatHoldsASignatureAndAQuote() throws {
        var returns = try Self.finished()
        let free = Self.field(Self.mail)
        let put = returns.draft(for: free)
        let draft = try #require(put)
        #expect(draft.text == Self.result)
        returns.put(draft, wrote: true, seen: false)
        returns.saw(Self.field("Hi Bob,\nhere they are." + Self.mail))
        #expect(returns.isPut("a"))
    }

    @Test(arguments: ["I wrote this. " + mail, "", "Best,"])
    func aMailTheUserWentOnWithIsLeftAlone(now: String) throws {
        var returns = try Self.finished(now)
        for front in [false, true] {
            let draft = returns.draft(for: Self.field(now, front: front))
            #expect(draft == nil, "in front: \(front)")
        }
        returns.giveUpIfChanged(Self.field(now))
        let told = returns.takeGivenUp().map(\.text)
        #expect(told == [Self.result] && returns.isEmpty, "the user is told the result instead")
    }

    @Test func aMailThatIsStillFreeOrStillWaitedForIsNotGivenUp() throws {
        var returns = try Self.finished()
        returns.giveUpIfChanged(Self.field(Self.mail))
        #expect(!returns.isEmpty)
        var working = AgentReturns()
        working.began("a", at: try #require(AgentPlace(app: Self.outlook, place: Self.place, pane: Self.box)), now: Date())
        working.giveUpIfChanged(Self.field("Hi" + Self.mail))
        working.giveUp("a")
        #expect(!working.isEmpty, "the words may be gone again when the task ends")
    }

    @Test func aTaskWhoseMailWentOnBeforeItsNextTaskIsOnlyTold() throws {
        var returns = try Self.finished()
        let ready = returns.onlyTell("a")
        let told = returns.takeGivenUp().map(\.text)
        #expect(ready == ["a"] && told == [Self.result] && returns.isEmpty)
        returns.asked("token", at: try #require(AgentPlace(app: Self.outlook, place: Self.place, pane: Self.box)), now: Date())
        returns.began("b", asked: "token", at: try #require(AgentPlace(app: Self.outlook, place: Self.place)), now: Date())
        let working = returns.onlyTell("token")
        #expect(working == ["b"] && returns.isOnlyTold("b"))
        let kept = returns.ended("b", reply: Self.result, succeeded: true)
        #expect(!kept && returns.isEmpty)
    }

    @Test func typingInAnotherMailHoldsTheResultBackOnlyWhileItGoesOn() throws {
        var returns = try Self.finished()
        returns.typed(in: Self.outlook)
        var typing = Self.field(Self.mail, front: true)
        typing.justTyped = true
        let meanwhile = returns.draft(for: typing)
        #expect(meanwhile == nil && returns.ids(in: Self.outlook) == ["a"])
        let afterwards = returns.draft(for: Self.field(Self.mail))
        #expect(afterwards?.text == Self.result, "the text and the caret say that it's free, also from behind")
    }

    @Test func aResultTheMailNeverShowedIsToldAndNotPutInTwice() throws {
        var returns = try Self.finished()
        let first = returns.draft(for: Self.field(Self.mail))
        returns.put(try #require(first), wrote: true, seen: false)
        let second = returns.draft(for: Self.field(Self.mail, front: true))
        let told = returns.takeGivenUp().map(\.text)
        #expect(second == nil && told == [Self.result])
    }

    @Test func anotherMailGetsNothing() throws {
        var returns = try Self.finished()
        for pane in [AgentPane.box(UUID()), .unknown] {
            let draft = returns.draft(for: Self.field(Self.mail, pane: pane))
            #expect(draft == nil)
        }
    }

    @Test func aBoxOfThisRunIsNoPlaceToKeepForLater() throws {
        let kept = try JSONDecoder().decode(AgentPane.self, from: JSONEncoder().encode(Self.box))
        #expect(kept == .unknown && Self.box.link == nil)
    }

    @Test func claudeIsToldThatItWritesIntoAnEmail() throws {
        let place = try #require(AgentPlace(app: Self.outlook, place: Self.place))
        let asked = place.asked("answer Bob")
        #expect(asked.hasSuffix(AgentPlace.requestInMail) && AgentPlace.question(in: asked) == "answer Bob")
        let back = AgentTaskReturn(to: place)
        #expect(!back.line.contains("Q3") && back.line != back.waiting.line && back.putIn.line != AgentTaskReturn.putIn.line)
    }

    @Test(arguments: [AgentPlace.requestInMail, AgentPlace.request, AgentPlace.requestAnywhere])
    func aRunningTaskIsListedByItsQuestionAlone(request: String) throws {
        func name(of told: String) throws -> String? {
            let listed = try JSONSerialization.data(withJSONObject: [["sessionId": "a", "kind": "background", "name": told]])
            return ClaudeAgents.sessions(from: listed).first?.name
        }
        let whole = ("...tell Bob.\nThis was late.\n\n" + request).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let cuts = [whole, String(whole.dropLast(40)), whole.prefix(60) + "…", whole.prefix(60) + "...", String(whole.prefix(37))]
        for cut in cuts {
            #expect(try name(of: cut) == "...tell Bob. This was late.", "\(cut)")
        }
        #expect(try name(of: "Tell Bob. This was late.") == "Tell Bob. This was late.")
        #expect(try name(of: "Numbers for Bob") == "Numbers for Bob")
    }
}
