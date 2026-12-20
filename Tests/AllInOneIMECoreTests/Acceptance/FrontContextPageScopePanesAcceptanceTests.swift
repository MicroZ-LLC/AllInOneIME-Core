import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopePanesAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Suite = FrontContextPageScopePanesAcceptanceTests

    struct PaneCase: Sendable, CustomTestStringConvertible {
        var name: String
        var keeps: [String] = []
        var pane: @Sendable (PageColumn) -> PageNode
        var testDescription: String { name }
    }

    static func paneText(_ column: PageColumn) -> [PageNode] {
        (1...3).map { column.text(about("Paneword\(two($0))", 50)) }
    }

    static func paneRows(_ column: PageColumn, role: String = "AXTable") -> PageNode {
        column.table((1...6).map { ["Paneword\(two($0)) Ann", "Lakeside lodge", "4,200"] }, role: role)
    }

    static let panes: [PaneCase] = ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkSearch", "AXLandmarkComplementary",
                                    "AXLandmarkContentInfo", "AXLandmarkMain", "AXTabPanel", "AXApplicationDialog",
                                    "AXApplicationAlertDialog"].map { subrole in
        PaneCase(name: "B5: \(subrole)") { .landmark(subrole, label: "Details", Suite.paneText($0)) }
    } + [
        PaneCase(name: "B6: a table") { Suite.paneRows($0) },
        PaneCase(name: "B6: a grid") { Suite.paneRows($0, role: "AXGrid") },
        PaneCase(name: "B6: a table in wrappers") { .group([.group([Suite.paneRows($0)])]) },
        PaneCase(name: "B5: a complementary landmark wrapped twice") { column in
            .group([.group([.landmark("AXLandmarkComplementary", Suite.paneText(column))])])
        },
        PaneCase(name: "B5, D20: a wrapper holding a site name and a navigation", keeps: ["Wrapword Example Chat"]) { column in
            .group([column.text("Wrapword Example Chat"), .landmark("AXLandmarkNavigation", Suite.paneText(column))])
        },
        PaneCase(name: "B5, D20: a wrapper holding a heading and a complementary landmark",
                 keeps: ["Wrapword People in this chat"]) { column in
            .group([column.heading("Wrapword People in this chat"),
                    .landmark("AXLandmarkComplementary", Suite.paneText(column))])
        },
        PaneCase(name: "B5, D20: a wrapper holding a heading, a label and two landmarks",
                 keeps: ["Wrapword Shared with you", "Wrapword 12 files"]) { column in
            .group([column.heading("Wrapword Shared with you"), column.text("Wrapword 12 files"),
                    .landmark("AXLandmarkComplementary", Suite.paneText(column)),
                    .group([.landmark("AXLandmarkNavigation", [column.text("Paneword Files · Links")])])])
        },
    ]

    static func besideTheBox(_ pane: (PageColumn) -> PageNode) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 900)
        return Rig.web([.group([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Chat")]),
            .group([
                .group(Rig.messages(4, left)),
                .group([Rig.box(left)]),
                pane(right),
            ], id: "level"),
        ])])
    }

    @Test(arguments: panes)
    func b11_c14b_aPaneAfterTheBoxNeverGoesInAnyCommand(_ item: PaneCase) {
        Rig.expectScoped(Self.besideTheBox(item.pane), holds: (1...4).map(Rig.body) + [Rig.draft] + item.keeps,
                         not: ["Paneword", Rig.banner], chip: .thread, node: "level", "[messages, composer, \(item.name)]")
    }

    @Test(arguments: panes)
    func b11_c14b_aPaneBeforeTheMessagesNeverGoesInAnyCommand(_ item: PaneCase) {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 900)
        let page = Rig.web([.group([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Chat")]),
            .group([item.pane(right), .group(Rig.messages(4, left)), .group([Rig.box(left)])], id: "level"),
        ])])
        Rig.expectScoped(page, holds: (1...4).map(Rig.body) + [Rig.draft] + item.keeps, not: ["Paneword", Rig.banner],
                         chip: .thread, node: "level", "[\(item.name), messages, composer]")
    }

    @Test func c19_aShortNavigationBesideAChatIsLeftOut() {
        let page = Rig.chatPage { .landmark("AXLandmarkNavigation", [$0.text("\(Rig.navigation) Chats")]) }
        Rig.expectScoped(page, holds: ["Chatword"] + (1...6).map { "Line\(two($0))" }, not: [Rig.navigation],
                         chip: .thread, node: "chat", "a chat with a short navigation")
    }

    @Test func c14b_messagesBesideADetailsPaneGoWithTheComposerNotTheDetails() {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 900)
        let page = Rig.web([
            .landmark("AXLandmarkNavigation", [top.text("\(Rig.navigation) Channels")]),
            .group([
                .group((1...6).map { left.text(about("Chatline\(two($0)) Bo:", 95)) }),
                .group([left.field("AXTextArea", "Message #general", Rig.draft, focused: true)]),
                .landmark("AXLandmarkComplementary", label: "Details", [right.text(about("Detailword members and files", 300))]),
            ], id: "level"),
        ])
        Rig.expectScoped(page, holds: (1...6).map { "Chatline\(two($0))" } + [Rig.draft],
                         not: ["Detailword", Rig.navigation], chip: .thread, node: "level", "[messages, composer, Details]")
    }

    static func conversationLevelPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 1000)
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Workspace")]),
            .group([
                left.heading("Aboveword #venue-planning"),
                .group([
                    left.list((1...6).map { about("Chatline\(two($0)) Bo:", 160) }),
                    .group([left.field("AXTextArea", "Message #venue-planning", Rig.draft, focused: true)]),
                    .landmark("AXLandmarkComplementary", label: "Details",
                              [right.text(about("Detailword members and files", 300))]),
                ], id: "conversation"),
            ]),
        ])
    }

    @Test func c14b_theConversationLevelGoesWithoutItsDetailsOrAnythingAbove() {
        let page = Self.conversationLevelPage()
        Rig.expectScoped(page, holds: (1...6).map { "Chatline\(two($0))" } + [Rig.draft],
                         not: ["Detailword", "Aboveword", Rig.banner], chip: .thread, node: "conversation",
                         "a conversation level with a details pane")
        let prompt = Rig.context(page).prompt(request: "@agent summarize this")
        let surrounding = PageContextAcceptanceTests.tagBody("surrounding", in: prompt) ?? ""
        #expect(!surrounding.contains("Detailword") && !surrounding.contains("Aboveword"), "<surrounding>: \(surrounding)")
    }

    struct PaneOfItsOwn: Sendable, CustomTestStringConvertible {
        var name: String
        var holds: [String]
        var not: [String]
        var node: String
        var page: @Sendable () -> PageNode
        var testDescription: String { name }
    }

    static let ownPanes: [PaneOfItsOwn] = [
        PaneOfItsOwn(name: "a short mail beside a tab panel, a toolbar and the inbox's table",
                     holds: [Rig.subject, "Message01", Rig.body(1), "Replyword", Rig.draft], not: Rig.notTheThread,
                     node: "conversation") {
            Rig.shortMailPage()
        },
        PaneOfItsOwn(name: "a new chat beside a navigation", holds: ["Chatword", "[field: Message]"],
                     not: [Rig.navigation], node: "pane") {
            let left = PageColumn(x: 0), right = PageColumn(x: 500)
            return Rig.web([.group([
                .landmark("AXLandmarkNavigation", (1...8).map { left.text(about("\(Rig.navigation)\(two($0)) Earlier chat", 35)) }),
                .group([right.heading("Chatword New chat"), .group([right.field("AXTextArea", "Message", "", focused: true)])],
                       id: "pane"),
            ])])
        },
        PaneOfItsOwn(name: "a compose region beside a main holding only the inbox's table (C14a: main holds no text)",
                     holds: ["Composeword", "team@example.com", "Hi all,"], not: [Rig.banner, Rig.navigation, Rig.inbox],
                     node: "compose") {
            let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), middle = PageColumn(x: 200), right = PageColumn(x: 900)
            return Rig.web([
                .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Mail")]),
                .group([
                    .landmark("AXLandmarkNavigation", ["Inbox", "Sent"].map { left.text("\(Rig.navigation) \($0)") }),
                    .landmark("AXLandmarkMain", [middle.table((1...10).map { ["\(Rig.inbox)\(two($0)) Ann", "Weekly update"] })]),
                    .landmark("AXLandmarkRegion", label: "New message", id: "compose", [
                        right.text("Composeword New message"),
                        right.field("AXTextField", "To", "team@example.com"),
                        right.field("AXTextField", "Subject", "Offsite"),
                        right.field("AXTextArea", "Message Body", "Hi all,", focused: true),
                        right.button("Send"),
                    ]),
                ]),
            ])
        },
        PaneOfItsOwn(name: "a notes field beside the page's other panes", holds: ["Notesword", "[field: Notes]"],
                     not: [Rig.banner, Rig.navigation, Rig.sidebar], node: "notes") {
            let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), middle = PageColumn(x: 400), side = PageColumn(x: 1340)
            return Rig.web([.group([
                .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Workspace")]),
                .landmark("AXLandmarkNavigation", (1...8).map { left.text(about("\(Rig.navigation)\(two($0))", 35)) }),
                .group([middle.text("Notesword"), middle.field("AXTextArea", "Notes", "", focused: true)], id: "notes"),
                .landmark("AXLandmarkComplementary", [side.text(about("\(Rig.sidebar) Recent activity", 200))]),
            ])])
        },
    ]

    @Test(arguments: ownPanes)
    func c14c_littleBeforeTheBranchAtTheFirstPaneSendsTheBoxsOwnPane(_ item: PaneOfItsOwn) {
        Rig.expectScoped(item.page(), holds: item.holds, not: item.not, chip: .pane, node: item.node, item.name)
    }

    static func blogPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 400),
            bottom = PageColumn(x: 0, y: 1400)
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Blog")]),
            .landmark("AXLandmarkNavigation", ["Home", "Archive"].map { left.text("\(Rig.navigation) \($0)") }),
            right.heading("Postword Choosing a venue"),
            right.text(about("Para01 We looked at three venues", 300)),
            .landmark("AXLandmarkForm", label: "Leave a comment", id: "form", [
                right.text("Commentform Add a comment"),
                right.field("AXTextArea", "Comment", "", focused: true),
            ]),
            .landmark("AXLandmarkContentInfo", [bottom.text("\(Rig.footer) Example Blog")]),
        ], id: "page")
    }

    @Test func c14b_aPostStraightInThePageSendsThePageWithoutItsPanes() {
        Rig.expectScoped(Self.blogPage(), holds: ["Postword", "Para01", "Commentform", "[field: Comment]"],
                         not: [Rig.banner, Rig.navigation, Rig.footer], chip: .thread, node: "page",
                         "a post straight in the page")
    }

    static func htmlMailPage() -> PageNode {
        Rig.mailApp(conversation: { column in
            Rig.conversation(column, messages: { column in [
                .group([
                    column.text("Message01 from Ann Example"),
                    .landmark("AXLandmarkBanner", [column.text("Mailheadword Example Newsletter")]),
                    .landmark("AXLandmarkNavigation", [column.text("Mailnavword Shop · Blog · Events")]),
                    column.text(about(Rig.body(1), 300)),
                    .landmark("AXLandmarkContentInfo", [column.text("Mailfootword Unsubscribe · Privacy")]),
                ]),
                Rig.message(2, column),
            ] })
        })
    }

    @Test func b5_anHTMLMailsOwnLandmarksAreItsContent() {
        Rig.expectScoped(Self.htmlMailPage(),
                         holds: [Rig.subject, "Mailheadword", "Mailnavword", Rig.body(1), "Mailfootword", Rig.body(2), Rig.draft],
                         chip: .thread, node: "conversation", "an earlier mail with a header, navigation and footer")
    }
}
