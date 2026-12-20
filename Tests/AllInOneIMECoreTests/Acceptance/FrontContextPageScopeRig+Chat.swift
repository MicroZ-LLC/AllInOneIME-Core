import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

extension PageScopeRig {
    static let otherChat = "Otherchat"

    static func chatMessage(_ number: Int, length: Int = 60) -> String { about("Chatmsg\(two(number)) Bo:", length) }

    static func chatMessages(_ count: Int) -> [String] { (1...count).map { "Chatmsg\(two($0))" } }

    static func chatLinks(_ column: PageColumn) -> PageNode {
        column.links((1...12).map { "\(otherChat)\(two($0)) Earlier chat" })
    }

    static func chatOutline(_ column: PageColumn) -> PageNode {
        .group([PageNode(role: "AXOutline", children: (1...6).map {
            PageNode(role: "AXRow", children: [column.text("\(otherChat)\(two($0)) Projects")])
        })])
    }

    static func chatList(_ column: PageColumn, count: Int = 6, length: Int = 60) -> PageNode {
        column.list((1...count).map { chatMessage($0, length: length) })
    }

    static func chatRows(_ column: PageColumn, count: Int = 6, length: Int = 60) -> PageNode {
        .group((1...count).map { PageNode(role: "AXRow", children: [column.text(chatMessage($0, length: length))]) })
    }

    static func chatApp(sidebar: ((PageColumn) -> PageNode)? = { PageScopeRig.chatLinks($0) }, heading: String? = nil,
                        messages: (PageColumn) -> [PageNode] = { [PageScopeRig.chatList($0)] },
                        before: (PageColumn) -> [PageNode] = { _ in [] },
                        after: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        let top = PageColumn(x: 0, y: 50), left = PageColumn(x: 0), right = PageColumn(x: 500)
        let chat = PageNode.group((heading.map { [right.heading($0)] } ?? []) + messages(right) + [
            .group(before(right) + [box(right)] + after(right), id: "composer"),
        ], id: "chat")
        return web([
            .landmark("AXLandmarkBanner", [top.text("\(banner) Example Chat")]),
            .group((sidebar.map { [$0(left)] } ?? []) + [chat], id: "app"),
        ])
    }

    static func shortChatApp(sidebar: ((PageColumn) -> PageNode)? = { PageScopeRig.chatLinks($0) },
                             before: (PageColumn) -> [PageNode] = { _ in [] }) -> PageNode {
        chatApp(sidebar: sidebar, messages: { [PageScopeRig.chatList($0, count: 3, length: 50)] }, before: before)
    }

    enum Bar: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case toolbar = "a toolbar of buttons", group = "a plain group of buttons", list = "an AXList of buttons",
             labelled = "a toolbar of buttons with their words as static text inside them"
        var testDescription: String { rawValue }
    }

    static let barButtons = ["Bold", "Italic", "Strikethrough", "Link", "Bulleted list", "Numbered list", "Code block",
                             "Emoji"]

    static func bar(_ kind: Bar, _ column: PageColumn) -> PageNode {
        let buttons = barButtons.map { column.button($0) }
        switch kind {
        case .toolbar: return PageNode(role: "AXToolbar", children: buttons)
        case .group: return .group(buttons)
        case .list: return PageNode(role: "AXList", children: buttons.map { .group([$0]) })
        case .labelled:
            return PageNode(role: "AXToolbar", children: barButtons.map { words in
                let frame = column.next()
                return PageNode(role: "AXButton", label: words, frame: frame,
                                children: [PageNode(role: "AXStaticText", value: words, frame: frame)])
            })
        }
    }

    enum Line: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case replyingTo = "a \"Replying to Ann Example\" bar with its close button", recipient = "a recipient line",
             hint = "a hint"
        var testDescription: String { rawValue }
    }

    static func line(_ kind: Line, _ column: PageColumn) -> [PageNode] {
        switch kind {
        case .replyingTo: return [.group([column.text("Replying to Ann Example"), column.button("Cancel reply")])]
        case .recipient: return [column.text("To: Ann Example")]
        case .hint: return [column.text("Shift+Enter for a new line")]
        }
    }
}
