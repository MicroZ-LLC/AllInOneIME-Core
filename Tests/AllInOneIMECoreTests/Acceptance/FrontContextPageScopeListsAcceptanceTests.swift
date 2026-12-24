import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopeListsAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Suite = FrontContextPageScopeListsAcceptanceTests

    @Test func c18_aNewChatBesideAListOfChatTitlesSendsItsPane() {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        let page = Rig.web([.group([
            left.list((1...8).map { "Titleword\(two($0)) Ann" }),
            .group([right.heading("Chatword New chat"), .group([right.field("AXTextArea", "Message", "", focused: true)])],
                   id: "pane"),
        ])])
        Rig.expectScoped(page, holds: ["Chatword", "[field: Message]"], not: ["Titleword"], chip: .pane, node: "pane",
                         "a new chat beside an AXList of 8 chat titles")
    }

    static func bareChat(_ column: PageColumn = PageColumn(x: 500), list: (PageColumn) -> PageNode) -> PageNode {
        Rig.web([.group([
            list(PageColumn(x: 0)),
            .group([.group([column.field("AXTextArea", "Message", "Hello", focused: true)])], id: "pane"),
        ])])
    }

    static let navigationLists: [PageScopeCase] = [
        PageScopeCase("B9: an AXList of links") { Suite.bareChat { Rig.chatLinks($0) } },
        PageScopeCase("B9: an AXList of two links") { Suite.bareChat { $0.links(["Otherchat01 Inbox", "Otherchat02 Sent"]) } },
        PageScopeCase("B9: an AXOutline of folders, in a wrapper") { Suite.bareChat { Rig.chatOutline($0) } },
        PageScopeCase("B9: an AXList of links under a heading of its own (at most 40 characters)") {
            Suite.bareChat { column in .group([column.heading("Otherchat Recent chats"), Rig.chatLinks(column)]) }
        },
        PageScopeCase("B8, B9: an AXList of mails, each its subject's link and a time") {
            Suite.bareChat { column in
                PageNode(role: "AXList", children: (1...10).map { number in
                    .group([column.link(about("Otherchat\(two(number)) Re: venue shortlist", 50)), column.text("10:\(two(number))")])
                })
            }
        },
        PageScopeCase("B7, B9: plain rows of links, no list role") {
            Suite.bareChat { column in .group((1...8).map { .group([column.link("Otherchat\(two($0)) Projects")]) }) }
        },
    ]

    @Test(arguments: navigationLists)
    func b9_c14c_aBareComposerBesideANavigationListSendsItsPane(_ item: PageScopeCase) {
        let page = item.page()
        Rig.expectScoped(page, holds: ["[field: Message] Hello"], not: ["Otherchat"], chip: .pane, node: "pane", item.name)
        for limit in Rig.limits {
            let sent = Rig.front(page).text(limit: limit)
            #expect(sent == Rig.head() + "★ [field: Message] Hello   ← you are here", "\(item.name), \(limit): \(sent)")
        }
    }

    @Test(arguments: [false, true])
    func a3_theSamePageWithTheBoxOutOfViewSendsNothing(pinned: Bool) {
        let column = pinned ? PageColumn.pinned(x: 500) : PageColumn.above(x: 500)
        let page = Self.bareChat(column) { Rig.chatLinks($0) }
        Rig.expectNothing(page, not: [Rig.otherChat], pinned ? "the box pinned" : "the box scrolled away")
    }

    static func shortMailBesideRows(_ row: (PageColumn, Int) -> PageNode) -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        return Rig.web([.group([
            .group((1...8).map { .group([row(left, $0)]) }),
            .group([
                right.text("Message01 from Bo Example"),
                right.text(about(Rig.body(1), 95)),
                .group([right.field("AXTextArea", "Reply", Rig.draft, focused: true)]),
            ], id: "mail"),
        ])])
    }

    @Test func b7_b9_c14c_aShortMailBesideRowsOfLinksSendsItsPane() {
        let page = Self.shortMailBesideRows { $0.link("Folderword\(two($1)) Projects") }
        Rig.expectScoped(page, holds: ["Message01", Rig.body(1), Rig.draft], not: ["Folderword"], chip: .pane, node: "mail",
                         "a short mail beside rows of links")
    }

    struct ChatCase: Sendable, CustomTestStringConvertible {
        var name: String
        var holds: [String]
        var page: @Sendable () -> PageNode
        var testDescription: String { name }
    }

    static func plainMessage(_ column: PageColumn, _ number: Int) -> PageNode {
        .group([column.text(about("Shortmsg\(two(number)) Bo:", 50))])
    }

    static func composer(_ column: PageColumn) -> PageNode {
        .group([column.field("AXTextArea", "Message Bo", Rig.draft, focused: true)])
    }

    static func shortMessagesChat(others: ((PageColumn) -> PageNode)? = nil,
                                  item: (PageColumn, Int) -> PageNode = { Suite.plainMessage($0, $1) },
                                  composer: (PageColumn) -> PageNode = { Suite.composer($0) }) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 500)
        let chat = PageNode.group([PageNode(role: "AXList", children: (1...6).map { item(right, $0) }), composer(right)],
                                  id: "chat")
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Chat")]),
            others.map { .group([$0(left), chat]) } ?? chat,
        ])
    }

    static let messages = (1...6).map { "Shortmsg\(two($0))" }

    static let chats: [ChatCase] = [
        ChatCase(name: "the composer right after the messages", holds: messages + [Rig.draft]) {
            Suite.shortMessagesChat()
        },
        ChatCase(name: "the composer deep in wrappers", holds: messages + [Rig.draft]) {
            Suite.shortMessagesChat(composer: { .group([.group([.group([Suite.composer($0)])])]) })
        },
        ChatCase(name: "a toolbar's buttons and a hint after the box", holds: messages + [Rig.draft, "Hintword"]) {
            Suite.shortMessagesChat(composer: { column in
                .group([Suite.composer(column),
                        PageNode(role: "AXToolbar", children: ["Bold", "Italic", "Link", "Emoji", "Attach"].map { column.button($0) }),
                        column.text("Hintword Enter to send, Shift+Enter for a new line")])
            })
        },
        ChatCase(name: "B8: each message an author button and a time link beside its text (no link item)",
                 holds: messages + [Rig.draft, "9:06"]) {
            Suite.shortMessagesChat(item: { column, number in
                .group([column.button("Bo Example"), column.link("9:\(two(number))"), Suite.plainMessage(column, number)])
            })
        },
        ChatCase(name: "C19: beside an AXList of 12 other chats of 60 characters", holds: messages + [Rig.draft]) {
            Suite.shortMessagesChat(others: { $0.list((1...12).map { about("Otherchat\(two($0)) Cy:", 60) }) })
        },
        ChatCase(name: "C19: beside an AXList of 5 other chats of 11 characters", holds: messages + [Rig.draft]) {
            Suite.shortMessagesChat(others: { $0.list((1...5).map { "Otherchat\(two($0))" }) })
        },
    ]

    @Test(arguments: chats)
    func c17_aChatWhoseMessagesAreAListOfShortItemsKeepsThem(_ item: ChatCase) {
        Rig.expectScoped(item.page(), holds: item.holds, not: [Rig.banner, "Otherchat"], chip: .thread, node: "chat", item.name)
    }

    static func forumPage(help: Int) -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 400)
        return Rig.web([
            .landmark("AXLandmarkNavigation", ["Home", "Topics", "Members"].map { left.text("\(Rig.navigation) \($0)") }),
            .landmark("AXLandmarkMain", id: "main", [
                right.heading("Topicword Venue shortlist"),
                right.list((1...4).map { about("Post\(two($0)) Cy:", 150) }),
                .landmark("AXLandmarkForm", label: "Reply", [
                    right.text(about("Helpword Be kind; Markdown is supported.", help)),
                    right.field("AXTextArea", "Reply", Rig.draft, focused: true),
                    right.button("Post reply"),
                ]),
            ]),
        ])
    }

    @Test(arguments: [100, 300])
    func c16_aForumsMainGoesWithItsPostsAndForm(help: Int) {
        Rig.expectScoped(Self.forumPage(help: help), holds: ["Topicword", "Post01", "Post04", "Helpword", Rig.draft],
                         not: [Rig.navigation], chip: .thread, node: "main", "a forum, \(help) characters of help")
    }

    static func receiptPage() -> PageNode {
        Rig.mailApp(conversation: { column in
            Rig.conversation(column, messages: { column in [
                .group([column.text("Message01 from Shop Example"),
                        column.table((1...6).map { ["Receiptword\(two($0)) Lakeside deposit", "$1,200"] })]),
                .group([column.text("Message02 from Bo Example"), column.text("Shortword Paid, thanks!")]),
            ] }, form: { [Rig.box($0)] })
        })
    }

    @Test func b6_c16_aReceiptInAnEarlierMailIsTheThreads() {
        Rig.expectScoped(Self.receiptPage(), holds: [Rig.subject, "Receiptword01", "Receiptword06", "Shortword", Rig.draft],
                         chip: .thread, node: "conversation", "a receipt, a short message, a bare reply form")
    }

    static func commentsAfterPage() -> PageNode {
        let left = PageColumn(x: 400), right = PageColumn(x: 1100)
        return Rig.web([.group([
            .group([
                left.heading("Postword Choosing a venue"),
                left.text(about("Para01 We looked at three venues", 300)),
                .group([left.field("AXTextArea", "Add a comment", Rig.draft, focused: true)]),
                left.list((1...5).map { about("Comment\(two($0)) Di:", 80) }),
            ], id: "post"),
            .landmark("AXLandmarkComplementary", [right.text(about("\(Rig.sidebar) Related posts", 200))]),
        ])])
    }

    @Test func c16_commentsAfterTheBoxGoWithThePostNotTheSidebar() {
        Rig.expectScoped(Self.commentsAfterPage(), holds: ["Postword", "Para01", Rig.draft, "Comment01", "Comment05"],
                         not: [Rig.sidebar], chip: .thread, node: "post", "a post, the box, comments after it")
    }
}
