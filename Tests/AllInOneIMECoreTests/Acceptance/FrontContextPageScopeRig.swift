import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

final class PageColumn {
    let x: CGFloat
    private(set) var y: CGFloat
    let height: CGFloat
    let step: CGFloat

    init(x: CGFloat, y: CGFloat = 130, height: CGFloat = 14, step: CGFloat = 16) {
        (self.x, self.y, self.height, self.step) = (x, y, height, step)
    }

    static func above(x: CGFloat) -> PageColumn { PageColumn(x: x, y: -3000) }
    static func below(x: CGFloat) -> PageColumn { PageColumn(x: x, y: 5000) }
    static func pinned(x: CGFloat) -> PageColumn { PageColumn(x: x, y: 40, height: 1, step: 0) }

    func next() -> CGRect {
        defer { y += step }
        return CGRect(x: x, y: y, width: 380, height: height)
    }

    func text(_ words: String) -> PageNode { PageNode(role: "AXStaticText", value: words, frame: next()) }

    func heading(_ words: String) -> PageNode {
        let frame = next()
        return PageNode(role: "AXHeading", frame: frame, children: [PageNode(role: "AXStaticText", value: words, frame: frame)])
    }

    func link(_ words: String) -> PageNode {
        let frame = next()
        return PageNode(role: "AXLink", frame: frame, children: [PageNode(role: "AXStaticText", value: words, frame: frame)])
    }

    func button(_ label: String) -> PageNode { PageNode(role: "AXButton", label: label, frame: next()) }

    func field(_ role: String, _ label: String, _ value: String, subrole: String? = nil, focused: Bool = false) -> PageNode {
        PageNode(role: role, subrole: subrole, label: label, value: value, focused: focused, frame: next())
    }

    func table(_ rows: [[String]], role: String = "AXTable") -> PageNode {
        PageNode(role: role, children: rows.map { cells in
            let row = next()
            return PageNode(role: "AXRow", frame: row, children: cells.enumerated().map { index, words in
                let cell = CGRect(x: row.minX + CGFloat(index) * 130, y: row.minY, width: 120, height: row.height)
                return PageNode(role: "AXCell", frame: cell, children: [PageNode(role: "AXStaticText", value: words, frame: cell)])
            })
        })
    }

    func list(_ items: [String]) -> PageNode {
        PageNode(role: "AXList", children: items.map { .group([text($0)]) })
    }

    func links(_ items: [String]) -> PageNode {
        PageNode(role: "AXList", children: items.map { .group([link($0)]) })
    }
}

extension PageNode {
    static func group(_ children: [PageNode], id: String? = nil) -> PageNode {
        PageNode(role: "AXGroup", domID: id, children: children)
    }

    static func landmark(_ subrole: String, label: String? = nil, id: String? = nil, _ children: [PageNode]) -> PageNode {
        PageNode(role: "AXGroup", subrole: subrole, label: label, domID: id, children: children)
    }

    static func frameArea(_ children: [PageNode], id: String? = nil,
                          frame: CGRect = CGRect(x: 300, y: 300, width: 900, height: 1000)) -> PageNode {
        PageNode(role: "AXWebArea", domID: id, frame: frame, children: children)
    }
}

func about(_ marker: String, _ count: Int) -> String {
    let filler = ["lorem", "ipsum", "dolor", "sit", "amet", "consectetur", "adipiscing", "elit", "sed", "do", "tempor"]
    var text = marker, index = 0
    while text.count < count {
        text += " " + filler[index % filler.count]
        index += 1
    }
    return text
}

func two(_ number: Int) -> String { number < 10 ? "0\(number)" : "\(number)" }

func exactly(_ marker: String, _ count: Int) -> String {
    marker.count >= count ? String(marker.prefix(count)) : marker + String(repeating: "x", count: count - marker.count)
}

enum PageScopeChip { case thread, pane }

struct PageScopeCase: Sendable, CustomTestStringConvertible {
    var name: String
    var page: @Sendable () -> PageNode
    var testDescription: String { name }
    init(_ name: String, page: @escaping @Sendable () -> PageNode) { (self.name, self.page) = (name, page) }
}

enum PageScopeRig {
    static let app = "Google Chrome"
    static let title = "Spring offsite venue - Example Mail"
    static let url = "https://mail.example.com/mail/u/0/#inbox/thread-0042"
    static let window = CGRect(x: 0, y: 40, width: 1600, height: 1400)
    static let limits = [4000, 1500]
    static let scopeMost = 2000

    static let banner = "Bannerword", search = "Searchword", navigation = "Navword", tabs = "Tabword", inbox = "Inboxword",
               toolbar = "Toolbarword", sidebar = "Sideword", footer = "Footword"
    static let notTheThread = [banner, search, navigation, tabs, inbox, toolbar, "Main menu", "Search mail"]
    static let subject = "Subjectword Spring offsite venue"
    static let draft = "Thanks, see you there"
    static let here = "← you are here"
    static let senders = ["Ann Example", "Bo Example", "Cy Example", "Di Example"]
    static let fakeBoxLine = "★ [field: Reply]   ← you are here"

    static func body(_ number: Int) -> String { "Body\(two(number))" }

    static func web(_ children: [PageNode], id: String? = nil) -> PageNode {
        PageNode(role: "AXWebArea", label: title, domID: id, frame: window, children: children)
    }

