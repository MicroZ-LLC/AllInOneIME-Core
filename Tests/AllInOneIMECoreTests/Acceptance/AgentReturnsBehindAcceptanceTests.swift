import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsBehindAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    static let oldReads = ["", "\n", "\u{FEFF}\n"]

    private func expectItWaitsUntilTheBoxIsSeenEmptyInFront(_ desk: Desk, telling old: String,
                                                            sourceLocation: SourceLocation = #_sourceLocation) {
        desk.toldBehind = old
        for _ in 0..<3 { desk.look() }
        #expect(desk.tries.isEmpty && desk.text == Box.own, "an old read lets nothing in", sourceLocation: sourceLocation)
        #expect(!desk.returns.isPut("a") && desk.returns.ids == ["a"] && desk.notified.isEmpty, "it waits", sourceLocation: sourceLocation)
        desk.comeBack()
        #expect(desk.tries.isEmpty && desk.text == Box.own, "their words are still there", sourceLocation: sourceLocation)
        desk.emptyTheBox()
        desk.look()
        #expect(desk.puts == [.init(text: Box.result, chat: Desk.ann, before: "")], sourceLocation: sourceLocation)
    }

    @Test(arguments: oldReads, [false, true])
    func textFoundFromBehindIsTheUsers(old: String, isDoneFirst: Bool) throws {
        let desk = try Box.asked()
        desk.appears(Box.own)
        desk.leave(told: old)
        desk.toldBehind = nil
        if isDoneFirst { #expect(desk.finish("a", Box.result)) }
        desk.look()
        desk.toldBehind = old
        if !isDoneFirst { #expect(desk.finish("a", Box.result)) }
        expectItWaitsUntilTheBoxIsSeenEmptyInFront(desk, telling: old)
    }

    @Test(arguments: Desk.atTheKeys)
    func textFoundFromBehindIsTheUsersWhateverTheyDoElsewhere(use: Desk.Use) throws {
        let desk = try Box.asked()
        desk.appears(Box.own)
        desk.leave(told: "")
        desk.use = use
        #expect(desk.finish("a", Box.result))
        desk.toldBehind = nil
        desk.look()
        desk.use = .quiet
        expectItWaitsUntilTheBoxIsSeenEmptyInFront(desk, telling: "")
    }

    @Test(arguments: [" ", "?", "👍", own])
    func aBoxThatReadsEmptyAgainFromBehindStillWaitsForALookInFront(theirs: String) throws {
        let desk = try Box.asked()
        desk.leave()
        desk.appears(theirs)
        desk.look()
        desk.emptyTheBox()
        #expect(desk.finish("a", Box.result))
        for _ in 0..<3 { desk.look() }
        #expect(desk.tries.isEmpty && desk.returns.ids == ["a"], "nobody knows from behind that the read isn't old")
        desk.comeBack()
        #expect(desk.puts == [.init(text: Box.result, chat: Desk.ann, before: "")])
    }

    static let own = Box.own

    @Test func textFoundFromBehindKeepsEveryResultOut() throws {
        let desk = Desk()
        for id in ["a", "b"] { try desk.ask(id) }
        desk.appears(Box.own)
        desk.leave(told: "")
        desk.toldBehind = nil
        desk.look()
        desk.toldBehind = ""
        for id in ["a", "b"] { #expect(desk.finish(id, "Result of \(id).")) }
        for _ in 0..<3 { desk.look() }
        #expect(desk.tries.isEmpty && desk.text == Box.own)
        desk.comeBack()
        for _ in 0..<4 {
            desk.emptyTheBox()
            desk.look()
        }
        #expect(desk.puts.map(\.text) == ["Result of a.", "Result of b."] && desk.overwritten.isEmpty && desk.returns.isEmpty)
    }

    enum Look: CaseIterable { case inFront, asSlackIsLeft, fromBehind }

    @Test(arguments: Look.allCases, Desk.Telling.untold)
    func textInABoxThatCannotBeToldMayBeTheUsersInTheAskedOne(look: Look, telling: Desk.Telling) throws {
        let desk = try Box.asked()
        desk.telling = telling
        desk.appears(Box.own)
        if look == .inFront { desk.look() }
        desk.leave(told: look == .asSlackIsLeft ? nil : "")
        if look == .fromBehind {
            desk.toldBehind = nil
            desk.look()
        }
        desk.toldBehind = ""
        desk.telling = .everything
        #expect(desk.finish("a", Box.result))
        expectItWaitsUntilTheBoxIsSeenEmptyInFront(desk, telling: "")
    }
}
