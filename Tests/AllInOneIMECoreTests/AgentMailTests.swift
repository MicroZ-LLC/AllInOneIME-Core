import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentMailTests {
    static let outlook = "com.microsoft.Outlook"
    static let box = AgentPane.box(UUID())
    static let mail = "\n\nBest,\nAnn\n\nOn Monday Bob wrote:\nCan you send the numbers?"
    static let place = FieldPlace(window: "Re: Q3 - numbers", label: "Message body")
    static let result = "Hi Bob,\nhere they are."

    static func field(_ now: String, pane: AgentPane = box, front: Bool = false) -> AgentField {
        AgentField(app: outlook, place: place, pane: pane, text: AgentMailText(mail).told(now), inFront: front, selected: 0..<0)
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
    func whatWasAddedIsToldWhereverItStands(before: String, added: String) {
        let text = AgentMailText(before + Self.mail)
        #expect(text.added(in: before + added + Self.mail)?.count == added.count)
        #expect(text.added(in: before + Self.mail)?.isEmpty == true)
    }

    @Test func aMailThatLostOrChangedWordsIsTheUsers() {
        let text = AgentMailText(Self.mail)
        #expect(text.added(in: Self.mail.replacingOccurrences(of: "Ann", with: "Bea")) == nil)
        #expect(text.told("Best,") == "Best,", "told whole: it isn't free")
        #expect(text.told("") == nil && text.told("\n") == nil, "an emptied mail isn't the mail it was asked in")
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
}
