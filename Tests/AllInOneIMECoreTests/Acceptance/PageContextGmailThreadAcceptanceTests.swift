import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct GmailThreadMessage: Sendable {
    var start: String
    var end: String
    var head: [String]
    var lines: [String] = []

    var pieces: [String] { head + lines }
}

enum GmailThreadRig {
    typealias Rig = PageScopeRig

    enum Holder: Sendable { case siblings, list, lastMessage }
    enum Body: Sendable { case plain, nestedGroups, frameArea }

    static let subject = "Signed venue contract for the spring offsite"
    static let to = "To: Tobin Example"
    static let draft = "Sounds good,"
    static let boxLabel = "Message Body"
    static let most = 2000

    static func spanning(_ start: String, _ words: String, _ end: String, _ count: Int) -> String {
        about("\(start) \(words)", count - end.count - 1) + " " + end
    }

    static func collapsed(_ start: String, _ end: String, sender: String, words: String, date: String) -> GmailThreadMessage {
        GmailThreadMessage(start: start, end: end, head: [sender, spanning(start, words, end, 90), date])
    }

    static let first = collapsed("Startone", "Endone", sender: "Mira Example",
                                 words: "Hi all, here is the shortlist of three venues for the offsite.", date: "Dec 2")
    static let second = collapsed("Starttwo", "Endtwo", sender: "me",
                                  words: "Thanks Mira, the lake house looks best, can we ask for dates?", date: "Dec 5")
    static let third = collapsed("Startthree", "Endthree", sender: "Tobin Example",
                                 words: "Hello Ann, both days are free; a draft contract follows.", date: "Dec 8")
    static let fourth = GmailThreadMessage(
        start: "Startfour", end: "Endfour",
        head: ["Tobin Example", "<tobin@example.com>", "Dec 12, 2026, 4:05 PM (2 days ago)"],
        lines: [
            "to me",
            about("Startfour Hi Ann, thanks for your patience while we sorted out the last details of the booking.", 200),
            about("Fourtwo The hall is reserved for both days, and the terrace is yours for the evening reception.", 200),
            about("Fourthree Catering sends the final menu next week; dietary needs go to them directly.", 200),
            about("Fourfour Parking is free for guests, and a shuttle from the station runs every half hour.", 200),
            about("Fourfive The deposit is due by the end of the month; the invoice follows in a separate email.", 200),
            about("Foursix Let me know if anything in the contract needs another look before you sign it.", 160),
            "Best regards,",
            "Tobin Example",
            "Venue coordinator, Example Events",
            "Example Events, 1 Example Way, Exampletown. You received this email because you booked with us. Endfour",
        ])
    static let fifth = GmailThreadMessage(
        start: "Startfive", end: "Endfive",
        head: ["Ann Example", "<ann@example.com>", "Dec 13, 2026, 9:30 AM (1 day ago)"],
        lines: [
            "to Tobin",
            about("Startfive Hi Tobin, thank you, this all looks right to me and to the team.", 150),
            about("Fivetwo I will sign the contract tomorrow and send it back together with the deposit.", 140) + " Endfive",
        ])
    static let messages = [first, second, third, fourth, fifth]

    static func row(_ pieces: [String], _ column: PageColumn) -> [PageNode] {
        let frame = column.next(), width = frame.width / CGFloat(max(pieces.count, 1))
        return pieces.enumerated().map { index, words in
            PageNode(role: "AXStaticText", value: words,
                     frame: CGRect(x: frame.minX + CGFloat(index) * width, y: frame.minY, width: width, height: frame.height))
        }
    }

    static func extent(_ nodes: [PageNode]) -> CGRect? {
        nodes.compactMap { $0.frame ?? extent($0.children) }
            .reduce(CGRect?.none) { total, frame in total.map { $0.union(frame) } ?? frame }
    }

    static func wrap(_ children: [PageNode], role: String = "AXGroup", subrole: String? = nil,
                     label: String? = nil) -> PageNode {
        PageNode(role: role, subrole: subrole, label: label, frame: extent(children), children: children)
    }

