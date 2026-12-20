import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

enum WholeRead {
    static func wayToBox(in node: PageNode) -> [Int]? {
        if node.focused && PageNode.fieldRoles.contains(node.role) { return [] }
        for (index, child) in node.children.enumerated() {
            if let below = wayToBox(in: child) { return [index] + below }
        }
        return nil
    }

    static func reader(_ page: PageNode) -> @Sendable (Int) -> PageNode? {
        let way = wayToBox(in: page) ?? []
        return { hops in
            guard hops >= 0, hops <= way.count else { return nil }
            return way.prefix(way.count - hops).reduce(page) { $0.children[$1] }
        }
    }

    static func cutShort(_ node: PageNode, after count: Int) -> PageNode? {
        var left = count
        func take(_ node: PageNode) -> PageNode? {
            guard left > 0 else { return nil }
            left -= 1
            var kept = node
            kept.children = []
            for child in node.children {
                guard let read = take(child) else { break }
                kept.children.append(read)
            }
            return kept
        }
        return take(node)
    }

    static func elementsBeforeBox(_ node: PageNode) -> Int? {
        var count = 0
        func walk(_ node: PageNode) -> Bool {
            if node.focused && PageNode.fieldRoles.contains(node.role) { return true }
            count += 1
            return node.children.contains { walk($0) }
        }
        return walk(node) ? count : nil
    }
}

final class GmailScroll {
    let pinned: Int
    private(set) var rows = 0
    let away = PageColumn.pinned(x: 400)
    let shown = PageColumn(x: 400, y: 60)

    init(pinned: Int) { self.pinned = pinned }

    func next() -> PageColumn {
        defer { rows += 1 }
        return rows < pinned ? away : shown
    }
}

struct GmailMail: Sendable {
    var head: [String]
    var recipients: String?
    var paragraphs: [String]

    var pieces: [String] { head + (recipients.map { [$0] } ?? []) + paragraphs }
    var collapsed: Bool { recipients == nil }
    var rows: Int { collapsed ? 1 : 2 + paragraphs.count }
}

enum GmailWholeRig {
    typealias Rig = PageScopeRig
    typealias Gmail = GmailThreadRig

    static let subject = "Subjectword Your December statement is ready"
    static let title = "\(subject) - ann@example.com - Example Mail"
    static let boxLine = "[field: \(Gmail.boxLabel)]"
    static let most = 2000
    static let onDevice = 1500

    static func paragraphs(_ word: String, _ count: Int, length: Int) -> [String] {
        (1...count).map { number in
            let start = number == 1 ? "\(word)\(two(number)) Start\(word) Hi Ann, here is what changed on your account"
                : "\(word)\(two(number)) The details of this part of the notice follow in plain words"
            return number == count ? Gmail.spanning(start, "Thanks for banking with us", "End\(word)", length)
                : about(start, length)
        }
    }

    static func expanded(_ sender: String, address: String, date: String, _ paragraphs: [String]) -> GmailMail {
        GmailMail(head: [sender, address, date], recipients: "to me", paragraphs: paragraphs)
    }

    static func collapsed(_ word: String, sender: String, date: String) -> GmailMail {
        GmailMail(head: [sender, Gmail.spanning("Start\(word)", "Thanks, all noted on my side for the plan", "End\(word)", 90),
                         date], recipients: nil, paragraphs: [])
    }

    static let notice = expanded("Senderword Example Bank", address: "<alerts@bank.example.com>",
                                 date: "Dec 15, 2026, 7:02 AM (1 day ago)", paragraphs("Mailpara", 14, length: 240))
    static let short = expanded("Senderword Example Bank", address: "<alerts@bank.example.com>",
                                date: "Dec 15, 2026, 7:02 AM (1 day ago)", paragraphs("Shortpara", 3, length: 150))

    typealias Holder = GmailThreadRig.Holder

    static func row(_ pieces: [String], _ column: PageColumn) -> [PageNode] { Gmail.row(pieces, column) }

    static func wrap(_ children: [PageNode], role: String = "AXGroup", subrole: String? = nil) -> PageNode {
        Gmail.wrap(children, role: role, subrole: subrole)
    }

    static func node(_ mail: GmailMail, _ scroll: GmailScroll, nested: Bool,
                     after: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        if mail.collapsed { return wrap(row(mail.head, scroll.next())) }
        let head = row(mail.head, scroll.next())
        let line = head.first?.frame ?? .zero
        let buttons = ["Reply", "More message options"].enumerated().map { index, label in
            PageNode(role: "AXButton", label: label,
                     frame: CGRect(x: 1300 + CGFloat(index) * 40, y: line.minY, width: 32, height: line.height))
        }
        let recipients = wrap(row([mail.recipients ?? ""], scroll.next()))
        let paragraphs = mail.paragraphs.map { wrap(row([$0], scroll.next())) }
        let body = nested ? wrap([wrap([wrap(paragraphs)])]) : wrap(paragraphs)
        return wrap([wrap(head + buttons), recipients, body] + after(scroll.shown))
    }

