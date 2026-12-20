import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopeThreadAcceptanceTests {
    typealias Rig = PageScopeRig

    static let help = about("Helpword Formatting help: Markdown is supported.", 300)

    @Test func c16_aReplyFormsHelpTextDoesNotMakeTheFormTheThread() {
        let page = Rig.mailApp(conversation: { Rig.conversation($0, form: { Rig.replyForm($0, help: Self.help) }) })
        Rig.expectScoped(page, holds: [Rig.subject, "Helpword", Rig.draft] + (1...4).map(Rig.body), chip: .thread,
                         node: "conversation", "a reply form with 300 characters of help")
    }

    @Test func c16_aShortMailsReplyFormWithHelpIsNotTheScopeAlone() {
        let page = Rig.mailApp(conversation: {
            Rig.conversation($0, messages: { Rig.messages(1, $0, body: 60) }, form: { Rig.replyForm($0, help: Self.help) })
        })
        Rig.expectScoped(page, holds: [Rig.subject, "Message01", Rig.body(1), "Helpword", Rig.draft], chip: .thread,
                         node: "conversation", "a short mail with 300 characters of help in its form")
    }

    @Test func c16_textInTheBoxsOwnFormCountsTowardTheThread() {
        let help = about("Helpword Formatting help: Markdown is supported.", 120)
        let page = Rig.mailApp(conversation: {
            Rig.conversation($0, messages: { Rig.messages(1, $0, body: 60) }, form: { Rig.replyForm($0, help: help) })
        })
        Rig.expectScoped(page, holds: [Rig.subject, Rig.body(1), "Helpword", Rig.draft], chip: .thread,
                         node: "conversation", "a short mail with 120 characters of help in its form")
    }

    static func emptyCommentsPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 400),
            bottom = PageColumn(x: 0, y: 1400)
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Blog")]),
            .landmark("AXLandmarkNavigation", ["Home", "Archive", "About"].map { left.text("\(Rig.navigation) \($0)") }),
            .landmark("AXLandmarkMain", id: "main", [
                right.heading("Postword Comments (0)"),
                .landmark("AXLandmarkForm", label: "Leave a comment", [
                    right.text(about("Helpword Be kind and stay on topic.", 300)),
                    right.field("AXTextArea", "Comment", "", focused: true),
                    right.button("Post comment"),
                ]),
            ]),
            .landmark("AXLandmarkContentInfo", [bottom.text("\(Rig.footer) Example Blog")]),
        ])
    }

    @Test func c16_aCommentFormWithHelpAndNoPostsSendsItsMainNotThePage() {
        Rig.expectScoped(Self.emptyCommentsPage(), holds: ["Postword", "Helpword", "[field: Comment]"],
                         not: [Rig.banner, Rig.navigation, Rig.footer], chip: .thread, node: "main",
                         "a comment form with help, no posts")
    }

    static func quarterPage() -> PageNode {
        Rig.mailApp(conversation: { column in [.group([
            column.text(about("Otherword related conversations you may like", 500)),
            .group([
                column.text(about("Frameword 4 messages, 2 participants", 100)),
                .group(Rig.messages(4, column) + [.landmark("AXLandmarkRegion", label: "Reply", Rig.replyForm(column))]),
            ], id: "frame"),
        ])] })
    }

    @Test func c19_levelsAboveTheThreadGoWhileTheyAddAtMostAQuarter() {
        Rig.expectScoped(Self.quarterPage(), holds: ["Frameword", Rig.draft] + (1...4).map(Rig.body),
                         not: Rig.notTheThread + ["Otherword"], chip: .thread, node: "frame", "a frame of 100, then 500 more")
    }

    @Test func c19_aShortThreadKeepsItsSubjectHeading() {
        let page = Rig.mailApp(conversation: { column in [.group([
            column.heading("Subjectword Spring offsite venue, final shortlist and catering"),
            column.text("Dateword Nov 12, 2026, 9:14 AM"),
            .group(Rig.messages(1, column, body: 150) + [.landmark("AXLandmarkRegion", label: "Reply", Rig.replyForm(column))]),
        ], id: "subjectLevel")] })
        Rig.expectScoped(page, holds: ["Subjectword", "Dateword", Rig.body(1), Rig.draft], chip: .thread,
                         node: "subjectLevel", "a short thread under a subject and a date")
    }

    @Test func c19_aLevelAddingAListOfNamesIsNotTheThreads() {
        let page = Rig.mailApp(conversation: { column in [.group([
            column.heading(Rig.subject),
            column.text("Participantword: Ann Example, Bo Example, Cy Example, Di Example, Ed Example"),
            .group(Rig.messages(1, column, body: 150) + [.landmark("AXLandmarkRegion", label: "Reply", Rig.replyForm(column))],
                   id: "thread"),
        ])] })
        Rig.expectScoped(page, holds: [Rig.body(1), Rig.draft], not: Rig.notTheThread + ["Participantword", "Subjectword"],
                         chip: .thread, node: "thread", "a short thread under a heading and a list of names")
    }

    @Test func c19_aLevelWithAListBesideTheBranchIsNotAdded() {
        let page = Rig.mailApp(conversation: { column in [.group([
            column.heading(Rig.subject),
            column.list((1...5).map { "Tagword\(two($0))" }),
            .group(Rig.messages(4, column) + [.landmark("AXLandmarkRegion", label: "Reply", Rig.replyForm(column))],
                   id: "thread"),
        ])] })
        Rig.expectScoped(page, holds: (1...4).map(Rig.body) + [Rig.draft], not: Rig.notTheThread + ["Tagword", "Subjectword"],
                         chip: .thread, node: "thread", "a thread under a subject and five tags")
    }

    static func attachmentsInAFormPage() -> PageNode {
        Rig.mailApp(conversation: {
            Rig.conversation($0, formSubrole: "AXLandmarkForm", form: { column in
                Rig.replyForm(column, help: Self.help, box: { column in
                    .landmark("AXLandmarkRegion", label: "Compose", [
                        column.list((1...3).map { "Attachword\(two($0)) agenda.pdf" }), Rig.box(column),
                    ])
                })
            })
        })
    }

    @Test func b12_c16_aRegionWithAListInsideAFormLandmarkLeavesTheFormLandmarkTheForm() {
        Rig.expectScoped(Self.attachmentsInAFormPage(),
                         holds: [Rig.subject, "Helpword", "Attachword01", Rig.draft, about(Rig.body(4), 135)],
                         chip: .thread, node: "conversation", "attachments in a region inside a form landmark with help")
    }

    static let helpLinks = ["Formlinkword Formatting help", "Formlinkword Keyboard shortcuts", "Formlinkword Attach a file"]

    @Test func c14_aNavigationListInsideTheFormIsCutButNoBoundary() {
        let page = Rig.mailApp(conversation: {
            Rig.conversation($0, formSubrole: "AXLandmarkForm", form: { column in
                Rig.replyForm(column, before: { [$0.links(Self.helpLinks)] })
            })
        })
        Rig.expectScoped(page, holds: [Rig.subject, "Replyword", Rig.draft] + (1...4).map(Rig.body),
                         not: Rig.notTheThread + ["Formlinkword"], chip: .thread, node: "conversation",
                         "help links in the reply form")
    }

    static func panesAtTwoLevelsPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 1000)
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Workspace")]),
            .group([
                .group(Rig.messages(4, left)),
                .group([.landmark("AXLandmarkForm", label: "Reply", [left.links(Self.helpLinks), Rig.box(left)])]),
                .landmark("AXLandmarkComplementary", label: "Details", [right.text(about("Detailword members and files", 300))]),
            ], id: "level"),
        ])
    }

    @Test func d20_panesAreCutAtEveryLevel() {
        Rig.expectScoped(Self.panesAtTwoLevelsPage(), holds: (1...4).map(Rig.body) + [Rig.draft],
                         not: [Rig.banner, "Detailword", "Formlinkword"], chip: .thread, node: "level",
                         "a details pane beside the level, help links in the form")
    }

    @Test func c19_aSidebarThatIsNoLandmarkIsLeftOutByItsText() {
        let page = Rig.chatPage { column in
            .group((1...20).map { column.text(about("Listword\(two($0)) Cy Example: last message", 70)) })
        }
        Rig.expectScoped(page, holds: ["Chatword"] + (1...6).map { "Line\(two($0))" }, not: ["Listword"], chip: .thread,
                         node: "chat", "a chat with a sidebar that is no landmark")
    }

    @Test func c19_theClimbNeverTakesTheWebArea() {
        let top = PageColumn(x: 0, y: 50), column = PageColumn(x: 400)
        let page = Rig.web([
            top.text("Siteword Example Forum · Log in"),
            .group([
                column.heading(Rig.subject),
                .group(Rig.messages(4, column) + [.landmark("AXLandmarkRegion", label: "Reply", Rig.replyForm(column))]),
            ], id: "topic"),
        ])
        Rig.expectScoped(page, holds: [Rig.subject, Rig.draft] + (1...4).map(Rig.body), not: ["Siteword"], chip: .thread,
                         node: "topic", "a thread in a page of no panes")
    }

    static func roomPage(items count: Int, main: Bool) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 400)
        let topHeading = main ? [right.heading("Roomword #general")] : []
        let room = PageNode.landmark("AXLandmarkRegion", label: "Messages", id: "room", [
            right.list((1...count).map { about("Chatline\(two($0)) Bo:", 95) }),
            .group([right.field("AXTextArea", "Message #general", Rig.draft, focused: true)]),
        ])
        return Rig.web([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Chat")]),
            .landmark("AXLandmarkNavigation", (1...8).map { left.text(about("\(Rig.navigation)\(two($0)) channel", 30)) }),
        ] + (main ? [.landmark("AXLandmarkMain", id: "main", topHeading + [room])] : [room]))
    }

    @Test func b12_c16_aRegionAroundTheConversationSendsTheRegion() {
        Rig.expectScoped(Self.roomPage(items: 20, main: false), holds: ["Chatline19", "Chatline20", Rig.draft],
                         not: [Rig.banner, Rig.navigation], chip: .thread, node: "room",
                         "[banner, nav, region[list 2000, composer]]")
    }

    @Test func c19_aMainAroundTheRegionSendsTheMainWithItsHeading() {
        let page = Self.roomPage(items: 16, main: true)
        Rig.expectScoped(page, holds: ["Roomword", "Chatline01", "Chatline16", Rig.draft], not: [Rig.banner, Rig.navigation],
                         chip: .thread, node: "main", limits: [4000], "[banner, nav, main[heading, region[list, composer]]]")
        Rig.expectScoped(page, holds: ["Chatline16", Rig.draft], not: [Rig.banner, Rig.navigation], chip: .thread,
                         limits: [1500], "[banner, nav, main[heading, region[list, composer]]], on the device")
    }
}