    static func collapsedNode(_ message: GmailThreadMessage, _ column: PageColumn) -> PageNode {
        wrap(row(message.head, column))
    }

    static func expandedNode(_ message: GmailThreadMessage, _ column: PageColumn, body: Body,
                             after: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        let head = row(message.head, column)
        let line = head.first?.frame ?? .zero
        let buttons = ["Reply", "More message options"].enumerated().map { index, label in
            PageNode(role: "AXButton", label: label,
                     frame: CGRect(x: 1300 + CGFloat(index) * 40, y: line.minY, width: 32, height: line.height))
        }
        let header = wrap(head + buttons)
        let recipients = wrap(row(Array(message.lines.prefix(1)), column))
        let paragraphs = message.lines.dropFirst().map { wrap(row([$0], column)) }
        let content: PageNode
        switch body {
        case .plain: content = wrap(paragraphs)
        case .nestedGroups: content = wrap([wrap([wrap(paragraphs)])])
        case .frameArea: content = wrap([PageNode(role: "AXWebArea", frame: extent(paragraphs), children: paragraphs)])
        }
        return wrap([header, recipients, content] + after(column))
    }

    static func replyForm(_ column: PageColumn) -> [PageNode] {
        [wrap([
            wrap(row([to], column)),
            PageNode(role: "AXTextArea", label: boxLabel, value: draft, focused: true, frame: column.next()),
            PageNode(role: "AXButton", label: "Send", frame: column.next()),
        ], subrole: "AXLandmarkRegion", label: "Reply")]
    }

    static func page(_ holder: Holder, body: Body = .plain, scrolled: Bool = false) -> PageNode {
        let column = PageColumn(x: 400, y: scrolled ? 60 : 130)
        let top = scrolled ? PageColumn.pinned(x: 400) : column
        let heading = top.heading(subject)
        let older = [collapsedNode(first, top), collapsedNode(second, column), collapsedNode(third, column),
                     expandedNode(fourth, column, body: body)]
        let thread: [PageNode]
        switch holder {
        case .siblings:
            thread = older + [expandedNode(fifth, column, body: body)] + replyForm(column)
        case .list:
            let items = older + [expandedNode(fifth, column, body: body)]
            thread = [wrap(items, role: "AXList", subrole: "AXContentList")] + replyForm(column)
        case .lastMessage:
            thread = older + [expandedNode(fifth, column, body: body, after: replyForm)]
        }
        return chrome([heading, wrap(thread)])
    }

    static func chrome(_ conversation: [PageNode]) -> PageNode {
        let top = PageColumn(x: 0, y: 44), left = PageColumn(x: 0, y: 130)
        let tools = PageNode(role: "AXToolbar", children: ["Back to Inbox", "Archive", "Delete", "Mark as unread"]
            .enumerated().map { index, label in
                PageNode(role: "AXButton", label: label, frame: CGRect(x: 400 + CGFloat(index) * 40, y: 44, width: 32, height: 14))
            })
        return Rig.web([.group([
            .landmark("AXLandmarkBanner", [top.text("\(Rig.banner) Example Mail"), top.button("Main menu"),
                                           top.field("AXTextField", "Search mail", "")]),
            .group([
                .landmark("AXLandmarkNavigation", [left.button("Compose")]
                    + ["Inbox 4", "Starred", "Sent", "Drafts 1"].map { left.link("\(Rig.navigation) \($0)") }),
                .landmark("AXLandmarkMain", [tools] + conversation),
            ]),
        ])])
    }

    static let cases: [PageScopeCase] = [
        PageScopeCase("(a) the messages as sibling groups, the reply form after them") { page(.siblings) },
        PageScopeCase("(b) the messages as a list's items, the reply form after the list") { page(.list) },
        PageScopeCase("(c) the reply form inside the last message's container") { page(.lastMessage) },
        PageScopeCase("(d) the expanded bodies inside two more groups") { page(.siblings, body: .nestedGroups) },
        PageScopeCase("(d) the expanded bodies inside a frame's web area") { page(.siblings, body: .frameArea) },
        PageScopeCase("(e) the subject and the first message scrolled out of view") { page(.siblings, scrolled: true) },
        PageScopeCase("(b, d, e) a list, nested bodies, the top scrolled out of view") {
            page(.list, body: .nestedGroups, scrolled: true)
        },
    ]
}

