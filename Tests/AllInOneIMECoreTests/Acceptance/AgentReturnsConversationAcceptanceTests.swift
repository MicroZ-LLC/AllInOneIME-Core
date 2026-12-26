import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsConversationAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    static let team = "T024BE7LD"
    static let thread = "C024BE91L-1766690000.000100"
    static let slack = "https://app.slack.com"
    static let chatBox = [AgentPane.Holder(classes: ["p-workspace__input", "p-workspace__input--message_pane"])]
    static let threadBox = [threadInput(thread), threadFooter]
    static let threadFooter = AgentPane.Holder(classes: ["p-threads_footer__input"])

    static func threadInput(_ id: String) -> AgentPane.Holder { AgentPane.Holder(id: "\(id)-thread-list-Thread_input") }

    static func pane(_ box: [AgentPane.Holder], at address: String?) -> AgentPane {
        AgentPane(holders: box + [AgentPane.Holder(classes: ["p-client"]), AgentPane.Holder(page: address.flatMap { URL(string: $0) })])
    }

    @Test(arguments: [team, "E024BE7LD"], ["C024BE91L", "D024BE91L", "G024BE91L"])
    func aChatIsToldByTheTeamAndTheChannelOfItsAddress(team: String, channel: String) {
        for more in ["", "/thread/\(Self.thread)"] {
            let told = Self.pane(Self.chatBox, at: "\(Self.slack)/client/\(team)/\(channel)\(more)")
            #expect(told == .chat(channel, in: team) && told != .unknown, "\(more)")
        }
    }

    @Test(arguments: ["C024BE91L/thread/\(thread)", "threads"])
    func aThreadIsToldByTheTeamOfItsAddressAndItsOwnNumber(page: String) {
        let told = Self.pane(Self.threadBox, at: "\(Self.slack)/client/\(Self.team)/\(page)")
        #expect(told == .thread(Self.thread, in: Self.team) && told != .unknown)
    }

    static let conversation = "client/T024BE7LD/C024BE91L"
    static let ofNoTeam: [String?] = [nil, "\(slack)/", "\(slack)/client", "https://chat.example.com/\(conversation)",
                                     "file:///\(conversation)", "https://app.slack.com.example.com/\(conversation)",
                                     "\(slack)/client/C024BE91L/C024BE91L", "\(slack)/client/t024be7ld/C024BE91L", "\(slack)/T024BE7LD/C024BE91L"]
    static let ofNoChannel: [String?] = ["", "/threads", "/later", "/T024BE7LD", "/c024be91l", "/X024BE91L", "/C024-BE91L", "/C024BE91L%20"]
        .map { "\(slack)/client/T024BE7LD\($0)" }

    @Test(arguments: ofNoTeam + ofNoChannel)
    func anAddressThatIsNotAConversationsTellsNoChat(address: String?) {
        #expect(Self.pane(Self.chatBox, at: address) == .unknown)
    }

    @Test(arguments: ofNoTeam)
    func anAddressWithoutATeamTellsNoThread(address: String?) {
        #expect(Self.pane(Self.threadBox, at: address) == .unknown)
    }

    static let malformed = ["", "C024BE91L", "C024BE91L-", "-1766690000.000100", "C024BE91L-undefined", "C024BE91L-NaN", "threads-1766690000.000100"]

    @Test(arguments: malformed)
    func aMalformedThreadNumberTellsNothing(id: String) {
        #expect(AgentPane.thread(id, in: Self.team) == .unknown)
        #expect(Self.pane([Self.threadInput(id), Self.threadFooter], at: "\(Self.slack)/client/\(Self.team)/threads") == .unknown)
    }

    static let neitherOrBoth: [[AgentPane.Holder]] = [[], chatBox + threadBox, [threadInput(thread)], [threadFooter]]

    @Test(arguments: neitherOrBoth)
    func aBoxThatIsNeitherOrBothIsUnknown(box: [AgentPane.Holder]) {
        for page in ["C024BE91L", "threads"] { #expect(Self.pane(box, at: "\(Self.slack)/client/\(Self.team)/\(page)") == .unknown) }
    }

    static let known: [AgentPane] = [.chat("D024BE91L", in: team), .chat("D024BE92M", in: team), .chat("D024BE91L", in: "T024BE8MF"),
                                     .chat("C024BE91L", in: team), .thread(thread, in: team), .thread(thread, in: "T024BE8MF"),
                                     .thread("C024BE91L-1766690000.000200", in: team), .thread("C024BE92M-1766690000.000100", in: team)]
    static let neverKnown: [AgentPane] = [.unknown, .chat("", in: team), .chat("D024BE91L", in: ""), .chat("threads", in: team),
                                          .thread(thread, in: "")]

    @Test(arguments: known + neverKnown)
    func onlyTheConversationItWasAskedInGetsTheResult(asked: AgentPane) throws {
        for now in Self.known + Self.neverKnown {
            var returns = AgentReturns()
            returns.began("a", at: try #require(AgentPlace(app: Desk.slack, place: Desk.ann.place, pane: asked)), now: Desk.start)
            let field = AgentField(app: Desk.slack, place: Desk.ann.place, pane: now, text: "\n", inFront: true)
            let early = returns.draft(for: field)
            let isKept = returns.ended("a", reply: Box.result, succeeded: true)
            let draft = returns.draft(for: field)
            #expect(early == nil, "nothing goes in before the task is done")
            #expect(isKept == Self.known.contains(asked))
            #expect((draft?.text == Box.result) == (isKept && asked == now), "\(now)")
        }
    }

    @Test(arguments: Desk.titles)
    func whatTheTitleSaysMakesNoOtherConversation(title: String) throws {
        for (asked, now) in [(Desk.titles[0], title), (title, Desk.titles[0])] {
            for behind in [false, true] {
                let desk = Desk()
                desk.title = asked
                try desk.ask("a")
                if behind { desk.leave() }
                desk.title = now
                desk.look()
                #expect(desk.finish("a", Box.result))
                #expect(desk.text == Box.result && desk.puts.count == 1, "asked with \(asked), now \(now), behind: \(behind)")
            }
        }
    }

    private func expectOnly(_ home: Desk.Chat, notThe away: Desk.Chat, titled title: String) throws {
        for behind in [false, true] {
            let desk = Desk()
            desk.open = home
            try desk.ask("a")
            (desk.open, desk.title) = (away, title)
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            desk.comeBack()
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "\(away), behind: \(behind)")
            desk.comeBack(to: home)
            #expect(desk.puts == [.init(text: Box.result, chat: home, before: "")], "\(away), behind: \(behind)")
        }
    }

    @Test(arguments: Desk.others, Desk.titles)
    func anotherNumberOrLabelIsAnotherConversationWhateverTheTitleSays(other: Desk.Chat, title: String) throws {
        try expectOnly(Desk.ann, notThe: other, titled: title)
        try expectOnly(other, notThe: Desk.ann, titled: title)
    }

    @Test func theSameNamesDoNotMakeTheSameConversation() throws {
        for (one, other) in [(Desk.ann, Desk.secondAnn), (Desk.ann, Desk.annElsewhere), (Desk.plansThread, Desk.secondThread)] {
            #expect(one.place == other.place && one.pane != other.pane, "only the number tells them apart")
            try expectOnly(one, notThe: other, titled: Desk.titles[0])
        }
    }

    @Test func anAddressAheadOfTheBoxLetsNothingIn() throws {
        for (shown, ahead) in [(Desk.plans, Desk.ann), (Desk.ann, Desk.plans)] {
            for behind in [false, true] {
                let desk = Desk()
                try desk.ask("a")
                desk.open = Desk.plans
                desk.look()
                try desk.ask("b")
                (desk.open, desk.addressAlreadyAt) = (shown, ahead)
                desk.look()
                if behind { desk.leave() }
                for id in ["a", "b"] { #expect(desk.finish(id, "Result of \(id).")) }
                desk.comeBack()
                #expect(desk.tries.isEmpty && desk.returns.ids == ["a", "b"], "\(shown.label) at \(ahead.address), behind: \(behind)")
                desk.addressAlreadyAt = nil
                for chat in [Desk.ann, Desk.plans] { desk.comeBack(to: chat) }
                #expect(desk.puts == [.init(text: "Result of a.", chat: Desk.ann, before: ""),
                                      .init(text: "Result of b.", chat: Desk.plans, before: "")])
            }
        }
    }

    @Test(arguments: Desk.Telling.untoldNumber)
    func aTaskAskedWhereTheNumberIsNotToldIsNotKept(telling: Desk.Telling) throws {
        for later in [telling, .everything] {
            for behind in [false, true] {
                let desk = Desk()
                desk.telling = telling
                try desk.ask("a")
                if behind { desk.leave() }
                desk.telling = later
                desk.look()
                #expect(!desk.finish("a", Box.result), "the usual notification tells it")
                desk.look()
                desk.comeBack()
                #expect(desk.tries.isEmpty && desk.returns.isEmpty && desk.notified.isEmpty, "\(later), behind: \(behind)")
            }
        }
    }

    @Test(arguments: Desk.Telling.untold)
    func aLookThatDoesNotTellTheBoxPutsNothingUntilOneDoes(telling: Desk.Telling) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.telling = telling
            #expect(desk.finish("a", Box.result))
            for _ in 0..<3 { desk.look() }
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "behind: \(behind)")
            desk.telling = .everything
            desk.look()
            #expect(desk.text == Box.result && desk.puts.count == 1 && desk.notified.isEmpty, "behind: \(behind)")
        }
    }

    @Test(arguments: Desk.Telling.untold)
    func aResultSentWhileTheBoxIsNotToldDoesNotComeBack(telling: Desk.Telling) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            #expect(desk.text == Box.result)
            desk.telling = telling
            desk.comeBack()
            desk.emptyTheBox()
            desk.look()
            desk.telling = .everything
            for _ in 0..<3 { desk.look() }
            desk.leave()
            desk.look()
            desk.comeBack()
            #expect(desk.text.isEmpty && desk.tries.count == 1 && desk.returns.isEmpty && desk.notified.isEmpty, "behind: \(behind)")
        }
    }

    @Test(arguments: Desk.Telling.untold)
    func aResultThatNeverShowedIsPutAgainOnlyWhereTheBoxIsTold(telling: Desk.Telling) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.writing = .loses
            #expect(desk.finish("a", Box.result))
            (desk.writing, desk.telling) = (.takes, telling)
            desk.comeBack()
            for _ in 0..<3 { desk.look() }
            #expect(desk.tries.count == 1 && desk.text.isEmpty && desk.returns.ids == ["a"] && desk.notified.isEmpty, "behind: \(behind)")
            desk.telling = .everything
            desk.look()
            #expect(desk.text == Box.result && desk.tries.count == 2, "behind: \(behind)")
        }
    }

    @Test(arguments: [Desk.titles[0], Desk.titles[3]])
    func aResultThatWaitsStaysOutOfABoxThatHoldsAnother(title: String) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.now += 3_600
        desk.title = title
        try desk.ask("b")
        desk.leave(told: "\n")
        desk.finish("a", "Result of a.")
        #expect(desk.text == "Result of a.")
        desk.returns.expire(now: Desk.start + AgentReturnsEndingsAcceptanceTests.day + 60)
        #expect(desk.returns.ids == ["b"], "a day after the first was asked")
        #expect(desk.finish("b", "Result of b."))
        desk.look()
        #expect(desk.text == "Result of a." && desk.overwritten.isEmpty, "the box still tells what it held before the first")
        desk.comeBack()
        desk.emptyTheBox()
        desk.look()
        #expect(desk.puts.map(\.text) == ["Result of a.", "Result of b."] && desk.overwritten.isEmpty)
    }
}

struct AgentReturnsFoundLaterAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    private func begun() throws -> Desk {
        let desk = Desk()
        desk.begins("a", at: try desk.asks("a"))
        return desk
    }

    @Test func aBoxFoundAfterTheTaskHasStartedGetsTheResult() throws {
        for behind in [false, true] {
            let desk = try begun()
            if behind { desk.leave() }
            desk.finds("a")
            #expect(desk.finish("a", Box.result), "behind: \(behind)")
            desk.comeBack()
            #expect(desk.puts == [.init(text: Box.result, chat: Desk.ann, before: "")] && desk.notified.isEmpty, "behind: \(behind)")
        }
    }

    @Test func wordsWrittenBeforeTheBoxIsFoundAreNeverTouched() throws {
        let desk = try begun()
        desk.type(Box.own)
        desk.leave(told: "")
        desk.finds("a")
        #expect(desk.finish("a", Box.result))
        desk.look()
        #expect(desk.text == Box.own && desk.tries.isEmpty)
        desk.comeBack()
        #expect(desk.text == Box.own && desk.tries.isEmpty)
        desk.emptyTheBox()
        desk.look()
        #expect(desk.text == Box.result && desk.puts.count == 1)
    }

    @Test(arguments: Desk.Telling.untoldNumber)
    func aBoxFoundWithoutItsNumberIsNotKept(telling: Desk.Telling) throws {
        let desk = try begun()
        desk.telling = telling
        desk.finds("a")
        #expect(!desk.finish("a", Box.result), "the usual notification tells it")
        desk.telling = .everything
        desk.comeBack()
        #expect(desk.tries.isEmpty && desk.returns.isEmpty)
    }

    @Test func aBoxFoundOnlyAfterTheTaskIsOverGetsNothing() throws {
        let desk = try begun()
        #expect(!desk.finish("a", Box.result), "the usual notification tells it")
        desk.finds("a")
        desk.comeBack()
        #expect(desk.tries.isEmpty && desk.returns.isEmpty && desk.notified.isEmpty)
    }

    @Test func everyTaskGetsItsOwnBoxWhicheverIsFoundFirst() throws {
        let desk = try begun()
        desk.open = Desk.secondAnn
        desk.begins("b", at: try desk.asks("b"))
        desk.finds("b")
        desk.open = Desk.ann
        desk.finds("a")
        for id in ["b", "a"] { #expect(desk.finish(id, "Result of \(id).")) }
        #expect(desk.puts == [.init(text: "Result of a.", chat: Desk.ann, before: "")])
        desk.comeBack(to: Desk.secondAnn)
        #expect(desk.puts.count == 2 && desk.text(in: Desk.secondAnn) == "Result of b.")
    }
}
