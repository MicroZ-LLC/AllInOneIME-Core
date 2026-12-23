import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

enum OffScreenNodes: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case withText = "off-screen nodes with their text"
    case frameOnly = "off-screen nodes with only their frame"
    var testDescription: String { rawValue }

    func firstRead(of page: PageNode) -> PageNode {
        switch self {
        case .withText: page
        case .frameOnly: Self.frameOnly(page)
        }
    }

    private static func frameOnly(_ node: PageNode) -> PageNode {
        var node = node
        node.children = node.children.map { child in
            WholeRead.wayToBox(in: child) == nil && isAway(child) ? PageNode(role: "", frame: child.frame) : frameOnly(child)
        }
        return node
    }

    static func isAway(_ node: PageNode) -> Bool {
        node.frame.map { $0.height <= 1 || !$0.intersects(PageScopeRig.window) } ?? false
    }
}

struct ScrolledPastRead {
    var context: PageContext
    var asked: [Int]

    var everythingSent: [(name: String, text: String)] {
        let front = FrontContext(app: PageScopeRig.app, source: .page(context))
        return [("the thread", context.thread ?? ""), ("the layers", context.layers().joined(separator: "\n")),
                ("@agent", context.prompt(request: "@agent summarize this")),
                ("@reply", Prompt.replyMessage("<intent>agree</intent>", page: context))]
            + PageScopeRig.limits.map { ("the window in front at \($0)", front.text(limit: $0)) }
    }

    var chip: String { FrontContext(app: PageScopeRig.app, source: .page(context)).chip(PageScopeRig.english) }

    func expectNothing(of words: [String], _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for (name, text) in everythingSent {
            let sent = words.filter(text.contains)
            #expect(sent.isEmpty, "\(what), \(name): \(sent) sent:\n\(text)", sourceLocation: sourceLocation)
        }
    }

    func expectPane(holds words: [String], _ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(context.scoped && context.threadPane, "\(what): not the box's pane", sourceLocation: sourceLocation)
        #expect(chip.hasSuffix("this pane"), "\(what): \(chip)", sourceLocation: sourceLocation)
        let lacking = words.filter { !(context.thread ?? "").contains($0) }
        #expect(lacking.isEmpty, "\(what): \(lacking) not sent:\n\(context.thread ?? "nothing")", sourceLocation: sourceLocation)
    }

    func expectThread(_ what: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!asked.isEmpty, "\(what): no whole read asked for", sourceLocation: sourceLocation)
        #expect(context.scoped && !context.threadPane, "\(what): taken as the box's pane", sourceLocation: sourceLocation)
        #expect(chip.hasSuffix("this thread"), "\(what): \(chip)", sourceLocation: sourceLocation)
        #expect((context.thread ?? "").count <= PageScopeRig.scopeMost, "\(what): \((context.thread ?? "").count) characters",
                sourceLocation: sourceLocation)
    }
}

enum ScrolledPastRig {
    typealias Rig = PageScopeRig
    typealias Gmail = GmailThreadRig
    typealias Whole = GmailWholeRig

    static let footer = "Footerword Example Bank, 1 Example Way. Unsubscribe"
    static let outside = [Rig.banner, Rig.navigation, "Search mail", "Back to Inbox"]

    enum StillShown: Int, CaseIterable, Sendable, CustomTestStringConvertible {
        case footerOnly = 1, nothing = 0
        var testDescription: String { self == .footerOnly ? "only the footer above the box" : "nothing of the email above the box" }
    }

    static func withFooter(_ paragraphs: [String]) -> GmailMail {
        Whole.expanded("Senderword Example Bank", address: "<alerts@bank.example.com>", date: "Dec 15, 2026, 7:02 AM (1 day ago)",
                       paragraphs + [footer])
    }

    static let longNotice = withFooter(Whole.paragraphs("Mailpara", 14, length: 240))
    static let noticeThatFits = withFooter(Whole.paragraphs("Mailpara", 6, length: 210))

    static func page(_ mails: [GmailMail], rowsShown: Int, holder: Gmail.Holder = .list, nested: Bool = false) -> PageNode {
        framed(Whole.page(mails, pinned: Whole.scrolledToBottom(mails, shown: rowsShown), holder: holder, nested: nested))
    }

    static func layoutTablePage(rowsShown: Int) -> PageNode {
        let rows = 1 + 2 + Whole.notice.paragraphs.count + 1
        let scroll = GmailScroll(pinned: rows - rowsShown)
        let heading = scroll.next().heading(Whole.subject)
        let message = TableMailRig.message(scroll, recipients: .ownLine)
        let list = Gmail.wrap([message], role: "AXList", subrole: "AXContentList")
        return framed(Gmail.chrome([heading, Gmail.wrap([list] + Gmail.replyForm(scroll.shown))]))
    }

    static func framed(_ node: PageNode) -> PageNode {
        var node = node
        node.children = node.children.map(framed)
        node.frame = node.frame ?? Gmail.extent(node.children)
        return node
    }

    static func read(_ page: PageNode, _ nodes: OffScreenNodes, readWhole: ((Int) -> PageNode?)? = nil) -> ScrolledPastRead {
        let whole = readWhole ?? WholeRead.reader(page)
        var asked: [Int] = []
        let context = PageContext.make(page: nodes.firstRead(of: page), url: Rig.url, title: Rig.title, selection: nil,
                                       viewport: Rig.window) { hops in
            asked.append(hops)
            return whole(hops)
        }
        return ScrolledPastRead(context: context, asked: asked)
    }

    struct Email: Sendable, CustomTestStringConvertible {
        var name: String
        var mail: GmailMail
        var page: @Sendable (_ rowsShown: Int) -> PageNode
        var testDescription: String { name }
    }

    static let emails: [Email] = [
        Email(name: "a list of one message, the form after it", mail: longNotice) { page([longNotice], rowsShown: $0) },
        Email(name: "a list of one message, its paragraphs in two more groups", mail: longNotice) {
            page([longNotice], rowsShown: $0, nested: true)
        },
        Email(name: "the message beside the form", mail: longNotice) { page([longNotice], rowsShown: $0, holder: .siblings) },
        Email(name: "the form inside the message's container", mail: longNotice) {
            page([longNotice], rowsShown: $0, holder: .lastMessage)
        },
        Email(name: "an email of layout tables", mail: Whole.notice) { layoutTablePage(rowsShown: $0) },
    ]
}
