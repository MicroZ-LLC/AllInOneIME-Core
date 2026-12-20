import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopeBarsAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Suite = FrontContextPageScopeBarsAcceptanceTests

    static let chat = Rig.chatMessages(6) + [Rig.draft]
    static let notChat = [Rig.otherChat, Rig.banner]

    @Test(arguments: Rig.Bar.allCases)
    func b10_aFormattingBarBeforeTheBoxKeepsTheChatsThread(_ bar: Rig.Bar) {
        Rig.expectScoped(Rig.chatApp(before: { [Rig.bar(bar, $0)] }), holds: Self.chat + [Rig.chatMessage(6)],
                         not: Self.notChat, chip: .thread, node: "chat", "a chat, \(bar.rawValue) before the box")
    }

    @Test(arguments: Rig.Bar.allCases)
    func b10_b12_aFormattingBarInTheReplyFormKeepsTheMailsThread(_ bar: Rig.Bar) {
        let page = Rig.mailApp(conversation: {
            Rig.conversation($0, form: { Rig.replyForm($0, before: { [Rig.bar(bar, $0)] }) })
        })
        Rig.expectScoped(page, holds: [Rig.subject, "Replyword", Rig.draft] + (1...4).map(Rig.body), chip: .thread,
                         node: "conversation", "the mail, \(bar.rawValue) in its reply form")
    }

    @Test(arguments: Rig.Bar.allCases)
    func b10_aFormattingBarBesideTheComposerKeepsTheChatsThread(_ bar: Rig.Bar) {
        let page = Rig.chatApp(messages: { [Rig.chatList($0), Rig.bar(bar, $0)] })
        Rig.expectScoped(page, holds: Self.chat, not: Self.notChat, chip: .thread, node: "chat",
                         "a chat, \(bar.rawValue) after its messages")
    }

    @Test(arguments: Rig.Bar.allCases)
    func b10_c18_aShortChatWithAFormattingBarKeepsItsMessages(_ bar: Rig.Bar) {
        Rig.expectScoped(Rig.shortChatApp(before: { [Rig.bar(bar, $0)] }), holds: Rig.chatMessages(3) + [Rig.draft],
                         not: Self.notChat, chip: .pane, node: "chat", "a short chat, \(bar.rawValue) before the box")
    }

    @Test(arguments: Rig.Bar.allCases)
    func b10_c15_aBarOfButtonsBesideABareComposerIsNoPane(_ bar: Rig.Bar) {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        let page = Rig.web([.group([
            Rig.bar(bar, left),
            .group([.group([right.field("AXTextArea", "Message", "Hello", focused: true)])], id: "pane"),
        ])])
        Rig.expectAsBefore(page, first: ["Bold", "[field: Message] Hello"], "\(bar.rawValue) beside a bare composer")
    }

    @Test func b10_c15_rowsOfButtonsBesideAShortMailAreNoPane() {
        let page = FrontContextPageScopeListsAcceptanceTests.shortMailBesideRows { $0.button("Folderword\(two($1)) Projects") }
        Rig.expectAsBefore(page, first: ["Folderword01", "Message01"], "rows of buttons beside a short mail")
    }

    @Test(arguments: Rig.Line.allCases)
    func c17_aShortLineBeforeTheBoxKeepsTheChatsThread(_ line: Rig.Line) {
        Rig.expectScoped(Rig.chatApp(before: { Rig.line(line, $0) }), holds: Self.chat + [Rig.chatMessage(6)],
                         not: Self.notChat, chip: .thread, node: "chat", "a chat, \(line.rawValue) before the box")
    }

    @Test(arguments: Rig.Line.allCases)
    func c17_aShortLineBeforeTheBoxKeepsAChatOfRows(_ line: Rig.Line) {
        let page = Rig.chatApp(messages: { [Rig.chatRows($0)] }, before: { Rig.line(line, $0) })
        Rig.expectScoped(page, holds: Self.chat, not: Self.notChat, chip: .thread, node: "chat",
                         "a chat of rows, \(line.rawValue) before the box")
    }

    @Test(arguments: Rig.Line.allCases)
    func c17_c19_aShortLineBeforeTheBoxWithNoSidebarKeepsTheThread(_ line: Rig.Line) {
        Rig.expectScoped(Rig.chatApp(sidebar: nil, before: { Rig.line(line, $0) }), holds: Self.chat, not: [Rig.banner],
                         chip: .thread, node: "app", "a chat with no sidebar, \(line.rawValue) before the box")
    }

    @Test(arguments: Rig.Line.allCases)
    func c18_aShortLineBeforeTheBoxOfAShortChatKeepsItsMessages(_ line: Rig.Line) {
        Rig.expectScoped(Rig.shortChatApp(before: { Rig.line(line, $0) }), holds: Rig.chatMessages(3) + [Rig.draft],
                         not: Self.notChat, chip: .pane, node: "chat", "a short chat, \(line.rawValue) before the box")
    }

    static func newChat(after: Bool = false, form: Bool = false, list: (PageColumn) -> PageNode = { Suite.titles($0) },
                        branch: (PageColumn) -> [PageNode]) -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        let content = branch(right) + [.group([right.field("AXTextArea", "Message", "Hello", focused: true)])]
        let pane = PageNode.group(form ? [.landmark("AXLandmarkForm", label: "New chat", content)] : content, id: "pane")
        return Rig.web([.group(after ? [pane, list(left)] : [list(left), pane], id: "app")])
    }

    static func titles(_ column: PageColumn) -> PageNode { column.list((1...8).map { "Titleword\(two($0)) Ann" }) }

    static func titleRows(_ column: PageColumn, count: Int = 5, rest: Int = 0) -> PageNode {
        .group((1...count).map { PageNode(role: "AXRow", children: [column.text("Titleword\(two($0))")]) }
               + (rest > 0 ? [column.text(exactly("Titlenote", rest))] : []))
    }

    static func heading(_ column: PageColumn) -> [PageNode] { [column.heading("Chatword New chat")] }
    static let longLabel = "Chatword Start a conversation with Ann here"

    static let panes: [PageScopeCase] = [
        PageScopeCase("a heading, beside an AXList of titles") { Suite.newChat(branch: { Suite.heading($0) }) },
        PageScopeCase("more than 40 characters of text, beside an AXList of titles") {
            Suite.newChat { [$0.text(Suite.longLabel)] }
        },
        PageScopeCase("a heading, beside an AXList of titles in wrappers") {
            Suite.newChat(list: { .group([.group([Suite.titles($0)])]) }, branch: { Suite.heading($0) })
        },
        PageScopeCase("a heading, beside a run of 5 rows") { Suite.newChat(list: { Suite.titleRows($0) }, branch: { Suite.heading($0) }) },
        PageScopeCase("a heading, beside a run of 5 rows holding half the node's text") {
            Suite.newChat(list: { Suite.titleRows($0, rest: 55) }, branch: { Suite.heading($0) })
        },
        PageScopeCase("45 characters of text in two lines at two levels of the branch, beside an AXList of titles") {
            let left = PageColumn(x: 0), right = PageColumn(x: 500)
            return Rig.web([.group([Suite.titles(left), .group([
                right.text("Chatword To Ann Example"),
                .group([right.text("Chatword Say hi to Ann"),
                        .group([right.field("AXTextArea", "Message", "Hello", focused: true)])]),
            ], id: "pane")], id: "app")])
        },
    ]

    @Test(arguments: panes)
    func c18_aListBeforeABranchWithAHeadingMakesTheBranchThePane(_ item: PageScopeCase) {
        Rig.expectScoped(item.page(), holds: ["Chatword", "[field: Message] Hello"], not: ["Titleword", "Titlenote"],
                         chip: .pane, node: "pane", item.name)
    }

    static let notPanes: [PageScopeCase] = [
        PageScopeCase("a short label (\"To: Ann Example\"), beside an AXList of titles") {
            Suite.newChat { [$0.text("To: Ann Example")] }
        },
        PageScopeCase("a \"Replying to\" bar, beside an AXList of titles") { Suite.newChat { Rig.line(.replyingTo, $0) } },
        PageScopeCase("a 40-character label, beside an AXList of titles") {
            Suite.newChat { [$0.text(exactly("Chatword To Ann", 40))] }
        },
        PageScopeCase("nothing, beside an AXList of titles") { Suite.newChat { _ in [] } },
        PageScopeCase("a heading, the list after the branch") { Suite.newChat(after: true, branch: { Suite.heading($0) }) },
        PageScopeCase("more than 40 characters, all inside the box's own form landmark") {
            Suite.newChat(form: true) { [$0.text(Suite.longLabel)] }
        },
        PageScopeCase("a heading, beside a run of only 4 rows (no list)") {
            Suite.newChat(list: { Suite.titleRows($0, count: 4) }, branch: { Suite.heading($0) })
        },
        PageScopeCase("a heading, beside 5 rows holding less than half the node's text (no list)") {
            Suite.newChat(list: { Suite.titleRows($0, rest: 100) }, branch: { Suite.heading($0) })
        },
        PageScopeCase("a heading, beside 5 plain items, no links, rows or cells (no list)") {
            Suite.newChat(list: { column in .group((1...5).map { .group([column.text("Titleword\(two($0))")]) }) },
                          branch: { Suite.heading($0) })
        },
    ]

    @Test(arguments: notPanes)
    func c18_c15_noListBeforeABranchWithAHeadingLeavesThePageAsBefore(_ item: PageScopeCase) {
        Rig.expectAsBefore(item.page(), first: ["Titleword01", "[field: Message] Hello"], item.name)
    }
}
