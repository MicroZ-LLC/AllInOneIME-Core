import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsOnceAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    @Test(arguments: Desk.atTheKeys)
    func aBoxInUseGetsNothingUntilItIsQuiet(use: Desk.Use) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.use = use
            #expect(desk.finish("a", Box.result))
            for _ in 0..<3 { desk.look() }
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "behind: \(behind)")
            desk.use = .quiet
            desk.look()
            #expect(desk.text == Box.result && desk.puts.count == 1, "behind: \(behind)")
        }
    }

    @Test(arguments: Desk.atTheKeys)
    func aBoxInUseGetsNoSecondTryUntilItIsQuiet(use: Desk.Use) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.writing = .loses
            #expect(desk.finish("a", Box.result))
            #expect(desk.tries.count == 1 && desk.text.isEmpty && !desk.returns.isPut("a"), "put, and it never showed")
            desk.use = use
            desk.writing = .takes
            desk.comeBack()
            for _ in 0..<3 { desk.look() }
            #expect(desk.tries.count == 1 && desk.returns.ids == ["a"] && desk.notified.isEmpty, "behind: \(behind)")
            desk.use = .quiet
            desk.look()
            #expect(desk.text == Box.result && desk.tries.count == 2, "behind: \(behind)")
            desk.emptyTheBox()
            for _ in 0..<3 { desk.look() }
            #expect(desk.text.isEmpty && desk.tries.count == 2 && desk.returns.isEmpty && desk.notified.isEmpty)
        }
    }

    @Test(arguments: Desk.atTheKeys)
    func aKeyThatTheBoxDoesNotShowYetIsTheUsers(use: Desk.Use) throws {
        for wasLost in [false, true] {
            let desk = try Box.asked()
            if wasLost {
                desk.writing = .loses
                desk.finish("a", Box.result)
            }
            desk.use = use
            desk.writing = .takes
            if !wasLost { desk.finish("a", Box.result) }
            desk.look()
            desk.type(Box.own)
            desk.use = .quiet
            desk.look()
            #expect(desk.text == Box.own && desk.puts.isEmpty && !desk.returns.isPut("a"), "lost before: \(wasLost)")
            #expect(desk.notified == (wasLost ? [Box.result] : []), "told where it can't go in any more")
            desk.emptyTheBox()
            desk.look()
            #expect(desk.puts.map(\.text) == (wasLost ? [] : [Box.result]))
        }
    }

    @Test func aBoxThatKeepsRefusingIsGivenUpAfterAFewTriesAndTheResultTold() throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            desk.writing = .refuses
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            #expect(desk.tries.count == 1 && desk.notified.isEmpty && desk.returns.ids == ["a"], "one refusal isn't the end")
            for _ in 0..<10 {
                desk.comeBack()
                guard behind else { continue }
                desk.leave()
                desk.look()
            }
            #expect((2...5).contains(desk.tries.count), "\(desk.tries.count) tries, behind: \(behind)")
            #expect(desk.notified == [Box.result] && desk.returns.isEmpty, "told once, behind: \(behind)")
            desk.writing = .takes
            desk.comeBack()
            #expect(desk.puts.isEmpty && desk.text.isEmpty && desk.notified.count == 1, "what was told isn't put too")
        }
    }

    @Test func aResultGivenUpDoesNotTakeTheNextOneWithIt() throws {
        let desk = Desk()
        for id in ["a", "b"] { try desk.ask(id) }
        desk.writing = .refuses
        for id in ["a", "b"] { #expect(desk.finish(id, "Result of \(id).")) }
        for _ in 0..<20 where desk.notified.isEmpty { desk.look() }
        #expect(desk.notified.count == 1 && desk.returns.ids.count == 1)
        desk.writing = .takes
        desk.look()
        #expect(desk.puts.count == 1 && (desk.notified + desk.puts.map(\.text)).sorted() == ["Result of a.", "Result of b."])
    }

    struct Report: Sendable, CustomTestStringConvertible {
        var reply: String?
        var succeeded = true

        var testDescription: String { "\(reply.map { String($0.prefix(20)) } ?? "no reply"), succeeded: \(succeeded)" }
    }

    static let again = [Report(reply: Box.result), Report(reply: "Something else."), Report(reply: ""), Report(reply: nil),
                        Report(reply: nil, succeeded: false), Report(reply: "It failed.", succeeded: false),
                        Report(reply: String(repeating: "x", count: 5_000))]

    enum Waiting: CaseIterable { case behindTheirWords, inAnotherConversation, whileInUse, refused, lost }

    private func waiting(_ why: Waiting) throws -> Desk {
        let desk = try Box.asked()
        switch why {
        case .behindTheirWords: desk.type(Box.own)
        case .inAnotherConversation: desk.open = Desk.plans
        case .whileInUse: desk.use = .both
        case .refused: desk.writing = .refuses
        case .lost: desk.writing = .loses
        }
        #expect(desk.finish("a", Box.result))
        #expect(desk.puts.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"])
        return desk
    }

    @Test(arguments: Waiting.allCases, again)
    func aSecondReportDoesNotReplaceAResultThatWaits(why: Waiting, second: Report) throws {
        let desk = try waiting(why)
        desk.writing = .takes
        desk.finish("a", second.reply, succeeded: second.succeeded)
        if why == .behindTheirWords { desk.emptyTheBox() }
        desk.open = Desk.ann
        desk.use = .quiet
        desk.look()
        #expect(desk.puts == [.init(text: Box.result, chat: Desk.ann, before: "")])
        desk.look()
        desk.emptyTheBox()
        for _ in 0..<3 { desk.look() }
        #expect(desk.text.isEmpty && desk.puts.count == 1 && desk.returns.isEmpty && desk.notified.isEmpty)
    }

    @Test(arguments: again)
    func aSecondReportLeavesAResultThatIsIn(second: Report) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.finish("a", Box.result)
            desk.finish("a", second.reply, succeeded: second.succeeded)
            desk.look()
            #expect(desk.text == Box.result && desk.puts.count == 1, "behind: \(behind)")
            desk.comeBack()
            desk.emptyTheBox()
            for _ in 0..<3 { desk.look() }
            #expect(desk.text.isEmpty && desk.puts.count == 1 && desk.returns.isEmpty && desk.notified.isEmpty, "behind: \(behind)")
        }
    }

    @Test(arguments: again, [false, true])
    func aSecondReportDoesNotBringBackWhatTheUserHasSent(second: Report, looksBetween: Bool) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.finish("a", Box.result)
            if behind { desk.comeBack() }
            if looksBetween { desk.look() }
            desk.emptyTheBox()
            if looksBetween { desk.look() }
            desk.finish("a", second.reply, succeeded: second.succeeded)
            for _ in 0..<3 { desk.look() }
            desk.leave()
            desk.look()
            desk.comeBack()
            #expect(desk.text.isEmpty && desk.tries.count == 1 && desk.returns.isEmpty && desk.notified.isEmpty, "behind: \(behind)")
        }
    }
}