struct PageContextGmailThreadAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Gmail = GmailThreadRig

    @Test(arguments: GmailThreadRig.cases)
    func theThreadSentKeepsTheBoxAndTheLatestMessages(_ shape: PageScopeCase) throws {
        let context = PageContext.make(page: shape.page(), url: Rig.url, title: Rig.title, selection: nil,
                                       viewport: Rig.window)
        #expect(context.scoped, "\(shape.name): not scoped; the visible page goes: \(context.visible ?? "nothing")")
        let thread = try #require(context.thread, "\(shape.name): no thread taken")
        func has(_ words: String) -> Bool { thread.contains(words) }
        let markers = Gmail.messages.flatMap { [$0.start, $0.end] }
        let seen = "thread \(thread.count) characters; in it: \(markers.filter(has)); "
            + "not in it: \(markers.filter { !has($0) })"
        var failed = false
        func check(_ ok: Bool, _ what: String) {
            failed = failed || !ok
            #expect(ok, "\(shape.name): \(what) [\(seen)]")
        }

        check(thread.count <= Gmail.most, "the thread is over \(Gmail.most) characters")
        check(has("[field: \(Gmail.boxLabel)]") && has(Rig.here), "the box's line isn't in it")
        for message in [Gmail.fourth, Gmail.fifth] {
            let lacking = message.pieces.filter { !has($0) }.map { String($0.prefix(30)) }
            check(lacking.isEmpty, "the message \(message.start)…\(message.end) isn't in it in full; lacking \(lacking)")
        }
        for (index, message) in Gmail.messages.enumerated() where has(message.start) || has(message.end) {
            for later in Gmail.messages.dropFirst(index + 1) where !later.pieces.allSatisfy(has) {
                check(false, "it holds \(message.start)…\(message.end) but not all of the later \(later.start)…\(later.end)")
            }
        }
        check(!(has(Gmail.first.start) || has(Gmail.first.end)) || (has(Gmail.fourth.end) && has(Gmail.fifth.end)),
              "it holds the first message's snippet without the end of the fourth and of the fifth")
        let order = [Gmail.fourth.start, Gmail.fourth.end, Gmail.fifth.start, Gmail.fifth.end, Rig.here]
            .compactMap { thread.range(of: $0)?.lowerBound }
        if order.count == 5 {
            check(order == order.sorted(), "the fourth, the fifth and the box aren't in reading order")
        }
        if failed {
            Issue.record("\(shape.name): the thread sent, \(thread.count) characters:\n\(thread)")
        }
    }

    @Test func theConversationIsOverTheLimitAndItsLatestPartFitsInIt() {
        func size(_ pieces: [String]) -> Int { pieces.reduce(0) { $0 + $1.count + 1 } }
        let form = [Gmail.to, "★ [field: \(Gmail.boxLabel)] \(Gmail.draft)   \(Rig.here)"]
        let all = size([Gmail.subject] + Gmail.messages.flatMap(\.pieces) + form)
        let inViewScrolled = size(Gmail.messages.dropFirst().flatMap(\.pieces) + form)
        let latest = size(Gmail.fourth.pieces + Gmail.fifth.pieces + form)
        #expect(all > Gmail.most + 100, "\(all) characters in all")
        #expect(inViewScrolled > Gmail.most, "\(inViewScrolled) characters in view with the top scrolled away")
        #expect(latest < Gmail.most - 100, "\(latest) characters in the two latest messages and the form")
        let letter = size(Array(Gmail.fourth.lines.dropFirst())), reply = size(Array(Gmail.fifth.lines.dropFirst()))
        #expect((1250...1450).contains(letter), "the letter is \(letter) characters")
        #expect((250...350).contains(reply), "the reply is \(reply) characters")
        for message in Gmail.messages.prefix(3) {
            #expect((85...100).contains(message.head[1].count), "\(message.start): \(message.head[1].count)")
        }
    }
}
