import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopeTablesAcceptanceTests {
    typealias Rig = PageScopeRig

    static func newChatBesideATable() -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        return Rig.web([.group([
            .group([.group([left.table((1...12).map { ["Listword\(two($0)) Cy Example", about("last message", 60)] })])]),
            .group([right.heading("Chatword Bo Example"),
                    .group([right.field("AXTextArea", "Message Bo Example", "", focused: true)])], id: "pane"),
        ])])
    }

    @Test func b6_aTableInWrappersBesideTheBoxIsAPane() {
        Rig.expectScoped(Self.newChatBesideATable(), holds: ["Chatword", "[field: Message Bo Example]"], not: ["Listword"],
                         chip: .pane, node: "pane", "a new chat beside a list table in wrappers")
    }

    @Test func b6_aTableInAMailsBodyIsTheMailsContent() {
        let thread: (PageColumn) -> [PageNode] = { column in [
            .group([
                column.text("Message01 from Ann Example"),
                .group([
                    column.text(about("\(Rig.body(1)) here are the venues we priced", 120)),
                    column.table([["Cellword Lakeside lodge", "4,200", "40 seats"], ["Cellword Hill farm", "3,100", "28 seats"],
                                  ["Cellword City loft", "5,000", "60 seats"]]),
                    column.text("Afterword let me know by Friday"),
                ]),
            ]),
            .group([column.text("Message02 from Bo Example"), column.text(about(Rig.body(2), 200))]),
        ] }
        let page = Rig.mailApp(conversation: { Rig.conversation($0, messages: thread) })
        Rig.expectScoped(page, holds: [Rig.subject, "Cellword Lakeside lodge", "Cellword City loft", "Afterword",
                                       Rig.body(1), Rig.body(2), Rig.draft],
                         chip: .thread, node: "conversation", "a mail whose body has a table")
    }

    static func mailsInTables(wrapped: Bool) -> PageNode {
        let thread: (PageColumn) -> [PageNode] = { column in
            (1...4).map { number in
                let body = column.table([[about(Rig.body(number), 120)], ["Signoff\(two(number)) Best regards"]])
                return .group([column.text("Message\(two(number)) from \(Rig.senders[number % Rig.senders.count])"),
                               wrapped ? .group([body]) : body])
            }
        }
        return Rig.mailApp(conversation: { Rig.conversation($0, messages: thread) })
    }

    @Test(arguments: [false, true])
    func b6_mailsLaidOutInTablesAreTheMessagesContent(wrapped: Bool) {
        Rig.expectScoped(Self.mailsInTables(wrapped: wrapped), holds: [Rig.subject, "Signoff01", "Signoff04", Rig.draft] + (1...4).map(Rig.body),
                         chip: .thread, node: "conversation",
                         wrapped ? "HTML mails, a table-only body" : "HTML mails, a sender line and a table")
    }

    static func forumInATable() -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 400)
        func row(_ children: [PageNode]) -> PageNode {
            PageNode(role: "AXRow", children: [PageNode(role: "AXCell", children: children)])
        }
        return Rig.web([.group([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Forum")]),
            .landmark("AXLandmarkNavigation", [left.text("\(Rig.navigation) Topics")]),
            .group([
                right.heading("Topicword Venue shortlist"),
                PageNode(role: "AXTable", children: (1...3).map { row([right.text(about("Post\(two($0)) Cy:", 190))]) }
                         + [row([right.text("Quickword reply"), right.field("AXTextArea", "Reply", Rig.draft, focused: true)])]),
            ], id: "topic"),
        ])])
    }

    @Test func b6_aTableOnTheWayToTheBoxIsNoPane() {
        Rig.expectScoped(Self.forumInATable(), holds: ["Topicword", "Post01", "Post03", "Quickword", Rig.draft],
                         not: [Rig.banner, Rig.navigation], chip: .thread, node: "topic", "a forum in a table")
    }

    static func listTableBesideAShortThread() -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        let rows = (1...20).map { ["Listword\(two($0)) Ann Example", about("Re: venue", 50), "Nov \($0)"] }
        return Rig.web([.group([
            left.table(rows),
            .group([
                right.heading(Rig.subject),
                .group([right.text("Message01 from Bo Example"), right.text(about(Rig.body(1), 60))]),
                .group([right.text("To: Ann Example"), right.text("Replyword, reply to all"), Rig.box(right)]),
            ], id: "mail"),
        ])])
    }

    @Test func b6_aListTableBesideAShortThreadNeverGoes() {
        Rig.expectScoped(Self.listTableBesideAShortThread(), holds: [Rig.subject, Rig.body(1), Rig.draft], not: ["Listword"],
                         chip: .pane, node: "mail", "a list table beside a short thread")
    }

    @Test func b6_aListTableAmongAShortThreadsPiecesNeverGoes() {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        let rows = (1...20).map { ["Listword\(two($0)) Ann Example", about("Re: venue", 50), "Nov \($0)"] }
        let page = Rig.web([.group([
            left.table(rows),
            right.heading(Rig.subject),
            right.text("Message01 from Bo Example"),
            right.text(about(Rig.body(1), 60)),
            .group([right.text("To: Ann Example"), right.text("Replyword, reply to all"), Rig.box(right)], id: "form"),
        ])])
        Rig.expectScoped(page, holds: ["Replyword", Rig.draft], not: ["Listword", "Subjectword", "Message01"], chip: .pane,
                         node: "form",
                         "a list table among a short thread")
    }
}
