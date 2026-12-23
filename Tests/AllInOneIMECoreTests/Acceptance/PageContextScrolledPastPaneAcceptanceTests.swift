import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

enum ScrolledPastPanes {
    typealias Rig = PageScopeRig

    static let unrelated = "Unrelatedword"

    struct Pane: Sendable, CustomTestStringConvertible {
        var name: String
        var holds: [String]
        var page: @Sendable () -> PageNode
        var testDescription: String { name }

        init(_ name: String, holds: [String], page: @escaping @Sendable () -> PageNode) {
            (self.name, self.holds, self.page) = (name, holds, page)
        }
    }

    static func paragraphs(_ column: PageColumn) -> [PageNode] {
        (1...12).map { column.text(about("\(unrelated)\(two($0)) Cy Example:", 180)) }
    }

    static func otherChats(_ column: PageColumn) -> PageNode {
        column.links((1...20).map { about("\(unrelated)\(two($0)) Earlier chat", 60) })
    }

    static func mailList(_ column: PageColumn) -> PageNode {
        column.table((1...20).map { ["\(unrelated)\(two($0)) Ann Example", about("Weekly update", 70), "Nov 3"] })
    }

    static func newMessage(_ column: PageColumn) -> [PageNode] {
        [column.heading("Ownword New message"), column.field("AXTextField", "To", "team@example.com"),
         column.field("AXTextField", "Subject", "Offsite"),
         column.field("AXTextArea", "Message Body", "Hi all,", focused: true), column.button("Send")]
    }

    static func shortChat(_ column: PageColumn) -> PageNode {
        .group([column.heading("Ownword Bo Example"),
                column.list(["Ownmsg01 Bo: lunch at noon?", "Ownmsg02 Bo: same place"]),
                .group([column.field("AXTextArea", "Message Bo Example", "Sure", focused: true)])])
    }