    static func mailApp(searchFocused: Bool = false, tableInTabPanel: Bool = true,
                        conversation: (PageColumn) -> [PageNode] = { _ in [] },
                        overlay: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), middle = PageColumn(x: 200), right = PageColumn(x: 900),
            front = PageColumn(x: 500, y: 300)
        let rows = (1...40).map { number in
            ["\(inbox)\(two(number)) \(senders[number % senders.count])", about("Weekly update", 70), "Nov \(number)"]
        }
        let tabText = middle.text("\(tabs) Primary · Promotions · Social")
        let tools = PageNode(role: "AXToolbar", children: [middle.button("\(toolbar) Archive"),
                                                           middle.button("\(toolbar) Report spam")])
        let table = middle.table(rows)
        let inboxPart: [PageNode] = tableInTabPanel ? [tools, .landmark("AXTabPanel", [tabText, table])]
            : [.landmark("AXTabPanel", [tabText]), tools, table]
        return web([
            .group([
                .landmark("AXLandmarkBanner", [
                    top.text("\(banner) Example Mail"), top.button("Main menu"),
                    .landmark("AXLandmarkSearch", [
                        top.field("AXTextField", "Search mail", searchFocused ? "offsite" : "", focused: searchFocused),
                        top.text("\(search) advanced options"),
                    ]),
                ]),
                .group([
                    .landmark("AXLandmarkNavigation", ["Inbox 12", "Starred", "Sent", "Drafts 3", "Spam"].map {
                        left.text("\(navigation) \($0)")
                    }),
                    .landmark("AXLandmarkMain", id: "main", inboxPart + conversation(right)),
                ]),
            ]),
        ] + overlay(front))
    }

    static func conversation(_ column: PageColumn,
                             messages: (PageColumn) -> [PageNode] = { PageScopeRig.messages(4, $0) },
                             formSubrole: String = "AXLandmarkRegion",
                             form: (PageColumn) -> [PageNode] = { PageScopeRig.replyForm($0) }) -> [PageNode] {
        [.group([
            column.heading(subject),
            .group([
                .group(messages(column) + [.landmark(formSubrole, label: "Reply", id: "form", form(column))], id: "thread"),
            ]),
        ], id: "conversation")]
    }

    static func message(_ number: Int, _ column: PageColumn, body length: Int = 135) -> PageNode {
        .group([column.text("Message\(two(number)) from \(senders[number % senders.count])"),
                column.text(about(body(number), length))])
    }

    static func messages(_ count: Int, _ column: PageColumn, body length: Int = 135) -> [PageNode] {
        (1...count).map { message($0, column, body: length) }
    }

    static func replyForm(_ column: PageColumn, help: String? = nil, before: (PageColumn) -> [PageNode] = { _ in [] },
                          box: (PageColumn) -> PageNode = { PageScopeRig.box($0) }) -> [PageNode] {
        [column.text("To: Ann Example"), column.text("Replyword, reply to all")]
            + (help.map { [column.text($0)] } ?? [])
            + before(column) + [box(column), column.button("Send")]
    }

    static func box(_ column: PageColumn, focused: Bool = true) -> PageNode {
        column.field("AXTextArea", "Message Body", draft, focused: focused)
    }

    static func measuredMailPage() -> PageNode {
        mailApp(conversation: { conversation($0) })
    }

    static func shortMailPage() -> PageNode {
        mailApp(tableInTabPanel: false, conversation: { conversation($0, messages: { PageScopeRig.messages(1, $0, body: 60) }) })
    }

    static func mailWith(_ box: @escaping (PageColumn) -> PageNode) -> PageNode {
        mailApp(conversation: { conversation($0, form: { PageScopeRig.replyForm($0, box: box) }) })
    }

    static func compose(_ column: PageColumn, thread: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        .landmark("AXApplicationDialog", label: "New message", id: "dialog", [
            column.heading("Dialogword New message"),
            column.field("AXTextField", "To", "team@example.com"),
            column.field("AXTextField", "Subject", "Offsite"),
        ] + thread(column) + [
            column.field("AXTextArea", "Message Body", "Hi all,", focused: true),
            column.button("Send"),
        ])
    }

    static func chatPage(list: (PageColumn) -> PageNode) -> PageNode {
        let left = PageColumn(x: 0), right = PageColumn(x: 500)
        return web([.group([
            list(left),
            .group([
                right.heading("Chatword Bo Example"),
                .group((1...6).map { right.text(about("Line\(two($0)) Bo:", 95)) }),
                .group([right.field("AXTextArea", "Message Bo Example", "", focused: true)]),
            ], id: "chat"),
        ])])
    }

    static func postPage(shown: Bool = true, fake: Int? = nil) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), column = PageColumn(x: 400)
        let upper = shown ? column : PageColumn.above(x: 400)
        return web([
            .landmark("AXLandmarkBanner", [top.text("\(banner) Example Blog")]),
            .landmark("AXLandmarkNavigation", ["Home", "Archive"].map { left.text("\(navigation) \($0)") }),
            .landmark("AXLandmarkMain", id: "main", [
                upper.heading("Postword Choosing a venue"),
                .group((1...10).map { upper.text(about("Para\(two($0))", 140)) }),
                .landmark("AXLandmarkRegion", label: "Comment", [
                    upper.text("Commentform Add a comment"),
                    upper.field("AXTextArea", "Reply", "", focused: true),
                    upper.button("Post"),
                ]),
                .group((1...20).map { number in
                    .group([column.text(about("Comment\(two(number)) Di:", 140))]
                           + (number == fake ? [column.text(fakeBoxLine)] : []))
                }),
            ]),
        ])
    }
}
