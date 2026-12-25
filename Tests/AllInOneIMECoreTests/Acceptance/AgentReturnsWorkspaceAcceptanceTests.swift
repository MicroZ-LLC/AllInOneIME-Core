import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsWorkspaceAcceptanceTests {
    typealias Desk = AgentReturnsDesk
    typealias Box = AgentReturnsBoxAcceptanceTests

    static let unnamed: [Desk.Naming] = [.blank, .notAtAll]
    static let unread = Desk.unreadCounts.filter { !$0.isEmpty }
    static let workspaces = [("Acme - 3 new items", "Acme"), ("Acme - 1 new item", "Acme"), ("Acme - 3 个新项目", "Acme"),
                             ("Acme - 3 new items", "Acme - 4 new items"), ("Acme - 2025", "Acme - 2026"), ("Acme - East", "East"),
                             ("Acme", "Acme 2")]

    static let namedOnce: [(Desk.Naming, Desk.Naming)] = [(.byName, .notAtAll), (.byName, .blank), (.notAtAll, .byName), (.blank, .byName)]

    static func general(in workspace: String) -> FieldPlace {
        Desk.chat("general (Channel)", label: "Message #general", in: workspace)
    }

    @Test(arguments: unread, unnamed)
    func anUnreadCountMayBeTheWorkspacesNameWhereSlackDoesNotTellIt(unread: String, naming: Desk.Naming) throws {
        for (asked, now) in [("", unread), (unread, "")] {
            for behind in [false, true] {
                let desk = Desk()
                (desk.naming, desk.unread) = (naming, asked)
                try desk.ask("a")
                if behind { desk.leave() }
                desk.unread = now
                desk.look()
                #expect(desk.finish("a", Box.result))
                desk.comeBack()
                #expect(desk.tries.isEmpty && !desk.returns.isPut("a") && desk.returns.ids == ["a"], "asked with \(asked), behind: \(behind)")
                desk.unread = asked
                desk.look()
                #expect(desk.text == Box.result && desk.puts.count == 1, "the title is again the one it was asked in")
            }
        }
    }

    @Test(arguments: Desk.marks, Desk.Naming.allCases)
    func aMarkInFrontOfTheTitleIsNeverAnotherConversation(mark: String, naming: Desk.Naming) throws {
        for (asked, now) in [("", mark), (mark, "")] {
            let desk = Desk()
            (desk.naming, desk.mark) = (naming, asked)
            try desk.ask("a")
            desk.mark = now
            desk.finish("a", Box.result)
            #expect(desk.text == Box.result, "asked with \(asked.debugDescription)")
        }
    }

    @Test(arguments: namedOnce)
    func aNameToldOnlyOnceDoesNotExplainAnUnreadCount(whenAsked: Desk.Naming, now: Desk.Naming) throws {
        for unread in Self.unread {
            for (asked, later) in [("", unread), (unread, "")] {
                let desk = Desk()
                (desk.naming, desk.unread) = (whenAsked, asked)
                try desk.ask("a")
                (desk.naming, desk.unread) = (now, later)
                #expect(desk.finish("a", Box.result))
                desk.leave()
                desk.look()
                desk.comeBack()
                #expect(desk.tries.isEmpty && desk.returns.ids == ["a"], "asked with \(asked), now \(later)")
            }
        }
    }

    @Test(arguments: workspaces)
    func aWorkspaceIsNotTheOneWithNearlyItsName(one: String, other: String) throws {
        for (home, away) in [(one, other), (other, one)] {
            for (asked, now) in [("", ""), ("", " - 3 new items"), (" - 3 new items", ""), (" - 1 new item", " - 4 new items")] {
                try expectOnlyItsOwnWorkspace(gets: home, askedWith: asked, notThe: away, with: now, naming: .byName)
            }
            for naming in Self.unnamed {
                try expectOnlyItsOwnWorkspace(gets: home, askedWith: "", notThe: away, with: "", naming: naming)
            }
        }
    }

    private func expectOnlyItsOwnWorkspace(gets home: String, askedWith asked: String, notThe away: String, with now: String,
                                           naming: Desk.Naming) throws {
        for behind in [false, true] {
            let what: Comment = "asked in \(home)\(asked), now in \(away)\(now), \(naming), behind: \(behind)"
            let desk = Desk()
            desk.open = Self.general(in: home)
            (desk.naming, desk.unread) = (naming, asked)
            try desk.ask("a")
            desk.open = Self.general(in: away)
            desk.unread = now
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Box.result))
            desk.comeBack()
            #expect(desk.tries.isEmpty && !desk.returns.isPut("a"), what)
            desk.unread = asked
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