    static func app(_ children: [PageNode]) -> PageNode {
        let top = PageColumn(x: 0, y: 50)
        return Rig.web([.landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example")]), .group(children)])
    }

    static let all: [Pane] = [
        Pane("a compose dialog over an email scrolled away", holds: ["Dialogword", "Hi all,"]) {
            let front = PageColumn(x: 500, y: 300)
            return Rig.web([.group([.landmark("AXLandmarkMain", [.group(paragraphs(.pinned(x: 400)))])]),
                            .group([Rig.compose(front)])])
        },
        Pane("a new message under a mail list scrolled away", holds: ["Ownword", "Hi all,"]) {
            app([.landmark("AXLandmarkMain", [mailList(.pinned(x: 300)), .group(newMessage(PageColumn(x: 300)))])])
        },
        Pane("a new message beside an email scrolled away", holds: ["Ownword", "Hi all,"]) {
            app([.group(paragraphs(.pinned(x: 0))), .group(newMessage(PageColumn(x: 900)))])
        },
        Pane("a short chat beside a list of other chats scrolled away", holds: ["Ownmsg01", "Ownmsg02", "Sure"]) {
            app([otherChats(.pinned(x: 0)), shortChat(PageColumn(x: 500))])
        },
        Pane("a short chat beside a navigation scrolled away", holds: ["Ownmsg01", "Ownmsg02", "Sure"]) {
            app([.landmark("AXLandmarkNavigation", paragraphs(.pinned(x: 0))), shortChat(PageColumn(x: 500))])
        },
        Pane("a short chat beside another conversation scrolled away", holds: ["Ownmsg01", "Ownmsg02", "Sure"]) {
            app([.group(paragraphs(.pinned(x: 0))), shortChat(PageColumn(x: 500))])
        },
        Pane("a short chat before a sidebar scrolled away", holds: ["Ownmsg01", "Ownmsg02", "Sure"]) {
            app([shortChat(PageColumn(x: 500)), .group(paragraphs(.pinned(x: 1000)))])
        },
        Pane("a comment widget beside a document scrolled away", holds: ["Ownword", "Ownnote", "Agreed"]) {
            let side = PageColumn(x: 1100, y: 400)
            return app([.landmark("AXLandmarkMain", paragraphs(.above(x: 200))),
                        .landmark("AXLandmarkComplementary", [
                            side.heading("Ownword Comments"),
                            .group([side.text("Ownnote Di: is this date right?"),
                                    .group([side.field("AXTextArea", "Reply", "Agreed", focused: true)])]),
                        ])])
        },
        Pane("a comment box in a short post, the post before it scrolled away", holds: ["Ownpost", "Agreed"]) {
            let shown = PageColumn(x: 400), away = PageColumn.above(x: 400)
            return app([.landmark("AXLandmarkMain", [
                .group([away.heading("\(unrelated) Cy Example")] + paragraphs(away)),
                .group([shown.heading("Ownpost Di Example"), shown.text("Ownpost We moved to a new office today."),
                        .group([shown.field("AXTextArea", "Add a comment", "Agreed", focused: true)])]),
            ])])
        },
        Pane("a feedback drawer after a page scrolled away", holds: ["Ownword", "It is slow"]) {
            let low = PageColumn(x: 1100, y: 900)
            return app([.landmark("AXLandmarkMain", paragraphs(.above(x: 300))),
                        .group([low.heading("Ownword Report a problem"),
                                .group([low.field("AXTextArea", "Details", "It is slow", focused: true)])])])
        },
    ]

    static let offScreenPanes: [PageScopeCase] = ["AXLandmarkNavigation", "AXLandmarkBanner", "AXLandmarkSearch",
                                                  "AXLandmarkComplementary", "AXLandmarkContentInfo", "AXTabPanel",
                                                  "AXApplicationDialog"].map { subrole in
        PageScopeCase("a region of \(subrole)") { underRegion { .landmark(subrole, paragraphs($0)) } }
    } + [
        PageScopeCase("a complementary landmark in two wrappers") {
            underRegion { .group([.group([.landmark("AXLandmarkComplementary", paragraphs($0))])]) }
        },
        PageScopeCase("a navigation list of links") { underRegion { otherChats($0) } },
        PageScopeCase("an outline of links") {
            underRegion { column in
                PageNode(role: "AXOutline", children: (1...20).map {
                    PageNode(role: "AXRow", children: [column.link(about("\(unrelated)\(two($0)) Folder", 60))])
                })
            }
        },
        PageScopeCase("a table") { underRegion { mailList($0) } },
        PageScopeCase("a table in two wrappers") { underRegion { .group([.group([mailList($0)])]) } },
        PageScopeCase("a grid") {
            underRegion { $0.table((1...20).map { ["\(unrelated)\(two($0))", about("Weekly update", 70)] }, role: "AXGrid") }
        },
    ]

    static func underRegion(_ region: (PageColumn) -> PageNode) -> PageNode {
        app([.landmark("AXLandmarkMain", [.group([region(.pinned(x: 400))] + GmailThreadRig.replyForm(PageColumn(x: 400)))])])
    }
}

struct PageContextScrolledPastPaneAcceptanceTests {
    typealias Past = ScrolledPastRig
    typealias Panes = ScrolledPastPanes

    func expectOwnPane(_ page: PageNode, _ nodes: OffScreenNodes, holds: [String], _ what: String) {
        let page = Past.framed(page)
        for (answer, readWhole) in [("read whole", nil), ("not read whole", { _ in nil })] as [(String, ((Int) -> PageNode?)?)] {
            var read = Past.read(page, nodes, readWhole: readWhole)
            let what = "\(what), \(nodes), \(answer)"
            read.expectPane(holds: holds, what)
            if nodes == .withText { read.context.surrounding = nil }
            read.expectNothing(of: [Panes.unrelated], what)
        }
    }

    @Test(arguments: Panes.all, OffScreenNodes.allCases)
    func aShortPaneNeverTakesWhatIsScrolledAwayElsewhere(_ pane: Panes.Pane, _ nodes: OffScreenNodes) {
        expectOwnPane(pane.page(), nodes, holds: pane.holds, pane.name)
    }

    @Test(arguments: Panes.offScreenPanes, OffScreenNodes.allCases)
    func anOffScreenPaneMakesNoThread(_ shape: PageScopeCase, _ nodes: OffScreenNodes) {
        expectOwnPane(shape.page(), nodes, holds: [GmailWholeRig.boxLine], shape.name)
    }

    @Test(arguments: Panes.all.map(\.name), OffScreenNodes.allCases)
    func theUnrelatedTextIsOffScreenAndLong(_ name: String, _ nodes: OffScreenNodes) throws {
        let page = Past.framed(try #require(Panes.all.first { $0.name == name }).page())
        func texts(_ node: PageNode) -> [PageNode] { (node.value == nil ? [] : [node]) + node.children.flatMap(texts) }
        let unrelated = texts(page).filter { $0.value?.contains(Panes.unrelated) == true }
        #expect(unrelated.reduce(0) { $0 + ($1.value?.count ?? 0) } > 400 && unrelated.allSatisfy(OffScreenNodes.isAway))
        let left = texts(nodes.firstRead(of: page)).contains { $0.value?.contains(Panes.unrelated) == true }
        #expect(left == (nodes == .withText))
    }
}
