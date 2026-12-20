import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

enum TableMailRig {
    typealias Rig = PageScopeRig
    typealias Gmail = GmailThreadRig
    typealias Whole = GmailWholeRig

    static let clipped = ["[Message clipped]", "View entire message"]

    static func wrap(_ children: [PageNode], role: String = "AXGroup") -> PageNode { Gmail.wrap(children, role: role) }

    static func tableRow(_ pieces: [String], _ column: PageColumn) -> PageNode {
        wrap(Gmail.row(pieces, column).map { wrap([$0], role: "AXCell") }, role: "AXRow")
    }

    enum Recipients: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case ownLine = "\"to me\" a line of its own", inHeaderTable = "\"to me\" in the header's table"
        var testDescription: String { rawValue }
    }

    static func message(_ scroll: GmailScroll, recipients: Recipients, mail: GmailMail = Whole.notice) -> PageNode {
        let toMe = mail.recipients ?? ""
        let header: PageNode, rest: [PageNode]
        switch recipients {
        case .ownLine:
            header = wrap([tableRow(mail.head, scroll.next())], role: "AXTable")
            rest = [wrap(Gmail.row([toMe], scroll.next()))]
        case .inHeaderTable:
            header = wrap([tableRow(mail.head, scroll.next()), tableRow([toMe], scroll.next())], role: "AXTable")
            rest = []
        }
        let inner = wrap(mail.paragraphs.map { tableRow([$0], scroll.next()) }, role: "AXTable")
        let outer = wrap([wrap([wrap([inner], role: "AXCell")], role: "AXRow")], role: "AXTable")
        let body = wrap([wrap([outer]), wrap(Gmail.row(clipped, scroll.next()))])
        return wrap([header] + rest + [body])
    }

    static func page(_ recipients: Recipients = .ownLine, mail: GmailMail = Whole.notice) -> PageNode {
        let rows = 1 + 2 + mail.paragraphs.count + 1
        let scroll = GmailScroll(pinned: rows - 5)
        let heading = scroll.next().heading(Whole.subject)
        let list = Gmail.wrap([message(scroll, recipients: recipients, mail: mail)], role: "AXList",
                              subrole: "AXContentList")
        return Gmail.chrome([heading, wrap([list] + Gmail.replyForm(scroll.shown))])
    }
}

struct PageContextWholeReadReviewAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Whole = GmailWholeRig
    typealias Chat = ChatWholeRig

    @Test(arguments: TableMailRig.Recipients.allCases)
    func anEmailOfLayoutTablesGoesFromItsStart(_ recipients: TableMailRig.Recipients) throws {
        let page = TableMailRig.page(recipients)
        let before = try #require(Whole.onScreen(page).thread, "the fixture shows nothing on screen")
        #expect(!before.contains("Mailpara01 ") && before.contains("[Message clipped]"),
                "the fixture: its start on screen, or the clipped line not:\n\(before)")
        let context = Whole.context(page)
        let thread = try #require(context.thread, "no thread")
        #expect(thread.count <= Whole.most, "\(thread.count) characters")
        PageContextGmailWholeEmailAcceptanceTests().expectStartAndEnd(thread, endWhole: 2, "layout tables, \(recipients), the thread")
        let found = GmailLines(thread)
        let first = found.lines.first ?? ""
        #expect(first.contains(Whole.subject) || first.contains(Whole.notice.head[0]),
                "it starts with neither the subject nor the sender: \(first.prefix(60))")
        if let clip = found.line("[Message clipped]"), let start = found.line("Mailpara01 ") {
            #expect(start < clip, "the clipped line comes before the body's start")
        }
        let text = Whole.front(context, limit: Whole.onDevice)
        #expect(text.count <= Whole.onDevice, "\(text.count) characters at \(Whole.onDevice)")
        PageContextGmailWholeEmailAcceptanceTests().expectStartAndEnd(text, endWhole: 1, "layout tables, \(recipients), at 1500")
    }

    static let shortParagraphs = GmailWholeRig.expanded(
        "Senderword Example Bank", address: "<alerts@bank.example.com>", date: "Dec 15, 2026, 7:02 AM (1 day ago)",
        GmailWholeRig.paragraphs("Mailpara", 14, length: 150))

    static func shortParagraphPage(_ holder: GmailThreadRig.Holder, nested: Bool) -> PageNode {
        let mail = PageContextWholeReadReviewAcceptanceTests.shortParagraphs
        return GmailWholeRig.page([mail], pinned: GmailWholeRig.scrolledToBottom([mail], shown: 4), holder: holder,
                                  nested: nested)
    }

    static let shortParagraphCases: [PageScopeCase] = [
        PageScopeCase("a list of one message, the form after it") { shortParagraphPage(.list, nested: false) },
        PageScopeCase("a list of one message, its paragraphs in two more groups") { shortParagraphPage(.list, nested: true) },
        PageScopeCase("the form inside the message's container") { shortParagraphPage(.lastMessage, nested: false) },
        PageScopeCase("the form inside the message's container, the paragraphs in two more groups") {
            shortParagraphPage(.lastMessage, nested: true)
        },
        PageScopeCase("the message beside the form, the paragraphs in two more groups") {
            shortParagraphPage(.siblings, nested: true)
        },
        PageScopeCase("layout-table rows, \"to me\" a line of its own") {
            TableMailRig.page(.ownLine, mail: PageContextWholeReadReviewAcceptanceTests.shortParagraphs)
        },
        PageScopeCase("layout-table rows, \"to me\" in the header's table") {
            TableMailRig.page(.inHeaderTable, mail: PageContextWholeReadReviewAcceptanceTests.shortParagraphs)
        },
    ]

    @Test(arguments: PageContextWholeReadReviewAcceptanceTests.shortParagraphCases)
    func aLongEmailOfShortParagraphsGoesFromItsStart(_ shape: PageScopeCase) throws {
        let mail = Self.shortParagraphs
        #expect(mail.paragraphs.allSatisfy { $0.count < 200 }, "the fixture has a paragraph of 200")
        #expect(mail.pieces.reduce(0) { $0 + $1.count + 1 } > Whole.most, "the fixture fits the budget")
        let page = shape.page()
        let before = try #require(Whole.onScreen(page).thread, "\(shape.name): nothing on screen")
        #expect(!before.contains("Mailpara01 ") && !before.contains(mail.head[0]),
                "\(shape.name): the fixture has its start on screen:\n\(before)")
        let context = Whole.context(page)
        let thread = try #require(context.thread, "\(shape.name): no thread")
        #expect(thread.count <= Whole.most, "\(shape.name): \(thread.count) characters")
        let check = PageContextGmailWholeEmailAcceptanceTests()
        check.expectStartAndEnd(thread, endWhole: 2, "\(shape.name), the thread", mail: mail)
        let first = GmailLines(thread).lines.first ?? ""
        #expect(first.contains(Whole.subject) || first.contains(mail.head[0]),
                "\(shape.name): it starts with neither the subject nor the sender: \(first.prefix(60))")
        #expect(thread.contains(mail.paragraphs[1]), "\(shape.name): the second paragraph isn't in it in full")
        let text = Whole.front(context, limit: Whole.onDevice)
        #expect(text.count <= Whole.onDevice, "\(shape.name): \(text.count) characters at \(Whole.onDevice)")
        check.expectStartAndEnd(text, endWhole: 1, "\(shape.name), at \(Whole.onDevice)", mail: mail)
    }

    func allOnScreen(_ node: PageNode) -> Bool {
        let shown = node.frame.map { $0.height > 1 && $0.intersects(Rig.window) } ?? true
        return shown && node.children.allSatisfy(allOnScreen)
    }

    static let onScreenPages: [PageScopeCase] = [
        PageScopeCase("a short email, a list of one message") { GmailWholeRig.page([GmailWholeRig.short], pinned: 0) },
        PageScopeCase("a short email beside the form") {
            GmailWholeRig.page([GmailWholeRig.short], pinned: 0, holder: .siblings)
        },
        PageScopeCase("a chat of six messages") { ChatWholeRig.page(count: 6, pinned: 0) },
    ]

    @Test(arguments: PageContextWholeReadReviewAcceptanceTests.onScreenPages)
    func nothingScrolledAwayAsksForNoWholeRead(_ shape: PageScopeCase) throws {
        let page = shape.page()
        #expect(allOnScreen(page), "\(shape.name): the fixture has something off screen")
        let full = WholeRead.reader(page)
        var asked: [Int] = []
        let context = PageContext.make(page: page, url: Rig.url, title: Whole.title, selection: nil, viewport: Rig.window) {
            asked.append($0)
            return full($0)
        }
        #expect(context.scoped && context.thread != nil, "\(shape.name): no thread")
        #expect(asked.isEmpty, "\(shape.name): a whole read was asked for (hops \(asked)) with nothing off screen")
    }

    @Test func somethingScrolledAwayAsksForTheWholeRead() {
        let page = Whole.longNotice()
        var asked = 0
        _ = PageContext.make(page: page, url: Rig.url, title: Whole.title, selection: nil, viewport: Rig.window) { _ in
            asked += 1
            return nil
        }
        #expect(asked > 0, "no whole read asked for with the email's start scrolled away")
    }

    static func without(_ words: String, in node: PageNode) -> PageNode {
        var node = node
        node.children = node.children.filter { !($0.role == "AXStaticText" && ($0.value ?? "").contains(words)) }
            .map { without(words, in: $0) }
        return node
    }

    static func wayOnly(_ node: PageNode) -> PageNode {
        var node = node
        node.children = node.children.filter { WholeRead.wayToBox(in: $0) != nil }.map(wayOnly)
        return node
    }

    static let smallerReads: [(String, @Sendable (PageNode) -> PageNode)] = [
        ("the message's paragraphs came back empty", { without("Mailpara", in: $0) }),
        ("only the way to the box came back", { wayOnly($0) }),
    ]

    @Test(arguments: [0, 1])
    func aWholeReadWithLessBeforeTheBoxGivesWhatWasOnScreen(_ which: Int) throws {
        let (what, change) = Self.smallerReads[which]
        let page = Whole.longNotice()
        let full = WholeRead.reader(page)
        let before = Whole.onScreen(page)
        let old = try #require(before.thread)
        let now = Whole.context(page) { hops in full(hops).map(change) }
        #expect(now.thread == old, "\(what): not what was on screen:\n\(now.thread ?? "nil")")
        #expect(now.threadBox == before.threadBox, "\(what): the box's place changed")
        for limit in Rig.limits {
            #expect(Whole.front(now, limit: limit) == Whole.front(before, limit: limit), "\(what): limit \(limit) changed")
        }
        #expect(old.contains(Whole.notice.paragraphs[13]), "the fixture: the footer isn't on screen")
    }
}
