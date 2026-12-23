import Foundation
import Testing
@testable import AllInOneIMECore

struct PageContextScrolledPastFailedReadAcceptanceTests {
    typealias Past = ScrolledPastRig

    enum FailedRead: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case nothing = "nothing came back", oneElement = "it stopped after one element",
             beforeTheBox = "it stopped just before the box", unfocused = "the box is no longer focused",
             wayOnly = "only the way to the box came back"
        var testDescription: String { rawValue }

        func result(_ node: PageNode) -> PageNode? {
            switch self {
            case .nothing: nil
            case .oneElement: WholeRead.cutShort(node, after: 1)
            case .beforeTheBox: WholeRead.elementsBeforeBox(node).flatMap { WholeRead.cutShort(node, after: $0) }
            case .unfocused: Self.unfocused(node)
            case .wayOnly: PageContextWholeReadReviewAcceptanceTests.wayOnly(node)
            }
        }

        private static func unfocused(_ node: PageNode) -> PageNode {
            var node = node
            node.focused = false
            node.children = node.children.map(unfocused)
            return node
        }
    }

    @Test(arguments: Past.emails, FailedRead.allCases)
    func aWholeReadThatFailsLeavesWhatIsInView(_ email: Past.Email, _ failed: FailedRead) {
        for shown in Past.StillShown.allCases {
            for nodes in OffScreenNodes.allCases {
                let what = "\(email.name), \(shown.testDescription), \(nodes), \(failed)", page = email.page(shown.rawValue)
                let full = WholeRead.reader(page)
                let read = Past.read(page, nodes) { full($0).flatMap(failed.result) }
                let inView = PageContext.make(page: nodes.firstRead(of: page), url: PageScopeRig.url, title: PageScopeRig.title,
                                              selection: nil, viewport: PageScopeRig.window)
                let last = email.mail.paragraphs.last == Past.footer ? Past.footer : TableMailRig.clipped[0]
                read.expectPane(holds: [GmailWholeRig.boxLine] + (shown == .footerOnly ? [last] : []), what)
                #expect(read.context.thread == inView.thread && read.context.threadBox == inView.threadBox, "\(what): changed")
                let invented = ["Mailpara", email.mail.head[0]].filter { (read.context.thread ?? "").contains($0) }
                #expect(invented.isEmpty, "\(what): \(invented) sent:\n\(read.context.thread ?? "")")
            }
        }
    }
}
