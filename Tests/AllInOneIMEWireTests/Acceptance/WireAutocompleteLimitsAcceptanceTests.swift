import AllInOneIMECore
@testable import AllInOneIMEWire
import Foundation
import Testing

struct WireAutocompleteLimitsAcceptanceTests {
    typealias App = WireAutocompleteApp

    static func isBadMessage(_ messages: [EngineMessage]) -> Bool {
        messages.contains { if case .error(_, .badMessage, _, _) = $0 { true } else { false } }
    }

    static func text<T: Encodable>(_ value: T) throws -> String { String(decoding: try WireJSON.encode(value), as: UTF8.self) }

    @Test func whatFollowsIsUnknownNothingOrText() throws {
        #expect(try Self.text(WireContext(before: "a")) == #"{"before":"a"}"#)
        #expect(try Self.text(WireContext(before: "a", after: "")) == #"{"after":"","before":"a"}"#)
        #expect(try Self.text(WireContext(before: "a", after: "b")) == #"{"after":"b","before":"a"}"#)
        for (json, after) in [(#"{"before":"a"}"#, nil), (#"{"after":""}"#, ""), (#"{"after":" b"}"#, " b")] as [(String, String?)] {
            #expect(try WireJSON.decode(WireContext.self, from: Data(json.utf8)).after == after, "\(json)")
        }
    }

    @Test func theWelcomeHasTheNewLimitsOnlyWhenTheyAreSet() throws {
        #expect(try Self.text(WireLimits()) == #"{"contextBefore":32,"selection":10002}"#)
        let set = WireLimits(contextBefore: 256, contextAfter: 200, readBefore: 1500)
        #expect(try Self.text(set) == #"{"contextAfter":200,"contextBefore":256,"readBefore":1500,"selection":10002}"#)
        #expect(try WireJSON.decode(WireLimits.self, from: Data(#"{"contextBefore":32,"selection":10002}"#.utf8)) == WireLimits())
        #expect(try App().welcome?.limits == set)
        #expect(try App(offers: false, limits: WireLimits()).welcome?.limits == WireLimits())
    }

    @Test(arguments: [("a", 200, false), ("a", 201, true), ("😀", 100, false), ("😀", 101, true)])
    func aKeysAfterHasAtMost200Units(text: (unit: String, count: Int, refused: Bool)) throws {
        let app = try App()
        let context = WireContext(sel: [0, 0], after: String(repeating: text.unit, count: text.count))
        let answers = try app.send(.keyDown(KeyFrame(sid: 1, t: 2000, key: App.key("a"), ctx: context)))
        #expect(Self.isBadMessage(answers) == text.refused, "\(answers)")
    }

    @Test(arguments: [(256, false), (257, true)])
    func aKeysBeforeHasNoMoreThanItHad(units: Int, refused: Bool) throws {
        let app = try App()
        let context = WireContext(sel: [units, units], before: String(repeating: "a", count: units), after: "")
        let answers = try app.send(.keyDown(KeyFrame(sid: 1, t: 2000, key: App.key("a"), ctx: context)))
        #expect(Self.isBadMessage(answers) == refused, "\(answers)")
    }

    @Test(arguments: [(257, 0, false), (1500, 200, false), (1501, 0, true), (10, 201, true)])
    func aReadsAnswerHasUpToReadBefore(before: Int, after: Int, refused: Bool) throws {
        let app = try App()
        app.answersReads = false
        try app.type("3+5=")
        app.pass(0.1)
        let read = try #require(app.reads.last)
        let context = WireContext(sel: [before, before], before: String(repeating: "a", count: before),
                                  after: String(repeating: "b", count: after))
        #expect(Self.isBadMessage(try app.applied(read, context)) == refused)
        #expect(app.ghost == nil)
    }

    @Test func theAnswerToAPushWithOutputsIsNoRead() throws {
        let app = try App()
        let session = try #require(app.host.session)
        session.pushOutputs([.commit(text: "Hello.")])
        try app.handlePushes()
        let pushed = try #require(app.pushes.last)
        #expect(pushed == .apply(sid: 1, focus: 1, outputs: [.commit(text: "Hello.")]) && app.reads.isEmpty)
        #expect(app.before == "Hello.")
    }

    @Test func anAnswerToNoReadIsHeldToAKeysLimit() throws {
        let app = try App()
        let long = WireContext(before: String(repeating: "a", count: 257), after: "")
        #expect(Self.isBadMessage(try app.applied(9999, long)))
    }

    @Test func aReadIsAnApplyWithoutOutputsForTheFocusedField() throws {
        let app = try App()
        try app.type("3+5=")
        app.pass(0.1)
        #expect(app.pushes.first == .apply(sid: 1, focus: 1, outputs: []))
    }

    @Test func aRefusedAnswerToAReadShowsNothingAndTheNextSumIsStillAnswered() throws {
        let app = try App()
        app.answersReads = false
        try app.type("3+5=")
        app.pass(0.1)
        let read = try #require(app.reads.last)
        #expect(Self.isBadMessage(try app.applied(read, WireContext(before: String(repeating: "a", count: 1501), after: ""))))
        #expect(app.ghost == nil && app.panels.isEmpty)
        app.answersReads = true
        try app.type(" and 2+2=")
        app.pass(1)
        #expect(app.ghost == "4", "\(app.reads.count) reads")
    }
}
