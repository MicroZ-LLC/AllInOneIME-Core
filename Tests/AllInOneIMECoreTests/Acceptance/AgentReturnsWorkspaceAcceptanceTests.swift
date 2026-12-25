import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsWorkspaceAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    static let workspaces = [("Acme - 3 new items", "Acme"), ("Acme - 1 new item", "Acme"), ("Acme - 3 个新项目", "Acme"),
                             ("Acme - 3 new items", "Acme - 4 new items"), ("Acme - 2025", "Acme - 2026"), ("Acme - East", "East"),
                             ("Acme", "Acme 2")]

    static func general(in workspace: String) -> FieldPlace {
        Desk.chat("general (Channel)", label: "Message #general", in: workspace)
    }

    @Test(arguments: Desk.unreadCounts, Desk.Naming.untold)
    func aTaskAskedWhereTheNameIsNotToldIsNotKept(unread: String, naming: Desk.Naming) throws {
        for (asked, now) in [("", unread), (unread, ""), (unread, unread)] {
            for later in [naming, .byName] {
                for behind in [false, true] {
                    let desk = Desk()
                    (desk.naming, desk.unread) = (naming, asked)
                    try desk.ask("a")
                    if behind { desk.leave() }
                    (desk.naming, desk.unread) = (later, now)
                    desk.look()
                    #expect(!desk.finish("a", Box.result), "the usual notification tells it")
                    desk.look()
                    desk.comeBack()
                    #expect(desk.tries.isEmpty && desk.returns.isEmpty, "asked with \(asked), now \(now), \(later), behind: \(behind)")
                }
            }
        }
    }

    @Test(arguments: Desk.unreadCounts, Desk.Naming.untold)
    func aLookThatDoesNotTellTheNamePutsNothingUntilOneDoes(unread: String, naming: Desk.Naming) throws {
        for (asked, now) in [("", unread), (unread, ""), (unread, unread)] {
            for behind in [false, true] {
                let desk = Desk()
                desk.unread = asked
                try desk.ask("a")
                if behind { desk.leave() }
                (desk.naming, desk.unread) = (naming, now)
                #expect(desk.finish("a", Box.result))
                for _ in 0..<3 { desk.look() }
                #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "asked with \(asked), behind: \(behind)")
                desk.naming = .byName
                desk.look()
                #expect(desk.text == Box.result && desk.puts.count == 1 && desk.notified.isEmpty, "now \(now), behind: \(behind)")
            }
        }
    }

    @Test(arguments: Desk.Naming.untold)
    func twoWorkspacesWithTheSameTitleAreNeverTakenForOne(naming: Desk.Naming) throws {
        let (home, away) = (Self.general(in: "Acme - 3 new items"), Self.general(in: "Acme"))
        for behind in [false, true] {
            let desk = Desk()
            desk.open = home
            try desk.ask("a")
            (desk.open, desk.unread, desk.naming) = (away, " - 3 new items", naming)
            #expect(desk.seen.place == home, "Slack tells one and the same title")
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            desk.comeBack()
            desk.naming = .byName
            desk.look()
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "behind: \(behind)")
            desk.unread = ""
            desk.comeBack(to: home)
            #expect(desk.puts == [.init(text: Box.result, chat: home, before: "")])
        }
    }

    @Test(arguments: Desk.Naming.untold)
    func aResultSentWhileTheNameIsNotToldDoesNotComeBack(naming: Desk.Naming) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            #expect(desk.text == Box.result)
            desk.naming = naming
            desk.comeBack()
            desk.emptyTheBox()
            desk.look()
            desk.naming = .byName
            for _ in 0..<3 { desk.look() }
            desk.leave()
            desk.look()
            desk.comeBack()
            #expect(desk.text.isEmpty && desk.tries.count == 1 && desk.returns.isEmpty && desk.notified.isEmpty, "behind: \(behind)")
        }
    }

    @Test(arguments: Desk.Naming.untold)
    func aResultThatNeverShowedIsPutAgainOnlyWhereTheNameIsTold(naming: Desk.Naming) throws {
        for behind in [false, true] {
            let desk = try Box.asked()
            if behind { desk.leave() }
            desk.writing = .loses
            #expect(desk.finish("a", Box.result))
            (desk.writing, desk.naming) = (.takes, naming)
            desk.comeBack()
            for _ in 0..<3 { desk.look() }
            #expect(desk.tries.count == 1 && desk.text.isEmpty && desk.returns.ids == ["a"] && desk.notified.isEmpty, "behind: \(behind)")
            desk.naming = .byName
            desk.look()
            #expect(desk.text == Box.result && desk.tries.count == 2, "behind: \(behind)")
        }
    }

    static let known: [AgentPane] = [.chat(in: "Acme"), .chat(in: "Globex"), .chat(in: "Acme - 3 new items"), .thread("C1-1.1", in: "Acme"),
                                     .thread("C1-1.2", in: "Acme"), .thread("C1-1.1", in: "Globex")]
    static let neverKnown: [AgentPane] = [.unknown, .chat(in: ""), .thread("C1-1.1", in: "")]

    @Test(arguments: known + neverKnown)
    func onlyTheBoxItWasAskedInGetsTheResult(asked: AgentPane) throws {
        for now in Self.known + Self.neverKnown {
            var returns = AgentReturns()
            returns.began("a", at: try #require(AgentPlace(app: Desk.slack, place: Desk.ann, pane: asked)), now: Desk.start)
            let field = AgentField(app: Desk.slack, place: Desk.ann, pane: now, text: "\n", inFront: true)
            let early = returns.draft(for: field)
            let isKept = returns.ended("a", reply: Box.result, succeeded: true)
            let draft = returns.draft(for: field)
            #expect(early == nil, "nothing goes in before the task is done")
            #expect(isKept == Self.known.contains(asked))
            #expect((draft?.text == Box.result) == (isKept && asked == now), "\(now)")
        }
    }

    static let wrapper = "p-client_workspace_wrapper"
    static let namesNothing: [AgentPane.Holder?] = [nil, .init(label: "Acme"), .init(classes: ["p-client_workspace"], label: "Acme"),
                                                    .init(classes: [wrapper]), .init(classes: [wrapper], label: "")]
    static let namesABlank: [AgentPane.Holder?] = [.init(classes: [wrapper], label: " "), .init(classes: [wrapper], label: "\n"),
                                                   .init(classes: [wrapper], label: "\u{FEFF}")]

    @Test(arguments: namesNothing + namesABlank)
    func aBoxWhoseWorkspaceIsNotToldIsUnknown(holder: AgentPane.Holder?) {
        let chat = AgentPane.Holder(classes: ["p-workspace__input--message_pane"])
        let thread = AgentPane.Holder(id: "C1-1.1-thread-list-Thread_input", classes: ["p-threads_footer__input"])
        for box in [chat, thread] { #expect(AgentPane(holders: [box, holder].compactMap { $0 }) == .unknown) }
        let acme = AgentPane.Holder(classes: ["p-client_workspace", Self.wrapper], label: "Acme")
        #expect(AgentPane(holders: [chat, acme]) == .chat(in: "Acme") && AgentPane(holders: [thread, acme]) == .thread("C1-1.1", in: "Acme"))
    }

    @Test(arguments: Desk.marks)
    func aMarkInFrontOfTheTitleIsNeverAnotherConversation(mark: String) throws {
        for (asked, now) in [("", mark), (mark, "")] {
            let desk = Desk()
            desk.mark = asked
            try desk.ask("a")
            desk.mark = now
            desk.finish("a", Box.result)
            #expect(desk.text == Box.result, "asked with \(asked.debugDescription)")
        }
    }

    @Test(arguments: workspaces)
    func aWorkspaceIsNotTheOneWithNearlyItsName(one: String, other: String) throws {
        for (home, away) in [(one, other), (other, one)] {
            for (asked, now) in [("", ""), ("", " - 3 new items"), (" - 3 new items", ""), (" - 1 new item", " - 4 new items")] {
                for naming in Desk.Naming.allCases {
                    try expectOnlyItsOwnWorkspace(gets: home, askedWith: asked, notThe: away, with: now, told: naming)
                }
            }
        }
    }

    private func expectOnlyItsOwnWorkspace(gets home: String, askedWith asked: String, notThe away: String, with now: String,
                                           told naming: Desk.Naming) throws {
        for behind in [false, true] {
            let what: Comment = "asked in \(home)\(asked), now in \(away)\(now), \(naming), behind: \(behind)"
            let desk = Desk()
            desk.open = Self.general(in: home)
            desk.unread = asked
            try desk.ask("a")
            desk.open = Self.general(in: away)
            (desk.naming, desk.unread) = (naming, now)
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            desk.comeBack()
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a"), what)
            (desk.naming, desk.unread) = (.byName, asked)
            desk.comeBack(to: Self.general(in: home))
            #expect(desk.puts == [.init(text: Box.result, chat: Self.general(in: home), before: "")], what)
        }
    }

    @Test(arguments: ["Globex", "Acme - 3 new items", "Acme 2"])
    func aTitleThatStillNamesTheWorkspaceOfBeforeDoesNotLetItIn(away: String) throws {
        for behind in [false, true] {
            let desk = Desk()
            desk.open = Self.general(in: "Acme")
            try desk.ask("a")
            desk.titleOfBefore = desk.open?.window
            desk.open = Self.general(in: away)
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            desk.comeBack()
            #expect(desk.tries.isEmpty && desk.returns.ids == ["a"], "the workspace's own name says \(away), behind: \(behind)")
            desk.titleOfBefore = nil
            desk.comeBack(to: Self.general(in: "Acme"))
            #expect(desk.puts == [.init(text: Box.result, chat: Self.general(in: "Acme"), before: "")])
        }
    }

    @Test(arguments: Desk.others + [Desk.chat("Ann and Anna (DM)", label: "Message Ann")])
    func newMessagesDoNotMakeAnotherConversationTheSame(other: FieldPlace) throws {
        for (mark, unread) in [("", " - 3 new items"), ("* ", ""), ("! ", " - 1 new item")] {
            let desk = try Box.asked()
            desk.open = other
            (desk.mark, desk.unread) = (mark, unread)
            desk.look()
            #expect(desk.finish("a", Box.result))
            desk.leave()
            desk.look()
            desk.comeBack()
            #expect(desk.tries.isEmpty, "\(mark)\(other.window ?? "")\(unread)")
            desk.comeBack(to: Desk.ann)
            #expect(desk.text(in: Desk.ann) == Box.result && desk.text(in: other).isEmpty)
        }
    }

    @Test(arguments: [("general (Channel)", "Slack"), ("Acme", "Acme"), ("Slack", "Slack")])
    func aWorkspaceNamedAsTheChatOrTheAppIsToldToo(chat: String, workspace: String) throws {
        for (asked, now) in [("", " - 3 new items"), (" - 3 new items", ""), ("", "")] {
            let desk = Desk()
            desk.open = Desk.chat(chat, label: "Message \(chat)", in: workspace)
            desk.unread = asked
            try desk.ask("a")
            desk.unread = now
            desk.finish("a", Box.result)
            #expect(desk.text == Box.result, "asked with \(asked), now \(now)")
        }
    }

    @Test(arguments: ["", " - 2 new items"])
    func aResultThatWaitsStaysOutOfABoxThatHoldsAnother(unread: String) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.now += 3_600
        desk.unread = unread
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
