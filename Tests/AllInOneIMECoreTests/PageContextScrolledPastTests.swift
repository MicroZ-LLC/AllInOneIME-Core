import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct PageContextScrolledPastTests {
    typealias Past = ScrolledPastRig
    typealias Whole = GmailWholeRig
    typealias Gmail = GmailThreadRig

    static func besideForm(_ blocks: [PageNode]) -> PageNode {
        Past.framed(Gmail.chrome([Gmail.wrap(blocks + Gmail.replyForm(PageColumn(x: 400, y: 60)))]))
    }

    static func letter(_ column: PageColumn) -> PageNode {
        .group((1...12).map { column.text(about("Letterword\(two($0))", 180)) })
    }

    @Test(arguments: Past.StillShown.allCases, OffScreenNodes.allCases)
    func theWholeReadIsAskedForOnceAndOnlyUpToTheMessage(_ shown: Past.StillShown, _ nodes: OffScreenNodes) {
        let read = Past.read(Past.page([Past.longNotice], rowsShown: shown.rawValue), nodes)
        #expect(read.asked == [2], "\(read.asked)")
    }

    @Test(arguments: OffScreenNodes.allCases)
    func aFooterInsideTheEmailsLayoutTableGoesWithTheEmail(_ nodes: OffScreenNodes) {
        let away = PageColumn.pinned(x: 400), shown = PageColumn(x: 400, y: 44)
        let rows = Whole.paragraphs("Mailpara", 12, length: 180).map { TableMailRig.tableRow([$0], away) }
        let body = TableMailRig.wrap(rows + [TableMailRig.tableRow([Past.footer], shown)], role: "AXTable")
        let message = Gmail.wrap([Gmail.wrap([away.text("Senderword Example Bank")]), body])
        let read = Past.read(Self.besideForm([Gmail.wrap([message], role: "AXList")]), nodes)
        read.expectThread("\(nodes)")
        #expect(read.context.thread?.contains("Mailpara01 ") == true && read.context.thread?.contains(Past.footer) == true)
    }

    @Test(arguments: OffScreenNodes.allCases)
    func aColumnScrolledAwayBesideTheEmailLeavesThePane(_ nodes: OffScreenNodes) {
        let page = Self.besideForm([Self.letter(.pinned(x: 0)), Self.letter(.pinned(x: 400))])
        let read = Past.read(page, nodes)
        read.expectPane(holds: [Whole.boxLine], "\(nodes)")
        #expect(read.context.thread?.contains("Letterword") == false)
    }

    @Test(arguments: OffScreenNodes.allCases)
    func whatCannotBeTheThreadIsNotReadWhole(_ nodes: OffScreenNodes) {
        for block in [Self.letter(.pinned(x: 0)), Self.letter(.below(x: 400))] {
            #expect(Past.read(Self.besideForm([block]), nodes).asked.isEmpty)
        }
    }
}