    static func page(_ mails: [GmailMail], pinned: Int, holder: Holder = .list, nested: Bool = false) -> PageNode {
        let scroll = GmailScroll(pinned: pinned)
        let heading = scroll.next().heading(subject)
        let older = mails.dropLast().map { node($0, scroll, nested: nested) }
        guard let last = mails.last else { return Gmail.chrome([heading]) }
        let thread: [PageNode]
        switch holder {
        case .list:
            let list = wrap(older + [node(last, scroll, nested: nested)], role: "AXList", subrole: "AXContentList")
            thread = [list] + Gmail.replyForm(scroll.shown)
        case .siblings:
            thread = older + [node(last, scroll, nested: nested)] + Gmail.replyForm(scroll.shown)
        case .lastMessage:
            let open = node(last, scroll, nested: nested, after: { Gmail.replyForm($0) })
            thread = older + [open]
        }
        return Gmail.chrome([heading, wrap(thread)])
    }

    static func scrolledToBottom(_ mails: [GmailMail], shown: Int) -> Int {
        1 + mails.reduce(0) { $0 + $1.rows } - shown
    }

    static func longNotice(_ holder: Holder = .list, nested: Bool = false) -> PageNode {
        page([notice], pinned: scrolledToBottom([notice], shown: 4), holder: holder, nested: nested)
    }

    static let longCases: [PageScopeCase] = [
        PageScopeCase("a list of one message, the form after it (Gmail's)") { longNotice() },
        PageScopeCase("a list of one message, its paragraphs inside two more groups") { longNotice(nested: true) },
        PageScopeCase("the message beside the form") { longNotice(.siblings) },
        PageScopeCase("the form inside the message's container") { longNotice(.lastMessage) },
    ]

    static func context(_ page: PageNode, readWhole: ((Int) -> PageNode?)? = nil) -> PageContext {
        PageContext.make(page: page, url: Rig.url, title: title, selection: nil, viewport: Rig.window,
                         readWhole: readWhole ?? WholeRead.reader(page))
    }

    static func onScreen(_ page: PageNode) -> PageContext {
        PageContext.make(page: page, url: Rig.url, title: title, selection: nil, viewport: Rig.window)
    }

    static func front(_ context: PageContext, limit: Int) -> String {
        FrontContext(app: Rig.app, source: .page(context)).text(limit: limit)
    }
}

struct GmailLines {
    let text: String
    let lines: [String]

    init(_ text: String) { (self.text, lines) = (text, text.components(separatedBy: "\n")) }

    func has(_ words: String) -> Bool { text.contains(words) }
    func line(_ words: String) -> Int? { lines.firstIndex { $0.contains(words) } }
    var cut: Int? { lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "…" } }
    func count(_ words: String) -> Int { text.components(separatedBy: words).count - 1 }
}

struct PageContextGmailWholeEmailAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Whole = GmailWholeRig

    func expectStartAndEnd(_ text: String, endWhole: Int, _ name: String, mail: GmailMail = GmailWholeRig.notice,
                           sourceLocation: SourceLocation = #_sourceLocation) {
        let found = GmailLines(text)
        let markers = (1...mail.paragraphs.count).map { "Mailpara\(two($0)) " }
        let seen = "in it: \(markers.filter(found.has)); \(text.count) characters"
        var failed = false
        func check(_ ok: Bool, _ what: String) {
            failed = failed || !ok
            #expect(ok, "\(name): \(what) [\(seen)]", sourceLocation: sourceLocation)
        }
        check(found.has(mail.head[0]), "the sender's line isn't in it")
        check(found.has(mail.paragraphs[0]), "the first paragraph isn't in it in full")
        for paragraph in mail.paragraphs.suffix(endWhole) {
            check(found.has(paragraph), "\(paragraph.prefix(10)) (the end, nearest the box) isn't in it in full")
        }
        check(found.has(Whole.boxLine) && found.has(Rig.here), "the box's line isn't in it")
        check(found.cut != nil, "no line \"…\" between the start and the end")
        for marker in markers { check(found.count(marker) <= 1, "\(marker)is in it more than once") }
        let order = [found.line(mail.head[0]), found.line("Mailpara01 "), found.cut,
                     found.line(String(mail.paragraphs[mail.paragraphs.count - 1].prefix(10))), found.line(Rig.here)]
        if order.allSatisfy({ $0 != nil }) {
            let lines = order.compactMap { $0 }
            check(lines == lines.sorted() && Set(lines).count == lines.count,
                  "not in the order sender, first paragraph, \"…\", footer, box (lines \(lines))")
        }
        if failed { Issue.record("\(name): what went:\n\(text)", sourceLocation: sourceLocation) }
    }

    @Test(arguments: GmailWholeRig.longCases)
    func aLongEmailScrolledToItsBottomGoesFromItsStart(_ shape: PageScopeCase) throws {
        let context = Whole.context(shape.page())
        #expect(context.scoped, "\(shape.name): not scoped")
        let thread = try #require(context.thread, "\(shape.name): no thread taken")
        #expect(thread.count <= Whole.most, "\(shape.name): the thread is \(thread.count) characters")
        expectStartAndEnd(thread, endWhole: 2, "\(shape.name), the thread")
        let front = Whole.front(context, limit: 4000)
        #expect(front.contains(thread), "\(shape.name): the window-in-front text doesn't hold the whole thread")
        #expect(front.contains(Whole.subject), "\(shape.name): the subject isn't in the window-in-front text")
    }

    @Test func anEmailThatFitsGoesWholeWithNoCut() throws {
        let mail = Whole.expanded("Senderword Example Bank", address: "<alerts@bank.example.com>", date: "Dec 15",
                                  Whole.paragraphs("Mailpara", 6, length: 170))
        let page = Whole.page([mail], pinned: Whole.scrolledToBottom([mail], shown: 2))
        let thread = try #require(Whole.context(page).thread)
        let found = GmailLines(thread)
        let lacking = mail.pieces.filter { !found.has($0) }.map { String($0.prefix(12)) }
        #expect(lacking.isEmpty, "lacking \(lacking):\n\(thread)")
        #expect(found.cut == nil, "a \"…\" in an email that fits:\n\(thread)")
        let before = try #require(Whole.onScreen(page).thread)
        #expect(!before.contains("Mailpara01 "), "the fixture: its start was on screen")
    }

    @Test(arguments: [GmailThreadRig.Holder.list, .siblings, .lastMessage])
    func aShortEmailOnScreenGoesAsBefore(_ holder: GmailThreadRig.Holder) throws {
        let page = Whole.page([Whole.short], pinned: 0, holder: holder)
        let now = Whole.context(page), before = Whole.onScreen(page)
        let thread = try #require(now.thread, "\(holder): no thread")
        #expect(thread == before.thread, "\(holder): the thread changed:\nnow:\n\(thread)\nbefore:\n\(before.thread ?? "nil")")
        #expect(now.threadBox == before.threadBox, "\(holder): the box's place changed")
        #expect(now.threadPane == before.threadPane && now.scoped == before.scoped, "\(holder): scope changed")
        for limit in Rig.limits {
            #expect(Whole.front(now, limit: limit) == Whole.front(before, limit: limit), "\(holder): limit \(limit) changed")
        }
        let found = GmailLines(thread)
        #expect(Whole.short.pieces.allSatisfy(found.has), "\(holder): not all of the email:\n\(thread)")
        #expect(found.cut == nil, "\(holder): a \"…\" in a short email")
    }

    static let olderMails = [Whole.collapsed("one", sender: "Mira Example", date: "Dec 2"),
                             Whole.collapsed("two", sender: "me", date: "Dec 5"),
                             Whole.collapsed("three", sender: "Tobin Example", date: "Dec 8"),
                             Whole.expanded("Tobin Example", address: "<tobin@example.com>", date: "Dec 12",
                                            Whole.paragraphs("Fourpara", 5, length: 140))]
    static let olderMarkers = ["Startone", "Endone", "Starttwo", "Endtwo", "Startthree", "Endthree", "Fourpara01 ",
                               "Fourpara05 "]

    @Test(arguments: [GmailThreadRig.Holder.list, .siblings])
    func inAThreadTheLatestMessageGoesInFull(_ holder: GmailThreadRig.Holder) throws {
        let latest = Whole.expanded("Senderword Example Bank", address: "<alerts@bank.example.com>", date: "Dec 15",
                                    Whole.paragraphs("Mailpara", 6, length: 230))
        let mails = Self.olderMails + [latest]
        let page = Whole.page(mails, pinned: Whole.scrolledToBottom(mails, shown: 4), holder: holder)
        let thread = try #require(Whole.context(page).thread, "\(holder): no thread")
        let found = GmailLines(thread)
        #expect(thread.count <= Whole.most, "\(holder): \(thread.count) characters")
        let lacking = latest.pieces.filter { !found.has($0) }.map { String($0.prefix(12)) }
        #expect(lacking.isEmpty, "\(holder): the latest message lacks \(lacking):\n\(thread)")
        #expect(found.cut == nil, "\(holder): a \"…\" though the latest message fits:\n\(thread)")
        #expect(!found.has("Startone") && !found.has("Fourpara01 "),
                "\(holder): an older message's start is in it, not cut first:\n\(thread)")
        #expect(found.has(Whole.boxLine), "\(holder): no box line")
        let present = Self.olderMarkers.map(found.has)
        if let first = present.firstIndex(of: true) {
            #expect(present[first...].allSatisfy { $0 }, "\(holder): older parts kept out of order: \(present)")
        }
    }

    @Test(arguments: [GmailThreadRig.Holder.list, .siblings])
    func inAThreadALatestMessageTooLongKeepsItsStartAndEnd(_ holder: GmailThreadRig.Holder) throws {
        let mails = Self.olderMails + [Whole.notice]
        let page = Whole.page(mails, pinned: Whole.scrolledToBottom(mails, shown: 4), holder: holder)
        let thread = try #require(Whole.context(page).thread, "\(holder): no thread")
        #expect(thread.count <= Whole.most, "\(holder): \(thread.count) characters")
        expectStartAndEnd(thread, endWhole: 2, "\(holder)")
        let older = Self.olderMarkers.filter { thread.contains($0) }
        #expect(older.isEmpty, "\(holder): older messages kept before the latest's middle: \(older)")
    }

    @Test(arguments: GmailWholeRig.longCases)
    func aWholeReadThatFailsGivesWhatWasOnScreen(_ shape: PageScopeCase) throws {
        let page = shape.page()
        let before = Whole.onScreen(page)
        let old = try #require(before.thread, "\(shape.name): the fixture shows nothing on screen")
        #expect(!old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let full = WholeRead.reader(page)
        var reads: [(String, (Int) -> PageNode?)] = [("no read at all", { _ in nil })]
        for (what, share) in [("1 element", 0.0), ("3 elements", -3.0), ("half the way", 0.5), ("just before the box", 1.0)] {
            reads.append(("a read stopped after \(what)", { hops in
                guard let node = full(hops), let before = WholeRead.elementsBeforeBox(node) else { return nil }
                let count = share < 0 ? Int(-share) : max(1, Int(Double(before) * share))
                return WholeRead.cutShort(node, after: min(count, before))
            }))
        }
        reads.append(("a read with the box no longer focused", { hops in
            guard var node = full(hops) else { return nil }
            func unfocus(_ node: inout PageNode) {
                node.focused = false
                for index in node.children.indices { unfocus(&node.children[index]) }
            }
            unfocus(&node)
            return node
        }))
        for (what, read) in reads {
            let now = Whole.context(page, readWhole: read)
            if let node = (0...12).lazy.compactMap({ read($0) }).first {
                #expect(WholeRead.wayToBox(in: node) == nil, "\(shape.name), \(what): the fixture reached the box")
            }
            #expect(now.scoped, "\(shape.name), \(what): not scoped")
            #expect(now.thread == old, "\(shape.name), \(what): not what was on screen:\n\(now.thread ?? "nil")")
            #expect(now.threadBox == before.threadBox, "\(shape.name), \(what): the box's place changed")
            for limit in Rig.limits {
                let text = Whole.front(now, limit: limit)
                #expect(text == Whole.front(before, limit: limit), "\(shape.name), \(what): limit \(limit) changed")
                #expect(text.contains(Whole.notice.paragraphs[13]), "\(shape.name), \(what): the footer isn't in it")
            }
        }
    }

    @Test(arguments: GmailWholeRig.longCases)
    func theOnDeviceCutKeepsTheStartToo(_ shape: PageScopeCase) throws {
        let context = Whole.context(shape.page())
        let text = Whole.front(context, limit: Whole.onDevice)
        #expect(text.count <= Whole.onDevice, "\(shape.name): \(text.count) characters")
        #expect(text.hasPrefix(Whole.title), "\(shape.name): it doesn't start with the title")
        expectStartAndEnd(text, endWhole: 1, "\(shape.name), at \(Whole.onDevice)")
    }

    @Test func theNoticeIsOverTheBudgetAndItsStartIsScrolledAway() throws {
        let size = Whole.notice.pieces.reduce(0) { $0 + $1.count + 1 }
        #expect(size > Whole.most + 1000, "\(size) characters")
        for shape in Whole.longCases {
            let old = try #require(Whole.onScreen(shape.page()).thread, "\(shape.name)")
            #expect(old.count < Whole.onDevice, "\(shape.name): \(old.count) characters on screen")
            #expect(!old.contains(Whole.notice.head[0]) && !old.contains("Mailpara01 ") && !old.contains("Mailpara10 "),
                    "\(shape.name): the start is on screen:\n\(old)")
            #expect(old.contains(Whole.notice.paragraphs[13]), "\(shape.name): the footer isn't on screen")
        }
        let head = Whole.notice.head.joined(separator: " ").count + 6 + Whole.notice.paragraphs[0].count
        #expect(head < Whole.onDevice / 2 - 200, "the start is \(head) characters")
    }
}
