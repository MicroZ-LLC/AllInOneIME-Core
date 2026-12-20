import Foundation
import Testing
@testable import AllInOneIMECore

private func filler(_ marker: String, _ count: Int) -> String {
    String((marker + " " + String(repeating: "lorem ipsum dolor sit amet ", count: count / 27 + 1)).prefix(count - 1)) + "."
}

private final class Rows {
    var y: CGFloat = 40
    func next() -> CGRect {
        defer { y += 20 }
        return CGRect(x: 20, y: y, width: 900, height: 16)
    }
}

private let window = CGRect(x: 0, y: 34, width: 1470, height: 922)
private let offScreen = CGRect(x: 20, y: 956, width: 900, height: 0)

private func text(_ words: String, _ rows: Rows) -> PageNode {
    PageNode(role: "AXStaticText", value: words, frame: rows.next())
}

private func hidden(_ words: String) -> PageNode { PageNode(role: "AXStaticText", value: words, frame: offScreen) }

private func group(_ children: [PageNode], subrole: String? = nil, id: String? = nil, role: String = "AXGroup") -> PageNode {
    PageNode(role: role, subrole: subrole, domID: id, children: children)
}

private func box(_ label: String, _ rows: Rows, role: String = "AXTextArea", focused: Bool = true, value: String = "") -> PageNode {
    PageNode(role: role, label: label, value: value, focused: focused, frame: rows.next())
}

private func button(_ label: String, _ rows: Rows) -> PageNode { PageNode(role: "AXButton", label: label, frame: rows.next()) }

private func page(_ children: [PageNode]) -> PageNode { PageNode(role: "AXWebArea", frame: window, children: children) }

private func heading(_ words: String, _ rows: Rows) -> PageNode {
    let frame = rows.next()
    return PageNode(role: "AXHeading", frame: frame, children: [PageNode(role: "AXStaticText", value: words, frame: frame)])
}

private func table(_ cells: [String], _ rows: Rows) -> PageNode {
    group(cells.map { group([group([text($0, rows)], role: "AXCell")], role: "AXRow") }, role: "AXTable")
}

private func context(_ page: PageNode) -> PageContext {
    PageContext.make(page: page, url: "https://mail.example.com/#inbox/1", title: "Re: Quarterly plan - Mail", selection: nil,
                     viewport: window)
}

private func shortMail() -> PageNode {
    let rows = Rows(), left = Rows()
    let banner = group([text("MAIL-BANNER Mail", rows),
                        group([box("Search mail", rows, role: "AXTextField", focused: false), text("SEARCH-OPTIONS", rows)],
                              subrole: "AXLandmarkSearch")],
                       subrole: "AXLandmarkBanner")
    let navigation = group(["Inbox 12", "Starred", "Sent", "Drafts"].map { text("NAV-LABEL \($0)", left) },
                           subrole: "AXLandmarkNavigation")
    let tabs = group([text("MAIL-TABS Primary Promotions Social", left)], subrole: "AXTabPanel")
    let inbox = table((1...30).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, left)
    let form = group([text("REPLY-FORM To: Ann Example, B", rows), text("reply to all", rows), box("Message Body", rows),
                      button("Send", rows)], subrole: "AXLandmarkRegion")
    let message = group([text("MSG-01 from Ann", rows), text(filler("MSG-BODY-01", 110), rows)])
    let mailPane = group([heading("MAIL-SUBJECT Offsite", rows),
                          group([button("Archive", rows), button("Delete", rows), group([message, form], id: "thread")])],
                         id: "mail-pane")
    let main = group([text("MAIL-TOOLBAR 1-50 of 900", rows), tabs, inbox, mailPane], subrole: "AXLandmarkMain")
    return page([group([banner, group([navigation, main])])])
}

private func mail(focused: Bool = true) -> PageNode {
    let rows = Rows()
    let banner = group([text("MAIL-BANNER Mail", rows),
                        group([box("Search mail", rows, role: "AXTextField", focused: false)], subrole: "AXLandmarkSearch")],
                       subrole: "AXLandmarkBanner")
    let navigation = group(["Compose", "Inbox 12", "Starred", "Snoozed", "Sent", "Drafts"].map { text("NAV-LABEL \($0)", rows) },
                           subrole: "AXLandmarkNavigation")
    let inbox = group([group((1...18).map { row in
        group([group([text(filler(String(format: "INBOX-ROW-%02d", row), 360), rows)], role: "AXCell")], role: "AXRow")
    }, role: "AXTable")], subrole: "AXTabPanel")
    var messages = (1...5).map { group([hidden(filler(String(format: "THREAD-MSG-%02d", $0), 900))]) }
    messages += (6...8).map {
        group([text(String(format: "THREAD-MSG-%02d Sender", $0), rows), text(filler(String(format: "THREAD-BODY-%02d", $0), 180), rows)])
    }
    let replyForm = group([text("REPLY-FORM To: Recipient Example, Other", rows), hidden("REPLY-HID"),
                           group([PageNode(role: "AXTextField", label: "Subject", frame: offScreen),
                                  group([group([box("Message Body", rows, focused: focused)])])])],
                          subrole: "AXLandmarkRegion", id: "reply-form")
    let thread = group(messages + [group([replyForm])], id: "thread")
    let threadOuter = group([PageNode(role: "AXHeading", children: [hidden("THREAD-SUBJECT Quarterly plan")]),
                             group([group([thread])], subrole: "AXContentList", role: "AXList")], id: "thread-outer")
    let main = group([group([text("MAIL-TOOLBAR 1-50 of 900", rows)]), inbox, threadOuter], subrole: "AXLandmarkMain", id: "main")
    return page([banner, navigation, group([group([main])])])
}

private func frontText(_ page: PageNode, title: String = "Re: Quarterly plan - Mail", url: String = "https://mail.example.com/#inbox/1",
                       limit: Int = ReplyContext.Limits.message) -> String {
    let context = PageContext.make(page: page, url: url, title: title, selection: nil, viewport: window)
    return FrontContext(app: "Google Chrome", source: .page(context)).text(limit: limit)
}

private func wholePage(_ page: PageNode, title: String = "Re: Quarterly plan - Mail", url: String = "https://mail.example.com/#inbox/1") -> String {
    let visible = PageContext.make(page: page, url: url, title: title, selection: nil, viewport: window).visible ?? ""
    return PageContext.clip([title, url, visible].joined(separator: "\n"), ReplyContext.Limits.message)
}

private func link(_ words: String, _ rows: Rows) -> PageNode {
    let frame = rows.next()
    return PageNode(role: "AXLink", frame: frame, children: [PageNode(role: "AXStaticText", value: words, frame: frame)])
}

private func list(_ items: [PageNode], id: String? = nil) -> PageNode {
    group(items, subrole: "AXContentList", id: id, role: "AXList")
}

private enum Pages {

    static func composeOverInbox() -> PageNode {
        let rows = Rows()
        let inbox = group([group((1...10).map { text(filler(String(format: "INBOX-ROW-%02d", $0), 300), rows) }, role: "AXTable")],
                          subrole: "AXTabPanel")
        let compose = group([text("COMPOSE New Message", rows), box("To", rows, role: "AXTextField", focused: false),
                             box("Subject", rows, role: "AXTextField", focused: false), box("Message Body", rows),
                             button("Send", rows)], subrole: "AXApplicationDialog", id: "compose")
        return page([group([text("NAV-LABEL Inbox", rows)], subrole: "AXLandmarkNavigation"),
                     group([inbox], subrole: "AXLandmarkMain"), compose])
    }

    static func tabbedDialog() -> PageNode {
        let rows = Rows()
        let tabbed = group([group([text("DIALOG-TAB Options", rows)], subrole: "AXTabPanel"),
                            group([text("DIALOG-NOTE Your note", rows), box("Note", rows)])],
                           subrole: "AXApplicationDialog", id: "dialog")
        return page([group([text(filler("PAGE-BEHIND", 400), rows)], subrole: "AXLandmarkMain"), tabbed])
    }

    static func forumWithHelp() -> PageNode {
        let rows = Rows()
        let posts = (1...6).map { group([text(String(format: "POST-%02d Author", $0), rows), text(filler(String(format: "POST-BODY-%02d", $0), 200), rows)]) }
        let form = group([text(filler("HELP-TEXT", 300), rows), box("Reply", rows), button("Post reply", rows)],
                         subrole: "AXLandmarkForm", id: "reply")
        let main = group([PageNode(role: "AXHeading", children: [text("FORUM-TOPIC How to tune the widget", rows)]),
                          group(posts, subrole: "AXContentList", role: "AXList"), form], subrole: "AXLandmarkMain", id: "main")
        return page([group([text("FORUM-SITE Example Forum", rows)], subrole: "AXLandmarkBanner"),
                     group((1...4).map { text("NAV-LABEL Category \($0)", rows) }, subrole: "AXLandmarkNavigation"),
                     main,
                     group((1...4).map { text("SIDEBAR-RELATED Topic \($0)", rows) }, subrole: "AXLandmarkComplementary"),
                     group([text("FOOTER-LINKS About Terms Privacy", rows)], subrole: "AXLandmarkContentInfo")])
    }

    static func issueBesideSidebar() -> PageNode {
        let rows = Rows()
        let sidebar = group((1...3).map { text("SIDEBAR-NAV \($0)", rows) }, subrole: "AXLandmarkNavigation")
        let comments = group((1...4).map { text(filler(String(format: "COMMENT-%02d", $0), 150), rows) })
        let content = group([PageNode(role: "AXHeading", children: [text("ISSUE-TITLE Widget breaks", rows)]), comments,
                             group([text("Leave a comment", rows), box("Comment", rows)])], id: "content")
        return page([group([sidebar, content], id: "app")])
    }

    static func chatBesideSidebar() -> PageNode {
        let rows = Rows()
        let sidebar = group([group((1...20).map { text(filler(String(format: "OTHER-CHAT-%02d", $0), 70), rows) }, role: "AXList")])
        let messages = group((1...10).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 90), rows) }, subrole: "AXContentList", role: "AXList")
        let pane = group([text("CHAT-NAME project", rows), messages, group([box("Message project", rows)])], id: "pane")
        return page([group([sidebar, pane])])
    }

    static func editorInFrame() -> PageNode {
        let rows = Rows()
        let chrome = group([text("DOC-TITLE Untitled document", rows), text("File Edit View Insert Format Tools", rows),
                            button("Bold", rows), text(filler("DOC-RULER", 120), rows)], subrole: "AXLandmarkBanner")
        return page([chrome, group([group([])]), PageNode(role: "AXWebArea", children: [group([box("Document content", rows)])])])
    }

    static func longThread() -> PageNode {
        let rows = Rows()
        let messages = group((1...36).map { text(filler(String(format: "LONG-MSG-%02d", $0), 140), rows) }, subrole: "AXContentList", role: "AXList")
        return page([group([messages, group([box("Reply", rows)])], id: "pane"),
                     group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary")])
    }

    static func commentsRegion() -> PageNode {
        let rows = Rows()
        let comments = group((1...4).map { text(filler(String(format: "COMMENT-%02d", $0), 150), rows) }, subrole: "AXContentList", role: "AXList")
        let section = group([comments, group([box("Add a comment", rows)])], subrole: "AXLandmarkRegion", id: "comments")
        let main = group([text(filler("ARTICLE-TEXT", 500), rows), section], subrole: "AXLandmarkMain", id: "main")
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"), main])
    }

    static func helpRegion() -> PageNode {
        let rows = Rows()
        let form = group([text(filler("HELP-TEXT", 300), rows), box("Reply", rows)], subrole: "AXLandmarkRegion", id: "form")
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"),
                     group([group((1...4).map { text(filler(String(format: "POST-%02d", $0), 150), rows) }), form],
                           subrole: "AXLandmarkMain", id: "main")])
    }

    static func tableInAMessage() -> PageNode {
        let rows = Rows()
        let table = group([group([text(filler("MSG-TABLE-CELL", 120), rows)], role: "AXRow")], role: "AXTable")
        let thread = group([group([text(filler("MSG-01", 200), rows), table]), group([box("Reply", rows)])], id: "thread")
        let inbox = group([group([text(filler("INBOX-ROW-01", 3000), rows)], role: "AXTable")], subrole: "AXTabPanel")
        return page([group([inbox, thread], subrole: "AXLandmarkMain")])
    }

    static func shortTableBeside() -> PageNode {
        let rows = Rows()
        let inbox = group((1...2).map { group([text(filler("INBOX-ROW-0\($0)", 60), rows)], role: "AXRow") }, role: "AXTable")
        let thread = group([group((1...3).map { text(filler("MSG-0\($0)", 200), rows) }), group([box("Reply", rows)])], id: "thread")
        return page([group([inbox, group([thread], id: "thread-outer")], subrole: "AXLandmarkMain")])
    }

    static func composeRegionBesidePanes() -> PageNode {
        let rows = Rows()
        let navigation = group((1...4).map { text("NAV-LABEL \($0)", rows) }, subrole: "AXLandmarkNavigation")
        let main = group([group([text(filler("INBOX-ROW-01", 600), rows)], role: "AXTable")], subrole: "AXLandmarkMain")
        let compose = group([text("COMPOSE New Message", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        return page([group([navigation, main, group([compose], id: "compose")])])
    }

    static func conversationRegion() -> PageNode {
        let rows = Rows()
        let messages = group((1...10).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 200), rows) }, role: "AXList")
        let region = group([messages, group([box("Message", rows)])], subrole: "AXLandmarkRegion", id: "conversation")
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"),
                     group((1...4).map { text("NAV-LABEL \($0)", rows) }, subrole: "AXLandmarkNavigation"), region])
    }

    static func conversationRegionInMain() -> PageNode {
        let rows = Rows()
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"),
                     group((1...4).map { text("NAV-LABEL \($0)", rows) }, subrole: "AXLandmarkNavigation"),
                     group([heading("CHAT-NAME project", rows),
                            group([group((1...8).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 200), rows) },
                                         role: "AXList"),
                                   group([box("Message", rows)])], subrole: "AXLandmarkRegion")],
                           subrole: "AXLandmarkMain", id: "main")])
    }

    static func chatsNavigation(_ rows: Rows) -> PageNode {
        group((1...12).map { text(filler(String(format: "OTHER-CHAT-%02d", $0), 60), rows) }, subrole: "AXLandmarkNavigation")
    }

    static func newChatBesideNavigation() -> PageNode {
        let rows = Rows()
        let navigation = chatsNavigation(rows)
        return page([navigation, group([heading("CHAT-NAME New chat", rows), group([box("Ask anything", rows)])], id: "chat-pane")])
    }

    static func newChatScrolledAway() -> PageNode {
        page([chatsNavigation(Rows()), group([group([PageNode(role: "AXTextArea", label: "Ask", focused: true, frame: offScreen)])])])
    }

    static func tableBeforeShortThread() -> PageNode {
        let rows = Rows()
        let inbox = table((1...15).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, rows)
        let thread = group([text(filler("MSG-01", 150), rows), group([box("Reply", rows)])], id: "thread")
        return page([group([inbox, thread])])
    }

    static func detailsBesideMessages() -> PageNode {
        let rows = Rows()
        let messages = group((1...6).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 160), rows) }, role: "AXList")
        let details = group([text("DETAILS-PANE Members: Ann, Bo, Cy", rows), text(filler("DETAILS-FILES", 300), rows)],
                            subrole: "AXLandmarkComplementary")
        let conversation = group([messages, group([box("Message", rows)]), details], id: "conversation")
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"), conversation])
    }

    static func layoutTableMail() -> PageNode {
        let rows = Rows()
        let first = group([text("MSG-01 from Ann", rows),
                           group([text(filler("MSG-BODY-01", 80), rows), table(["LAYOUT-CELL-A venue 4,200", "LAYOUT-CELL-B hill"], rows),
                                  text("AFTER-TABLE by Friday", rows)])])
        let second = group([text("MSG-02 from Bo", rows), table([filler("TABLE-ONLY-BODY", 150), "SIGNOFF-02 Best"], rows)])
        let form = group([text("REPLY-FORM To: Ann", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        let thread = group([first, second, form], id: "thread")
        let inbox = group([table((1...20).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, Rows())], subrole: "AXTabPanel")
        return page([group([inbox, group([heading("MAIL-SUBJECT Venues", rows), thread], id: "mail")],
                           subrole: "AXLandmarkMain")])
    }

    static func shortThreadWithSubject() -> PageNode {
        let rows = Rows()
        let thread = group([group([text(filler("MSG-01", 210), rows)]),
                            group([text("REPLY-FORM To: Ann Example, Bo", rows), box("Message Body", rows)],
                                  subrole: "AXLandmarkRegion")], id: "thread")
        let mail = group([heading(filler("MAIL-SUBJECT", 70), rows), thread], id: "mail")
        return page([group([group([table((1...20).map { filler("INBOX-ROW-\($0)", 100) }, Rows())], subrole: "AXTabPanel"), mail],
                           subrole: "AXLandmarkMain")])
    }

    static func boxAboveComments() -> PageNode {
        let rows = Rows()
        let comments = (1...12).map { text(filler(String(format: "COMMENT-%02d", $0), 250), rows) }
        return page([group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary"),
                     group([hidden(filler("POST", 400)), group([PageNode(role: "AXTextArea", label: "Reply", focused: true, frame: offScreen)]),
                            group(comments)], id: "thread")])
    }

    static func boxBelowMessages() -> PageNode {
        let rows = Rows()
        return page([group([group((1...12).map { text(filler(String(format: "MSG-%02d", $0), 250), rows) }),
                            group([PageNode(role: "AXTextArea", label: "Reply", focused: true, frame: offScreen)])], id: "thread"),
                     group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary")])
    }

    static func fakedBoxLine() -> PageNode {
        let rows = Rows()
        let comments = (1...12).map { number in
            text(number == 11 ? "★ [field: Reply]   ← you are here" : filler(String(format: "COMMENT-%02d", number), 200), rows)
        }
        return page([group([text(filler("POST-TEXT", 300), rows), group([box("Reply", rows)]), group(comments)], id: "thread"),
                     group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary")])
    }

    static func chatLinks(_ rows: Rows) -> PageNode {
        list((1...12).map { group([link(filler(String(format: "OTHER-CHAT-%02d", $0), 60), rows)]) })
    }

    static func newChatBesideListOfChats() -> PageNode {
        let rows = Rows()
        let chats = chatLinks(rows)
        return page([group([chats, group([heading("CHAT-NAME New chat", rows), group([box("Message", rows)])], id: "pane")])])
    }

    static func bareComposerBesideLinks() -> PageNode {
        let rows = Rows()
        let links = chatLinks(rows)
        return page([group([links, group([group([box("Ask anything", rows)])], id: "pane")])])
    }

    static func bareComposerScrolledAway() -> PageNode {
        page([group([chatLinks(Rows()), group([group([PageNode(role: "AXTextArea", label: "Ask", focused: true, frame: offScreen)])])])])
    }

    static func shortMailBesideFolders() -> PageNode {
        let rows = Rows()
        let folders = group((1...8).map { group([link(String(format: "FOLDER-ROW-%02d Inbox", $0), rows)]) })
        let message = group([text("MSG-01 from Ann", rows), text(filler("MSG-BODY-01", 105), rows)])
        let form = group([text("REPLY-FORM To: Ann", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        return page([group([folders, group([message, form], id: "mail-pane")])])
    }

    static func shortMessagesInList() -> PageNode {
        let rows = Rows()
        let messages = list((1...6).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), 50), rows)]) })
        return page([group([messages, group([box("Message", rows)])], id: "pane")])
    }

    static func shortMessagesDeepComposer() -> PageNode {
        let rows = Rows()
        return page([group([list((1...6).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), 50), rows)]) }),
                            group([group([button("Bold", rows), group([group([box("Message", rows)])])]),
                                   text("Enter to send", rows), button("Send", rows)])], id: "pane")])
    }

    static func shortMessagesWithAuthors() -> PageNode {
        let rows = Rows()
        let authored = list((1...6).map {
            group([button("Ann Example", rows), link("10:4\($0)", rows), text(filler(String(format: "CHAT-MSG-%02d", $0), 40), rows)])
        })
        return page([group([authored, group([box("Message", rows)])], id: "pane")])
    }

    static func shortMessagesBesideChats(_ count: Int, _ length: Int) -> PageNode {
        let rows = Rows()
        let chats = list((1...count).map { group([text(filler(String(format: "OTHER-%02d", $0), length), rows)]) })
        let messages = list((1...6).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), 50), rows)]) })
        return page([group([chats, group([messages, group([box("Message", rows)])], id: "pane")])])
    }

    static func forumWithShortHelp() -> PageNode {
        let rows = Rows()
        let posts = list((1...4).map { group([text(filler(String(format: "POST-%02d", $0), 150), rows)]) })
        let form = group([text(filler("HELP-TEXT", 100), rows), box("Reply", rows), button("Post reply", rows)],
                         subrole: "AXLandmarkForm")
        return page([group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"),
                     group([heading("FORUM-TOPIC Widgets", rows), posts, form], subrole: "AXLandmarkMain", id: "main")])
    }

    static func receiptMail() -> PageNode {
        let rows = Rows()
        let receipt = group([text("MSG-01 from Shop", rows), table((1...6).map { "RECEIPT-ROW-0\($0) item 4.00" }, rows)])
        let reply = group([text("MSG-02 from Ann", rows), text(filler("MSG-BODY-02", 60), rows)])
        let form = group([text("REPLY-FORM To: Shop", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        let mail = group([heading("MAIL-SUBJECT Your order", rows), group([receipt, reply, form], id: "thread")], id: "mail")
        let inbox = group([table((1...20).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, Rows())], subrole: "AXTabPanel")
        return page([group([inbox, mail], subrole: "AXLandmarkMain")])
    }

    static func postWithCommentsAfter() -> PageNode {
        let rows = Rows()
        let comments = list((1...6).map { group([text(filler(String(format: "COMMENT-%02d", $0), 60), rows)]) })
        return page([group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary"),
                     group([text(filler("POST-TEXT", 300), rows), group([box("Reply", rows)]), comments], id: "thread")])
    }

    static func drawerBesideMain() -> PageNode {
        let rows = Rows()
        let main = group([group((1...6).map { text(filler(String(format: "POST-%02d", $0), 250), rows) }),
                          group([text("RELATED Other topics", rows)], subrole: "AXLandmarkComplementary")],
                         subrole: "AXLandmarkMain")
        let drawer = group([group([box("Reply", rows)])], id: "drawer")
        return page([group([text("SITE-BANNER Example", rows)], subrole: "AXLandmarkBanner"),
                     group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"), main, drawer])
    }

    static func drawerWithItsOwnChat() -> PageNode {
        let rows = Rows()
        let chatDrawer = group([group((1...3).map { text(filler(String(format: "DRAWER-MSG-%02d", $0), 100), rows) }),
                                group([box("Reply", rows)])], id: "drawer")
        return page([group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"),
                     group([text(filler("POST-01", 1500), rows)], subrole: "AXLandmarkMain"), chatDrawer])
    }

    static func newsletterMail() -> PageNode {
        let rows = Rows()
        let newsletter = group([group([text("NEWSLETTER-HEADER Acme news", rows)], subrole: "AXLandmarkBanner"),
                                text(filler("MSG-BODY-01", 150), rows),
                                group([link("NEWSLETTER-NAV Shop", rows)], subrole: "AXLandmarkNavigation"),
                                group([text("NEWSLETTER-FOOTER Unsubscribe", rows)], subrole: "AXLandmarkContentInfo")])
        let first = group([text("MSG-01 from Acme", rows), newsletter])
        let second = group([text("MSG-02 from Bo", rows), text(filler("MSG-BODY-02", 60), rows)])
        let form = group([text("REPLY-FORM To: Acme", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        let mail = group([heading("MAIL-SUBJECT Spring sale", rows), group([first, second, form], id: "thread")], id: "mail")
        let inbox = group([table((1...20).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, Rows())], subrole: "AXTabPanel")
        return page([group([inbox, mail], subrole: "AXLandmarkMain")])
    }

    static func detailsWrapperBesideMessages() -> PageNode {
        let rows = Rows()
        let details = group([group([group([text("DETAILS-PANE Members", rows), text(filler("DETAILS-FILES", 200), rows)],
                                          subrole: "AXLandmarkComplementary")])])
        let messages = group((1...4).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 150), rows) })
        let conversation = group([messages, group([box("Message", rows)]), details], id: "conversation")
        return page([group([text("SITE-BANNER", rows)], subrole: "AXLandmarkBanner"), conversation])
    }

    static func siteHeaderInConversation() -> PageNode {
        let rows = Rows()
        let header = group([text("SITE-NAME Example", rows),
                            group((1...4).map { link("NAV-LINK \($0)", rows) }, subrole: "AXLandmarkNavigation")])
        return page([group([header, group((1...4).map { text(filler(String(format: "CHAT-MSG-%02d", $0), 150), rows) }),
                            group([box("Message", rows)])], id: "conversation")])
    }

    static func commentWidgetInFrame() -> PageNode {
        let rows = Rows()
        let widget = PageNode(role: "AXWebArea", domID: "widget", children: [
            heading("WIDGET-COMMENTS 2 comments", rows),
            group([text(filler("WIDGET-COMMENT-1", 60), rows), text(filler("WIDGET-COMMENT-2", 60), rows)]),
            group([box("Add a comment", rows)]),
        ])
        return page([group([text(filler("ARTICLE-TEXT", 1500), rows)]), widget])
    }

    static func bar(_ role: String, _ rows: Rows) -> PageNode {
        group(["Bold", "Italic", "Strike", "Link", "Code", "Quote", "Bulleted list", "Numbered list"].map { button($0, rows) },
              role: role)
    }

    static func barBeforeTheBox(_ role: String) -> PageNode {
        let rows = Rows()
        let messages = list((1...5).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), 160), rows)]) })
        return page([group([messages, group([bar(role, rows), box("Message", rows)])], id: "chat")])
    }

    static func drawerWithBar(_ role: String) -> PageNode {
        let rows = Rows()
        let main = group([group((1...6).map { text(filler(String(format: "POST-%02d", $0), 250), rows) })], subrole: "AXLandmarkMain")
        let drawer = group([group([bar(role, rows), box("Reply", rows)])], id: "drawer")
        return page([group([text("SITE-BANNER Example", rows)], subrole: "AXLandmarkBanner"),
                     group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"), main, drawer])
    }

    static func dialogWithBar(_ role: String) -> PageNode {
        let rows = Rows()
        let dialog = group([heading("COMPOSE New message", rows), box("To", rows, role: "AXTextField", focused: false),
                            group([bar(role, rows), box("Message Body", rows)])],
                           subrole: "AXApplicationDialog", id: "dialog")
        return page([group([text(filler("PAGE-BEHIND", 400), rows)], subrole: "AXLandmarkMain"), dialog])
    }

    static func lineBeforeTheBox(_ line: String, _ length: Int) -> PageNode {
        let rows = Rows()
        let messages = list((1...6).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), length), rows)]) })
        return page([group([messages, group([text(line, rows), box("Message", rows)])], id: "chat")])
    }

    static func sidebarOfChats(_ rows: Rows) -> PageNode {
        list((1...12).map { group([link(String(format: "OTHER-CHAT-%02d Earlier chat", $0), rows)]) })
    }

    static func threeMessages(_ length: Int, _ rows: Rows) -> PageNode {
        list((1...3).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), length), rows)]) })
    }

    static func lineBesideSidebarAround(_ line: String, _ length: Int) -> PageNode {
        let rows = Rows()
        return page([group([sidebarOfChats(rows),
                            group([threeMessages(length, rows), group([text(line, rows), box("Message", rows)])], id: "chat")])])
    }

    static func lineBesideSidebarWithin(_ line: String) -> PageNode {
        let rows = Rows()
        return page([group([sidebarOfChats(rows), threeMessages(100, rows), group([text(line, rows), box("Message", rows)])],
                           id: "chat")])
    }

    static func shortListBesidePane() -> PageNode {
        let rows = Rows()
        let chats = list((1...5).map { group([text(filler(String(format: "OTHER-CHAT-%02d", $0), 30), rows)]) })
        return page([group([chats, group([heading("CHAT-NAME New chat", rows), group([box("Message", rows)])], id: "pane")])])
    }

    static func newChatBeforeSidebar() -> PageNode {
        let rows = Rows()
        let chats = sidebarOfChats(rows)
        return page([group([group([heading("CHAT-NAME New chat", rows), group([box("Ask anything", rows)])], id: "pane"), chats])])
    }

    static func shortMailBeforeFolders() -> PageNode {
        let rows = Rows()
        let folders = group((1...8).map { group([link(String(format: "FOLDER-ROW-%02d Inbox", $0), rows)]) })
        let message = group([text("MSG-01 from Ann", rows), text(filler("MSG-BODY-01", 105), rows)])
        let form = group([text("REPLY-FORM To: Ann", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        return page([group([group([message, form], id: "mail-pane"), folders])])
    }

    static func mailListInRegion(_ count: Int) -> PageNode {
        let rows = Rows()
        let inbox = list((1...12).map {
            group([link(String(format: "INBOX-ROW-%02d Ann Example: Lunch on Friday?", $0), rows), text("10:4\($0 % 10)", rows)])
        })
        let messages = (1...count).map { group([text("MSG-0\($0) from Ann", rows), text(filler("MSG-BODY-0\($0)", 120), rows)]) }
        let mail = group([heading("MAIL-SUBJECT Lunch", rows)] + messages + [group([text("To: Ann", rows), box("Message Body", rows)])],
                         id: "mail")
        return page([group([text("NAV-LABEL Inbox", rows)], subrole: "AXLandmarkNavigation"),
                     group([inbox, mail], subrole: "AXLandmarkRegion")])
    }

    static func tableNestedInMain() -> PageNode {
        let rows = Rows()
        let inbox = group([text("MAIL-TOOLBAR 1–50 of 900", rows), table((1...10).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, rows)])
        let posts = group((1...6).map { text(filler(String(format: "POST-%02d", $0), 250), rows) })
        return page([group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"),
                     group([group([inbox]), posts], subrole: "AXLandmarkMain"), group([group([box("Reply", rows)])], id: "drawer")])
    }

    static func postStraightInPage(_ length: Int) -> PageNode {
        let rows = Rows()
        let form = group([text("COMMENT-FORM Add a comment", rows), box("Comment", rows)], subrole: "AXLandmarkForm", id: "form")
        return page([group([text("SITE-BANNER Example Blog", rows)], subrole: "AXLandmarkBanner"),
                     group([link("NAV-LINK Home", rows), link("NAV-LINK Archive", rows)], subrole: "AXLandmarkNavigation"),
                     heading("POST-TITLE Choosing a venue", rows), text(filler("POST-BODY", length), rows), form,
                     group([text("FOOTER-LINKS About", rows)], subrole: "AXLandmarkContentInfo")])
    }

    static func dialogThread(_ rows: Rows) -> PageNode {
        group((1...3).map { text(filler(String(format: "DIALOG-MSG-%02d", $0), 150), rows) }
              + [group([text("REPLY-FORM To: Ann", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")])
    }

    static func behindDialog() -> PageNode { group([text(filler("PAGE-BEHIND", 300), Rows())], subrole: "AXLandmarkMain") }

    static func dialogQuoting() -> PageNode {
        let rows = Rows()
        let dialog = group([text(filler("QUOTED-ORIGINAL", 500), rows), dialogThread(rows)], subrole: "AXApplicationDialog", id: "dialog")
        return page([behindDialog(), dialog])
    }

    static func dialogWithPane() -> PageNode {
        let rows = Rows()
        let dialog = group([heading("DIALOG-TITLE Reply to all", rows),
                            group([group([text(filler("DIALOG-SIDE people", 250), rows)], subrole: "AXLandmarkComplementary"),
                                   dialogThread(rows)])],
                           subrole: "AXApplicationDialog", id: "dialog")
        return page([behindDialog(), dialog])
    }

    static func dialogWithLinks() -> PageNode {
        let rows = Rows()
        let dialog = group([heading("DIALOG-TITLE Share", rows),
                            group([list((1...12).map { group([link(String(format: "PEOPLE-LINK-%02d Ann", $0), rows)]) }),
                                   group([text("Add a message", rows), box("Message", rows)])])],
                           subrole: "AXApplicationDialog", id: "dialog")
        return page([behindDialog(), dialog])
    }

    static func mainOfPosts(_ rows: Rows) -> PageNode {
        group([group((1...6).map { text(filler(String(format: "POST-%02d", $0), 250), rows) })], subrole: "AXLandmarkMain")
    }

    static func widgetBesideMain() -> PageNode {
        let rows = Rows()
        let widget = group([heading("SUPPORT-CHAT Chat with us", rows), group([box("Type your message", rows)])], id: "widget")
        return page([group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"), mainOfPosts(rows), widget])
    }

    static func composerBeforeMain() -> PageNode {
        let rows = Rows()
        return page([group([group([box("Reply", rows)])], id: "drawer"),
                     group([text("NAV-LABEL Home", rows)], subrole: "AXLandmarkNavigation"), mainOfPosts(rows)])
    }
}

struct PageScopeTests {

    @Test func thePagesVisibleTextIsTheInboxBeforeTheThread() {
        let visible = PageContext.make(page: mail(focused: false), url: "u", title: "t", selection: nil, viewport: window).visible
        #expect(visible?.contains("INBOX-ROW-01") == true && visible?.contains("NAV-LABEL") == true)
        #expect(visible?.contains("THREAD-BODY-08") == false)
        let context = PageContext.make(page: mail(), url: "u", title: "t", selection: nil, viewport: window)
        #expect(context.visible == nil)
        let layers = context.layers().joined()
        #expect(context.thread?.contains("THREAD-BODY-08") == true && layers.contains("THREAD-BODY-08"))
        #expect(!layers.contains("INBOX-ROW") && !layers.contains("NAV-LABEL"))
    }

    @Test func aReplyBoxTakesItsThreadOnly() {
        let sent = frontText(mail())
        #expect(sent.hasPrefix("Re: Quarterly plan - Mail\nhttps://mail.example.com/#inbox/1\nTHREAD-MSG-06 Sender\n"))
        for part in ["THREAD-BODY-06", "THREAD-MSG-08 Sender", "THREAD-BODY-08", "REPLY-FORM", "★ [field: Message Body]"] {
            #expect(sent.contains(part), "\(part)")
        }
        for part in ["INBOX-ROW", "NAV-LABEL", "MAIL-BANNER", "Search mail", "MAIL-TOOLBAR", "THREAD-MSG-01", "THREAD-SUBJECT"] {
            #expect(!sent.contains(part), "\(part)")
        }
    }

    @Test func noFocusInThePageIsTheWholeVisiblePage() {
        let sent = frontText(mail(focused: false))
        #expect(sent == wholePage(mail(focused: false)))
        #expect(sent.contains("MAIL-BANNER") && sent.contains("INBOX-ROW-01") && !sent.contains("THREAD-BODY-08"))
    }

    @Test func aComposeDialogIsItself() {
        let sent = frontText(Pages.composeOverInbox())
        #expect(sent.contains("COMPOSE New Message") && sent.contains("[field: To]") && !sent.contains("[button: Send]"))
        #expect(!sent.contains("INBOX-ROW") && !sent.contains("NAV-LABEL"))
        let behind = Pages.tabbedDialog()
        #expect(PageContext.threadScope(in: behind, viewport: window)?.domID == "dialog")
        #expect(frontText(behind).contains("DIALOG-NOTE") && !frontText(behind).contains("PAGE-BEHIND"))
        #expect(!frontText(behind).contains("DIALOG-TAB"))
    }

    @Test func aForumReplyTakesThePostsNotOnlyItsFormsHelp() {
        let sent = frontText(Pages.forumWithHelp())
        for part in ["FORUM-TOPIC", "POST-01 Author", "POST-BODY-06", "HELP-TEXT", "★ [field: Reply]"] { #expect(sent.contains(part), "\(part)") }
        for part in ["FORUM-SITE", "NAV-LABEL", "SIDEBAR-RELATED", "FOOTER-LINKS"] { #expect(!sent.contains(part), "\(part)") }
    }

    @Test func aSidebarNavigationBesideTheContentStaysOut() {
        let sent = frontText(Pages.issueBesideSidebar())
        #expect(sent.contains("ISSUE-TITLE") && sent.contains("COMMENT-04") && sent.contains("★ [field: Comment]"))
        #expect(!sent.contains("SIDEBAR-NAV"))
    }

    @Test func aChatWebAppTakesThePaneNotTheSidebar() {
        let sent = frontText(Pages.chatBesideSidebar())
        #expect(sent.contains("CHAT-NAME") && sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-10"))
        #expect(!sent.contains("OTHER-CHAT"))
    }

    @Test func aDocumentEditorInAFrameIsItsFrame() {
        let inFrame = Pages.editorInFrame()
        #expect(frontText(inFrame) == "Re: Quarterly plan - Mail\nhttps://mail.example.com/#inbox/1\n★ [field: Document content]   ← you are here")
        #expect(!frontText(inFrame).contains("DOC-TITLE") && context(inFrame).threadPane)
        let rows2 = Rows()
        let inPage = page([group([text("DOC-TITLE Untitled document", rows2), text("File Edit View", rows2)]),
                           group([group([box("Document content", rows2)])])])
        #expect(frontText(inPage) == wholePage(inPage) && frontText(inPage).contains("File Edit View"))
    }

    @Test func aSearchBoxIsTheWholePage() {
        for role in ["AXTextField", "AXComboBox", "AXTextArea"] {
            let rows = Rows()
            let search = group([box("Search", rows, role: role)], subrole: "AXLandmarkSearch")
            let results = group((1...8).map { text(filler(String(format: "RESULT-%02d", $0), 150), rows) }, subrole: "AXLandmarkMain")
            let searching = page([group([text("SITE-BANNER Example", rows), search], subrole: "AXLandmarkBanner"), results])
            #expect(frontText(searching) == wholePage(searching) && frontText(searching).contains("SITE-BANNER"), "\(role)")
        }
        let rows = Rows()
        let line = page([group([group((1...4).map { text(filler("POST-\($0)", 150), rows) }), box("Comment", rows, role: "AXTextField")]),
                         group([text("SIDEBAR-RELATED", rows)], subrole: "AXLandmarkComplementary")])
        #expect(frontText(line) == wholePage(line) && frontText(line).contains("SIDEBAR-RELATED"))
    }

    @Test func aLongThreadKeepsItsEnd() {
        let pane = Pages.longThread()
        for limit in [FrontContext.limit(.bedrock), FrontContext.limit(.apple)] {
            let sent = frontText(pane, title: "Long thread", url: "https://chat.example.com/c/1", limit: limit)
            #expect(sent.count <= limit)
            #expect(sent.hasPrefix("Long thread\nhttps://chat.example.com/c/1\n"))
            #expect(sent.hasSuffix("★ [field: Reply]   ← you are here") && sent.contains("LONG-MSG-36"))
            #expect(!sent.contains("LONG-MSG-01") && !sent.contains("SIDEBAR-RELATED"))
        }
        let thread = frontText(pane, limit: .max)
        #expect(thread.count <= "Re: Quarterly plan - Mail\nhttps://mail.example.com/#inbox/1\n".count + PageContext.Limits.visible)
    }

    @Test func theLevelTaken() {
        #expect(PageContext.threadScope(in: mail(), viewport: window)?.domID == "thread-outer")
        #expect(PageContext.threadScope(in: mail(focused: false), viewport: window) == nil)
        #expect(PageContext.threadScope(in: mail(), viewport: nil)?.domID == "thread-outer")
    }

    @Test func aRegionHoldingTheCommentsAndTheBox() {
        let article = Pages.commentsRegion()
        #expect(PageContext.threadScope(in: article, viewport: window)?.domID == "comments")
        let sent = frontText(article)
        #expect(sent.contains("COMMENT-01") && sent.contains("COMMENT-04") && !sent.contains("ARTICLE-TEXT") && !sent.contains("SITE-BANNER"))
        let topic = Pages.helpRegion()
        #expect(PageContext.threadScope(in: topic, viewport: window)?.domID == "main")
        #expect(frontText(topic).contains("POST-01") && frontText(topic).contains("HELP-TEXT"))
    }

    @Test func aTableInAMessageIsTheThreads() {
        let mailPage = Pages.tableInAMessage()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "thread")
        #expect(frontText(mailPage).contains("MSG-TABLE-CELL") && !frontText(mailPage).contains("INBOX-ROW"))
    }

    @Test func aBoxAboveTheCommentsKeepsWhatIsNearest() {
        let lines = ["HEADER", "POST", "★ [field: Reply]   ← you are here"] + (1...50).map { "COMMENT \($0) " + filler("c", 80) }
        let near = PageContext.nearBox(lines, box: 2..<3, limit: 1000), kept = near.lines.joined(separator: "\n")
        #expect(kept.count <= 1000 && kept.hasPrefix("HEADER\nPOST\n★ [field: Reply]") && kept.contains("COMMENT 1 "))
        #expect(!kept.contains("COMMENT 50 ") && near.box == 2..<3)
        #expect(PageContext.nearBox(["a", "b"], box: 1..<2, limit: 10).lines == ["a", "b"])
        let hundred = (1...100).map { "line \($0)" }
        let last = PageContext.nearBox(hundred, box: 100..<100, limit: 30)
        #expect(last.lines.last == "line 100" && last.lines.joined(separator: "\n").count <= 30 && last.box == last.lines.count..<last.lines.count)
        #expect(PageContext.nearBox(hundred, box: 0..<0, limit: 30).lines.first == "line 1")
    }

    @Test func aShortTableBesideTheThreadStaysOut() {
        let mailPage = Pages.shortTableBeside()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "thread-outer")
        #expect(frontText(mailPage).contains("MSG-03") && !frontText(mailPage).contains("INBOX-ROW"))
    }

    @Test func aBoxBesideThePanesIsItsOwnPane() {
        let mailPage = Pages.composeRegionBesidePanes()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "compose")
        let sent = frontText(mailPage)
        #expect(sent.contains("COMPOSE New Message") && sent.contains("★ [field: Message Body]"))
        #expect(!sent.contains("NAV-LABEL") && !sent.contains("INBOX-ROW"))
    }

    @Test func aShortMailTakesItsPaneOnly() {
        #expect(PageContext.threadScope(in: shortMail(), viewport: window)?.domID == "mail-pane")
        let sent = frontText(shortMail())
        for part in ["MAIL-SUBJECT", "MSG-01 from Ann", "MSG-BODY-01", "REPLY-FORM", "★ [field: Message Body]"] {
            #expect(sent.contains(part), "\(part)")
        }
        for part in ["INBOX-ROW", "MAIL-TABS", "MAIL-TOOLBAR", "NAV-LABEL", "MAIL-BANNER", "Search mail", "SEARCH-OPTIONS"] {
            #expect(!sent.contains(part), "\(part)")
        }
    }

    @Test func aConversationInARegionTakesItsMessages() {
        let beside = Pages.conversationRegion()
        #expect(PageContext.threadScope(in: beside, viewport: window)?.domID == "conversation")
        let sent = frontText(beside)
        #expect(sent.contains("CHAT-MSG-10") && sent.contains("★ [field: Message]"))
        #expect(!sent.contains("NAV-LABEL") && !sent.contains("SITE-BANNER"))
        let inMain = Pages.conversationRegionInMain()
        #expect(PageContext.threadScope(in: inMain, viewport: window)?.domID == "main")
        let sent2 = frontText(inMain)
        #expect(sent2.contains("CHAT-NAME") && sent2.contains("CHAT-MSG-08") && !sent2.contains("NAV-LABEL"))
    }

    @Test func aNewChatTakesItsPane() {
        let chat = Pages.newChatBesideNavigation()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat-pane")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-NAME New chat") && sent.contains("★ [field: Ask anything]") && !sent.contains("OTHER-CHAT"))
        let read = context(Pages.newChatScrolledAway())
        #expect(read.thread == nil && read.visible == nil && !read.layers().joined().contains("OTHER-CHAT"))
        #expect(FrontContext(app: "Google Chrome", source: .page(read)).isEmpty)
    }

    @Test func aTableBeforeAShortThreadStaysOut() {
        let mailPage = Pages.tableBeforeShortThread()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "thread")
        let sent = frontText(mailPage)
        #expect(sent.contains("MSG-01") && sent.contains("★ [field: Reply]") && !sent.contains("INBOX-ROW"))
    }

    @Test func aPaneBesideTheMessagesIsCutOut() {
        let chat = Pages.detailsBesideMessages()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "conversation")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-06") && sent.contains("★ [field: Message]"))
        #expect(!sent.contains("DETAILS") && !sent.contains("SITE-BANNER"))
    }

    @Test func aLayoutTableInAnEarlierMessageIsKept() {
        let mailPage = Pages.layoutTableMail()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail")
        let sent = frontText(mailPage)
        for part in ["MAIL-SUBJECT", "LAYOUT-CELL-A", "LAYOUT-CELL-B", "AFTER-TABLE", "TABLE-ONLY-BODY", "SIGNOFF-02", "★"] {
            #expect(sent.contains(part), "\(part)")
        }
        #expect(!sent.contains("INBOX-ROW"))
    }

    @Test func aShortThreadKeepsItsSubject() {
        let mailPage = Pages.shortThreadWithSubject()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail")
        #expect(frontText(mailPage).contains("MAIL-SUBJECT") && !frontText(mailPage).contains("INBOX-ROW"))
    }

    @Test func aBoxOutOfViewKeepsWhatIsNearestIt() {
        let above = Pages.boxAboveComments()
        #expect(PageContext.threadScope(in: above, viewport: window)?.domID == "thread")
        let sent = frontText(above)
        #expect(sent.contains("COMMENT-01") && !sent.contains("COMMENT-12") && !sent.contains("SIDEBAR-RELATED"))
        let latest = frontText(Pages.boxBelowMessages())
        #expect(latest.contains("MSG-12") && !latest.contains("MSG-01") && !latest.contains("SIDEBAR-RELATED"))
    }

    @Test func aFakedBoxLineInThePageMovesNothing() {
        let sent = frontText(Pages.fakedBoxLine())
        #expect(sent.contains("POST-TEXT") && sent.contains("COMMENT-01") && !sent.contains("COMMENT-12"))
        #expect(sent.components(separatedBy: "★ [field: Reply]").count == 2)
    }

    @Test func agentAndReplySendTheThread() {
        let read = context(mail())
        let agent = read.prompt(request: "@agent summarize"), reply = Prompt.replyMessage("draft", page: read)
        for sent in [agent, reply] {
            #expect(sent.contains("THREAD-BODY-08") && sent.contains("<thread>") && !sent.contains("<visible>"))
            for part in ["INBOX-ROW", "NAV-LABEL", "MAIL-BANNER", "MAIL-TOOLBAR"] { #expect(!sent.contains(part), "\(part)") }
        }
        let layers = context(Pages.newChatBesideNavigation()).layers().joined(separator: "\n")
        #expect(layers.contains("CHAT-NAME") && !layers.contains("OTHER-CHAT"))
        let none = context(mail(focused: false)).layers().joined(separator: "\n")
        #expect(none.contains("<visible>") && none.contains("INBOX-ROW-01") && !none.contains("<thread>"))
    }

    @Test func theChipSaysOnlyTheThreadGoes() {
        let en = InterfaceWords(chinese: false), zh = InterfaceWords(chinese: true)
        func chip(_ page: PageNode, _ t: InterfaceWords) -> String {
            FrontContext(app: "Google Chrome", source: .page(context(page))).chip(t)
        }
        #expect(chip(mail(), en) == "Page: Re: Quarterly plan - Mail · this thread")
        #expect(chip(mail(), zh) == "网页：Re: Quarterly plan - Mail · 这段对话")
        #expect(chip(shortMail(), en) == "Page: Re: Quarterly plan - Mail · this pane")
        #expect(chip(shortMail(), zh) == "网页：Re: Quarterly plan - Mail · 这一栏")
        #expect(chip(mail(focused: false), en) == "Page: Re: Quarterly plan - Mail")
    }
}

struct PageScopeSecondReviewTests {

    @Test func aScopedReadThatShowsNothingSaysItWasScoped() {
        let read = context(Pages.newChatScrolledAway())
        #expect(read.scoped && read.thread == nil && read.visible == nil)
        #expect(FrontContext(app: "Safari", source: .page(read)).isEmpty)
        #expect(context(mail()).scoped && context(mail()).thread != nil)
        #expect(!context(mail(focused: false)).scoped)
        let rows = Rows()
        let line = page([group([text(filler("POST", 300), rows), box("Comment", rows, role: "AXTextField")])])
        #expect(!context(line).scoped && context(line).visible != nil)
    }

    @Test func aNewChatBesideAListOfChatsTakesItsPane() {
        let chat = Pages.newChatBesideListOfChats()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-NAME New chat") && sent.contains("★ [field: Message]") && !sent.contains("OTHER-CHAT"))
        #expect(context(chat).threadPane)
        let bare = Pages.bareComposerBesideLinks()
        #expect(PageContext.threadScope(in: bare, viewport: window)?.domID == "pane")
        #expect(!frontText(bare).contains("OTHER-CHAT"))
        let away = Pages.bareComposerScrolledAway()
        #expect(context(away).scoped && FrontContext(app: "Google Chrome", source: .page(context(away))).isEmpty)
    }

    @Test func aShortMailBesideRowsOfLinksTakesItsPane() {
        let mailPage = Pages.shortMailBesideFolders()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail-pane")
        let sent = frontText(mailPage)
        #expect(sent.contains("MSG-BODY-01") && sent.contains("REPLY-FORM") && sent.contains("★ [field: Message Body]"))
        #expect(!sent.contains("FOLDER-ROW"))
    }

    @Test func aChatOfShortMessagesInAListKeepsThem() {
        let chat = Pages.shortMessagesInList()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane")
        let sent = frontText(chat)
        for part in (1...6).map({ String(format: "CHAT-MSG-%02d", $0) }) + ["★ [field: Message]"] { #expect(sent.contains(part), "\(part)") }
        #expect(!context(chat).threadPane)
        let deep = Pages.shortMessagesDeepComposer()
        #expect(PageContext.threadScope(in: deep, viewport: window)?.domID == "pane")
        #expect(frontText(deep).contains("CHAT-MSG-01") && frontText(deep).contains("CHAT-MSG-06"))
        let slackLike = Pages.shortMessagesWithAuthors()
        #expect(PageContext.threadScope(in: slackLike, viewport: window)?.domID == "pane")
        #expect(frontText(slackLike).contains("CHAT-MSG-01") && frontText(slackLike).contains("CHAT-MSG-06"))
    }

    @Test func aChatOfShortMessagesBesideAListOfChatsKeepsOnlyTheMessages() {
        for (count, length) in [(12, 60), (5, 15)] {
            let chat = Pages.shortMessagesBesideChats(count, length)
            #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane", "\(count)")
            let sent = frontText(chat)
            #expect(sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-06") && !sent.contains("OTHER-"), "\(count)")
        }
    }

    @Test func theMeasuredMailStillGivesItsThread() {
        #expect(PageContext.threadScope(in: mail(), viewport: window)?.domID == "thread-outer")
        #expect(PageContext.threadScope(in: shortMail(), viewport: window)?.domID == "mail-pane")
        #expect(frontText(mail()).contains("THREAD-BODY-08") && !frontText(mail()).contains("INBOX-ROW"))
    }

    @Test func aForumWithShortHelpKeepsItsPosts() {
        let forum = Pages.forumWithShortHelp()
        #expect(PageContext.threadScope(in: forum, viewport: window)?.domID == "main")
        let sent = frontText(forum)
        #expect(sent.contains("POST-01") && sent.contains("POST-04") && sent.contains("HELP-TEXT") && !sent.contains("NAV-LABEL"))
    }

    @Test func aReceiptInAThreadAndCommentsAfterTheBoxAreTheThreads() {
        let mailPage = Pages.receiptMail()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail")
        let sent = frontText(mailPage)
        #expect(sent.contains("RECEIPT-ROW-01") && sent.contains("RECEIPT-ROW-06") && sent.contains("MSG-BODY-02"))
        #expect(!sent.contains("INBOX-ROW"))
        let post = Pages.postWithCommentsAfter()
        #expect(PageContext.threadScope(in: post, viewport: window)?.domID == "thread")
        #expect(frontText(post).contains("POST-TEXT") && frontText(post).contains("COMMENT-06") && !frontText(post).contains("SIDEBAR"))
    }

    @Test func aDrawerBesideMainTakesMainsPosts() {
        let forum = Pages.drawerBesideMain()
        #expect(PageContext.threadScope(in: forum, viewport: window)?.domID == "drawer")
        let read = context(forum)
        #expect(read.scoped && !read.threadPane)
        let sent = frontText(forum)
        for part in ["POST-01", "POST-06", "★ [field: Reply]"] { #expect(sent.contains(part), "\(part)") }
        for part in ["SITE-BANNER", "NAV-LABEL", "RELATED"] { #expect(!sent.contains(part), "\(part)") }
        #expect(sent.hasSuffix("★ [field: Reply]   ← you are here"))
        let withChat = Pages.drawerWithItsOwnChat()
        #expect(PageContext.threadScope(in: withChat, viewport: window)?.domID == "drawer")
        #expect(frontText(withChat).contains("DRAWER-MSG-03") && !frontText(withChat).contains("POST-01"))
    }

    @Test func aLandmarkInsideAMessageIsTheMessages() {
        let mailPage = Pages.newsletterMail()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail")
        let sent = frontText(mailPage)
        for part in ["MAIL-SUBJECT", "NEWSLETTER-HEADER", "MSG-BODY-01", "NEWSLETTER-NAV", "NEWSLETTER-FOOTER", "MSG-BODY-02", "★"] {
            #expect(sent.contains(part), "\(part)")
        }
        #expect(!sent.contains("INBOX-ROW"))
        let chat = Pages.detailsWrapperBesideMessages()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "conversation")
        #expect(frontText(chat).contains("CHAT-MSG-04") && !frontText(chat).contains("DETAILS"))
        let thread = Pages.siteHeaderInConversation()
        #expect(PageContext.threadScope(in: thread, viewport: window)?.domID == "conversation")
        #expect(frontText(thread).contains("CHAT-MSG-04") && !frontText(thread).contains("NAV-LINK"))
        #expect(frontText(thread).contains("SITE-NAME"))
    }

    @Test func aCommentWidgetInAFrameIsItsFrame() {
        let article = Pages.commentWidgetInFrame()
        #expect(PageContext.threadScope(in: article, viewport: window)?.domID == "widget")
        let sent = frontText(article)
        #expect(sent.contains("WIDGET-COMMENTS") && sent.contains("WIDGET-COMMENT-2") && sent.contains("★ [field: Add a comment]"))
        #expect(!sent.contains("ARTICLE-TEXT"))
        #expect(context(article).threadPane)
    }
}

struct PageScopeThirdReviewTests {

    static let bars = ["AXToolbar", "AXGroup", "AXList"]

    @Test(arguments: bars)
    func aBarOfButtonsBeforeTheBoxKeepsTheMessages(_ role: String) {
        let chat = Pages.barBeforeTheBox(role)
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat", "\(role)")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-05") && sent.contains("★ [field: Message]"), "\(role)")
        #expect(!context(chat).threadPane, "\(role)")
    }

    @Test(arguments: bars)
    func aDrawerWithABarOfButtonsTakesMainsPosts(_ role: String) {
        let forum = Pages.drawerWithBar(role)
        #expect(PageContext.threadScope(in: forum, viewport: window)?.domID == "drawer", "\(role)")
        let sent = frontText(forum)
        #expect(sent.contains("POST-01") && sent.contains("POST-06") && sent.hasSuffix("★ [field: Reply]   ← you are here"), "\(role)")
        #expect(!sent.contains("SITE-BANNER") && !sent.contains("NAV-LABEL"), "\(role)")
    }

    @Test(arguments: bars)
    func aDialogWithABarOfButtonsIsTheDialog(_ role: String) {
        let mailPage = Pages.dialogWithBar(role)
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "dialog", "\(role)")
        let sent = frontText(mailPage)
        #expect(sent.contains("COMPOSE New message") && sent.contains("[field: To]") && !sent.contains("PAGE-BEHIND"), "\(role)")
    }

    static let composerLines = ["Replying to Ann", "To: Ann", "Shift+Enter for a new line"]

    @Test(arguments: composerLines)
    func aLineBeforeTheBoxKeepsTheMessages(_ line: String) {
        for length in [160, 50] {
            let chat = Pages.lineBeforeTheBox(line, length)
            #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat", "\(line), \(length)")
            let sent = frontText(chat)
            for part in ["CHAT-MSG-01", "CHAT-MSG-06", line, "★ [field: Message]"] { #expect(sent.contains(part), "\(line), \(length): \(part)") }
        }
    }

    @Test(arguments: composerLines)
    func aLineBeforeTheBoxBesideASidebarKeepsOnlyTheMessages(_ line: String) {
        let chats = [("around", Pages.lineBesideSidebarAround(line, 100), false), ("within", Pages.lineBesideSidebarWithin(line), false),
                     ("short, around", Pages.lineBesideSidebarAround(line, 50), true)]
        for (name, chat, pane) in chats {
            #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat", "\(line), \(name)")
            let sent = frontText(chat)
            #expect(sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-03") && sent.contains("★ [field: Message]"), "\(line), \(name)")
            #expect(!sent.contains("OTHER-CHAT"), "\(line), \(name)")
            #expect(context(chat).threadPane == pane, "\(line), \(name)")
        }
    }

    @Test func aShortListBesideAPaneOfItsOwnStaysOut() {
        let chat = Pages.shortListBesidePane()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane")
        #expect(!frontText(chat).contains("OTHER-CHAT") && frontText(chat).contains("CHAT-NAME"))
    }

    @Test func aSidebarAfterTheContentStaysOut() {
        let newChat = Pages.newChatBeforeSidebar()
        #expect(PageContext.threadScope(in: newChat, viewport: window)?.domID == "pane")
        #expect(frontText(newChat).contains("CHAT-NAME") && !frontText(newChat).contains("OTHER-CHAT") && context(newChat).threadPane)
        let mailPage = Pages.shortMailBeforeFolders()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail-pane")
        #expect(frontText(mailPage).contains("MSG-BODY-01") && !frontText(mailPage).contains("FOLDER-ROW"))
    }

    @Test func aMailListInARegionWithTheOpenMailStaysOut() {
        for count in [1, 3] {
            let app = Pages.mailListInRegion(count)
            #expect(PageContext.threadScope(in: app, viewport: window)?.domID == "mail", "\(count)")
            let sent = frontText(app)
            #expect(sent.contains("MAIL-SUBJECT") && sent.contains("MSG-BODY-0\(count)") && sent.contains("★ [field: Message Body]"), "\(count)")
            #expect(!sent.contains("INBOX-ROW") && !sent.contains("NAV-LABEL"), "\(count)")
            #expect(context(app).threadPane == (count == 1), "\(count)")
        }
    }

    @Test func aTableNestedInMainStaysOutOfMainsThread() {
        let forum = Pages.tableNestedInMain()
        #expect(PageContext.threadScope(in: forum, viewport: window)?.domID == "drawer")
        let sent = frontText(forum)
        #expect(sent.contains("POST-01") && sent.contains("POST-06") && sent.hasSuffix("★ [field: Reply]   ← you are here"))
        #expect(!sent.contains("INBOX-ROW") && !sent.contains("NAV-LABEL"))
    }

    @Test func aPostStraightInThePageIsTheThread() {
        for length in [300, 100] {
            let blog = Pages.postStraightInPage(length)
            let taken = PageContext.threadScope(in: blog, viewport: window)
            #expect(length == 300 ? taken?.role == "AXWebArea" : taken?.domID == "form", "\(length)")
            let sent = frontText(blog)
            #expect(sent.contains("COMMENT-FORM") && sent.contains("★ [field: Comment]"), "\(length)")
            #expect(sent.contains("POST-TITLE") == (length == 300) && sent.contains("POST-BODY") == (length == 300), "\(length)")
            #expect(!sent.contains("SITE-BANNER") && !sent.contains("NAV-LINK") && !sent.contains("FOOTER-LINKS"), "\(length)")
            #expect(context(blog).threadPane == (length == 100), "\(length)")
        }
    }

    @Test func aDialogAroundAThreadIsTakenWhole() {
        for (name, mailPage) in [("quoting", Pages.dialogQuoting()), ("with a pane", Pages.dialogWithPane())] {
            #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "dialog", "\(name)")
            let sent = frontText(mailPage)
            #expect(sent.contains("DIALOG-MSG-01") && sent.contains("DIALOG-MSG-03") && sent.contains("★ [field: Message Body]"), "\(name)")
            #expect(!sent.contains("PAGE-BEHIND") && !sent.contains("DIALOG-SIDE") && !context(mailPage).threadPane, "\(name)")
        }
        #expect(frontText(Pages.dialogQuoting()).contains("QUOTED-ORIGINAL"))
        #expect(frontText(Pages.dialogWithPane()).contains("DIALOG-TITLE"))
        let shared = Pages.dialogWithLinks()
        #expect(PageContext.threadScope(in: shared, viewport: window)?.domID == "dialog")
        #expect(frontText(shared).contains("DIALOG-TITLE") && !frontText(shared).contains("PEOPLE-LINK"))
    }

    @Test func aChatWidgetBesideMainIsItsOwnPane() {
        let support = Pages.widgetBesideMain()
        #expect(PageContext.threadScope(in: support, viewport: window)?.domID == "widget")
        #expect(frontText(support).contains("SUPPORT-CHAT") && !frontText(support).contains("POST-") && context(support).threadPane)
        let first = Pages.composerBeforeMain()
        #expect(PageContext.threadScope(in: first, viewport: window)?.domID == "drawer")
        #expect(!frontText(first).contains("POST-") && context(first).threadPane)
    }

    @Test(arguments: [CGRect(x: 300, y: 300, width: 1, height: 1), CGRect(x: 300, y: 300, width: 900, height: 1),
                      CGRect(x: 300, y: 300, width: 0, height: 600)])
    func aBoxInATinyFrameIsTheWholePage(_ frame: CGRect) {
        let rows = Rows()
        let editor = page([group([text("DOC-TITLE Untitled document", rows), text("File Edit View Insert Format Tools", rows)]),
                           group([PageNode(role: "AXWebArea", frame: frame, children: [group([box("Document content", rows)])])])])
        #expect(PageContext.threadScope(in: editor, viewport: window) == nil, "\(frame)")
        #expect(frontText(editor) == wholePage(editor) && frontText(editor).contains("DOC-TITLE"), "\(frame)")
        #expect(!context(editor).scoped, "\(frame)")
    }
}

struct PageScopeGuardTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var name: String
        var last: String?
        var others: [String]
        var page: @Sendable () -> PageNode
        var testDescription: String { name }
    }

    static let firstCases: [Case] = [
        Case(name: "the measured mail", last: "THREAD-BODY-08",
             others: ["INBOX-ROW", "NAV-LABEL", "MAIL-BANNER", "Search mail", "MAIL-TOOLBAR"]) { mail() },
        Case(name: "the measured short mail", last: nil,
             others: ["INBOX-ROW", "MAIL-TABS", "MAIL-TOOLBAR", "NAV-LABEL", "MAIL-BANNER", "Search mail", "SEARCH-OPTIONS"]) { shortMail() },
        Case(name: "a compose dialog over the inbox", last: nil, others: ["INBOX-ROW", "NAV-LABEL"]) { Pages.composeOverInbox() },
        Case(name: "a dialog with a tab panel", last: nil, others: ["PAGE-BEHIND", "DIALOG-TAB"]) { Pages.tabbedDialog() },
        Case(name: "a forum's reply form with help", last: "POST-BODY-06",
             others: ["FORUM-SITE", "NAV-LABEL", "SIDEBAR-RELATED", "FOOTER-LINKS"]) { Pages.forumWithHelp() },
        Case(name: "an issue beside a sidebar navigation", last: "COMMENT-04", others: ["SIDEBAR-NAV"]) { Pages.issueBesideSidebar() },
        Case(name: "a chat beside a list of other chats", last: "CHAT-MSG-10", others: ["OTHER-CHAT"]) { Pages.chatBesideSidebar() },
        Case(name: "a document editor in a frame", last: nil, others: ["DOC-TITLE", "DOC-RULER"]) { Pages.editorInFrame() },
        Case(name: "a long thread", last: "LONG-MSG-36", others: ["SIDEBAR-RELATED"]) { Pages.longThread() },
        Case(name: "comments in a region", last: "COMMENT-04", others: ["SITE-BANNER"]) { Pages.commentsRegion() },
        Case(name: "posts above a reply region with help", last: "POST-04", others: ["SITE-BANNER"]) { Pages.helpRegion() },
        Case(name: "a table in a message", last: "MSG-TABLE-CELL", others: ["INBOX-ROW"]) { Pages.tableInAMessage() },
        Case(name: "a short table beside the thread", last: "MSG-03", others: ["INBOX-ROW"]) { Pages.shortTableBeside() },
        Case(name: "a compose region beside the panes", last: nil, others: ["NAV-LABEL", "INBOX-ROW"]) { Pages.composeRegionBesidePanes() },
        Case(name: "a conversation in a region", last: "CHAT-MSG-10", others: ["NAV-LABEL", "SITE-BANNER"]) { Pages.conversationRegion() },
        Case(name: "a conversation region in main", last: "CHAT-MSG-08",
             others: ["NAV-LABEL", "SITE-BANNER"]) { Pages.conversationRegionInMain() },
        Case(name: "a new chat beside a navigation", last: nil, others: ["OTHER-CHAT"]) { Pages.newChatBesideNavigation() },
        Case(name: "a new chat scrolled away", last: nil, others: ["OTHER-CHAT"]) { Pages.newChatScrolledAway() },
        Case(name: "a list table before a short thread", last: nil, others: ["INBOX-ROW"]) { Pages.tableBeforeShortThread() },
        Case(name: "messages beside a details pane", last: "CHAT-MSG-06", others: ["DETAILS", "SITE-BANNER"]) { Pages.detailsBesideMessages() },
        Case(name: "a layout table in an earlier message", last: "SIGNOFF-02", others: ["INBOX-ROW"]) { Pages.layoutTableMail() },
        Case(name: "a short thread under its subject", last: "MSG-01", others: ["INBOX-ROW"]) { Pages.shortThreadWithSubject() },
        Case(name: "the box out of view above the comments", last: nil, others: ["SIDEBAR-RELATED"]) { Pages.boxAboveComments() },
        Case(name: "the box out of view below the messages", last: "MSG-12", others: ["SIDEBAR-RELATED"]) { Pages.boxBelowMessages() },
        Case(name: "a post with a comment faking the box's line", last: "POST-TEXT", others: ["SIDEBAR-RELATED"]) { Pages.fakedBoxLine() },
    ]

    static let secondCases: [Case] = [
        Case(name: "a new chat beside a list of chats' links", last: nil, others: ["OTHER-CHAT"]) { Pages.newChatBesideListOfChats() },
        Case(name: "a bare composer beside links", last: nil, others: ["OTHER-CHAT"]) { Pages.bareComposerBesideLinks() },
        Case(name: "a bare composer scrolled away beside links", last: nil, others: ["OTHER-CHAT"]) { Pages.bareComposerScrolledAway() },
        Case(name: "a short mail beside folder links", last: nil, others: ["FOLDER-ROW"]) { Pages.shortMailBesideFolders() },
        Case(name: "short messages in a list", last: "CHAT-MSG-06", others: []) { Pages.shortMessagesInList() },
        Case(name: "short messages, a deep composer", last: "CHAT-MSG-06", others: []) { Pages.shortMessagesDeepComposer() },
        Case(name: "short messages with authors and times", last: "CHAT-MSG-06", others: []) { Pages.shortMessagesWithAuthors() },
        Case(name: "short messages beside 12 chats", last: "CHAT-MSG-06", others: ["OTHER-"]) { Pages.shortMessagesBesideChats(12, 60) },
        Case(name: "short messages beside 5 short chats", last: "CHAT-MSG-06", others: ["OTHER-"]) { Pages.shortMessagesBesideChats(5, 15) },
        Case(name: "a forum with short help", last: "POST-04", others: ["NAV-LABEL"]) { Pages.forumWithShortHelp() },
        Case(name: "a receipt in a thread", last: "MSG-BODY-02", others: ["INBOX-ROW"]) { Pages.receiptMail() },
        Case(name: "a post with comments after the box", last: "POST-TEXT", others: ["SIDEBAR-RELATED"]) { Pages.postWithCommentsAfter() },
        Case(name: "a drawer beside main", last: "POST-06", others: ["SITE-BANNER", "NAV-LABEL", "RELATED"]) { Pages.drawerBesideMain() },
        Case(name: "a drawer with its own chat", last: "DRAWER-MSG-03", others: ["NAV-LABEL", "POST-01"]) { Pages.drawerWithItsOwnChat() },
        Case(name: "a newsletter in a thread", last: "MSG-BODY-02", others: ["INBOX-ROW"]) { Pages.newsletterMail() },
        Case(name: "messages beside a wrapped details pane", last: "CHAT-MSG-04",
             others: ["DETAILS", "SITE-BANNER"]) { Pages.detailsWrapperBesideMessages() },
        Case(name: "a conversation under a site header", last: "CHAT-MSG-04", others: ["NAV-LINK"]) { Pages.siteHeaderInConversation() },
        Case(name: "a comment widget in a frame", last: nil, others: ["ARTICLE-TEXT"]) { Pages.commentWidgetInFrame() },
    ]

    static let thirdCases: [Case] = PageScopeThirdReviewTests.bars.flatMap { role -> [Case] in [
        Case(name: "a bar of buttons (\(role)) before the box", last: "CHAT-MSG-05", others: []) { Pages.barBeforeTheBox(role) },
        Case(name: "a drawer with a bar of buttons (\(role)) after main", last: "POST-06",
             others: ["SITE-BANNER", "NAV-LABEL"]) { Pages.drawerWithBar(role) },
        Case(name: "a dialog with a bar of buttons (\(role))", last: nil, others: ["PAGE-BEHIND"]) { Pages.dialogWithBar(role) },
    ] } + PageScopeThirdReviewTests.composerLines.flatMap { line -> [Case] in [
        Case(name: "\"\(line)\" before the box, long messages", last: "CHAT-MSG-06", others: []) { Pages.lineBeforeTheBox(line, 160) },
        Case(name: "\"\(line)\" before the box, short messages", last: "CHAT-MSG-06", others: []) { Pages.lineBeforeTheBox(line, 50) },
        Case(name: "\"\(line)\", a sidebar around the chat", last: "CHAT-MSG-03",
             others: ["OTHER-CHAT"]) { Pages.lineBesideSidebarAround(line, 100) },
        Case(name: "\"\(line)\", a sidebar beside the messages", last: "CHAT-MSG-03",
             others: ["OTHER-CHAT"]) { Pages.lineBesideSidebarWithin(line) },
        Case(name: "\"\(line)\", short messages, a sidebar around the chat", last: nil,
             others: ["OTHER-CHAT"]) { Pages.lineBesideSidebarAround(line, 50) },
    ] } + [
        Case(name: "a short list of plain items beside a pane", last: nil, others: ["OTHER-CHAT"]) { Pages.shortListBesidePane() },
        Case(name: "a new chat before a sidebar", last: nil, others: ["OTHER-CHAT"]) { Pages.newChatBeforeSidebar() },
        Case(name: "a short mail before folder links", last: nil, others: ["FOLDER-ROW"]) { Pages.shortMailBeforeFolders() },
        Case(name: "a short mail in a region with the mail list", last: nil, others: ["INBOX-ROW", "NAV-LABEL"]) { Pages.mailListInRegion(1) },
        Case(name: "a long mail in a region with the mail list", last: "MSG-BODY-03",
             others: ["INBOX-ROW", "NAV-LABEL"]) { Pages.mailListInRegion(3) },
        Case(name: "a table nested in main beside a drawer", last: "POST-06", others: ["INBOX-ROW", "NAV-LABEL"]) { Pages.tableNestedInMain() },
        Case(name: "a post straight in the page", last: "POST-BODY",
             others: ["SITE-BANNER", "NAV-LINK", "FOOTER-LINKS"]) { Pages.postStraightInPage(300) },
        Case(name: "a short post straight in the page", last: nil,
             others: ["SITE-BANNER", "NAV-LINK", "FOOTER-LINKS"]) { Pages.postStraightInPage(100) },
        Case(name: "a dialog quoting the original", last: "DIALOG-MSG-03", others: ["PAGE-BEHIND"]) { Pages.dialogQuoting() },
        Case(name: "a dialog with a pane", last: "DIALOG-MSG-03", others: ["PAGE-BEHIND", "DIALOG-SIDE"]) { Pages.dialogWithPane() },
        Case(name: "a dialog with a list of links", last: nil, others: ["PAGE-BEHIND", "PEOPLE-LINK"]) { Pages.dialogWithLinks() },
        Case(name: "a chat widget after main", last: nil, others: ["POST-", "NAV-LABEL"]) { Pages.widgetBesideMain() },
        Case(name: "a composer before main", last: nil, others: ["POST-", "NAV-LABEL"]) { Pages.composerBeforeMain() },
    ]

    static let cases = firstCases + secondCases + thirdCases + fourthCases

    @Test(arguments: cases.filter { $0.last != nil })
    func theThreadIsNeverLost(_ item: Case) throws {
        let thread = try #require(context(item.page()).thread, "\(item.name): no thread")
        #expect(thread.contains(item.last ?? ""), "\(item.name): \(thread)")
    }

    @Test(arguments: cases.filter { !$0.others.isEmpty })
    func noOtherPaneGoes(_ item: Case) {
        let page = item.page(), read = context(page)
        let sent = frontText(page) + "\n" + read.layers().joined(separator: "\n")
        for marker in item.others { #expect(!sent.contains(marker), "\(item.name): \(marker)") }
    }
}

extension Pages {
    static func attachmentsInForm() -> PageNode {
        let rows = Rows()
        let messages = (1...4).map {
            group([text(String(format: "MSG-%02d from Ann", $0), rows), text(filler(String(format: "MSG-BODY-%02d", $0), 140), rows)])
        }
        let attachments = list((1...3).map { group([text(String(format: "ATTACHMENT-%02d agenda.pdf", $0), rows)]) })
        let region = group([attachments, box("Message Body", rows)], subrole: "AXLandmarkRegion")
        let form = group([text(filler("HELP-TEXT", 300), rows), region, button("Send", rows)], subrole: "AXLandmarkForm")
        let mail = group([heading("MAIL-SUBJECT Offsite", rows), group(messages + [form], id: "thread")], id: "mail")
        let inbox = group([table((1...20).map { filler(String(format: "INBOX-ROW-%02d", $0), 100) }, Rows())], subrole: "AXTabPanel")
        return page([group([inbox, mail], subrole: "AXLandmarkMain")])
    }

    static func newChatWithTwoLines() -> PageNode {
        let rows = Rows()
        let titles = list((1...8).map { group([text(String(format: "OTHER-CHAT-%02d Ann", $0), rows)]) })
        let pane = group([text("CHAT-TO To Ann Example", rows),
                          group([text("CHAT-HINT Say hi to Ann", rows), group([box("Message", rows)])])], id: "pane")
        return page([group([titles, pane])])
    }

    static func paneOutOfView(_ kind: String) -> PageNode {
        func above(_ row: Int) -> CGRect { CGRect(x: 20, y: -3000 + CGFloat(row) * 20, width: 900, height: 16) }
        let block = CGRect(x: 20, y: -3000, width: 900, height: 140)
        let labels = (1...6).map {
            PageNode(role: "AXStaticText", value: "NAV-LABEL \($0)", frame: kind == "collapsed navigation" ? offScreen : above($0))
        }
        switch kind {
        case "collapsed navigation":
            return PageNode(role: "AXGroup", subrole: "AXLandmarkNavigation", frame: offScreen, children: labels)
        case "navigation above":
            return PageNode(role: "AXGroup", subrole: "AXLandmarkNavigation", frame: block, children: labels)
        default:
            return PageNode(role: "AXTable", frame: block, children: (1...6).map { row in
                PageNode(role: "AXRow", frame: above(row), children: [PageNode(role: "AXCell", frame: above(row), children: [
                    PageNode(role: "AXStaticText", value: "INBOX-ROW-0\(row) Re: venue", frame: above(row)),
                ])])
            })
        }
    }

    static func newChatBesidePaneOutOfView(_ kind: String) -> PageNode {
        let rows = Rows()
        return page([group([paneOutOfView(kind), group([heading("CHAT-NAME New chat", rows), group([box("Message", rows)])], id: "pane")])])
    }

    static func messagesBeforeReplyBar(_ messages: (Rows) -> PageNode) -> PageNode {
        let rows = Rows()
        let sidebar = sidebarOfChats(rows)
        let composer = group([group([text("Replying to Ann", rows), button("Cancel reply", rows)]), box("Message", rows)], id: "composer")
        return page([group([sidebar, group([messages(rows), composer], id: "chat")])])
    }

    static func outlineMessages(_ rows: Rows) -> PageNode {
        PageNode(role: "AXOutline", children: (1...6).map {
            group([text(filler(String(format: "CHAT-MSG-%02d", $0), 60), rows)], role: "AXRow")
        })
    }

    static func linkMessages(_ rows: Rows) -> PageNode {
        list((1...6).map {
            group([link(filler(String(format: "CHAT-MSG-%02d https://example.com/venue", $0), 45), rows), text("see this", rows)])
        })
    }

    static func linkRowMessages(_ rows: Rows) -> PageNode {
        group((1...6).map {
            group([link(filler(String(format: "CHAT-MSG-%02d https://example.com/venue", $0), 45), rows), text("10:4\($0)", rows)])
        })
    }

    static func bareLinks(_ rows: Rows) -> PageNode {
        list((1...8).map { group([link(filler(String(format: "OTHER-CHAT-%02d", $0), 30), rows)]) })
    }

    static func drawerBesideWrappedMain() -> PageNode {
        let rows = Rows()
        return page([group([text("SITE-BANNER Example", rows)], subrole: "AXLandmarkBanner"), group([mainOfPosts(rows)]),
                     group([group([box("Reply", rows)])], id: "drawer")])
    }

    static func shortMailBesideLinkRows() -> PageNode {
        let rows = Rows()
        let mails = group((1...8).map {
            group([link(String(format: "INBOX-ROW-%02d Ann: Lunch on Friday?", $0), rows), text("10:4\($0 % 10)", rows)])
        })
        let message = group([text("MSG-01 from Ann", rows), text(filler("MSG-BODY-01", 105), rows)])
        let form = group([text("REPLY-FORM To: Ann", rows), box("Message Body", rows)], subrole: "AXLandmarkRegion")
        return page([group([mails, group([message, form], id: "mail-pane")])])
    }

    static func barsWithText() -> PageNode {
        let rows = Rows()
        let messages = list((1...6).map { group([text(filler(String(format: "CHAT-MSG-%02d", $0), 160), rows)]) })
        let toolbar = group([text("TOOLBAR-TEXT 3 drafts saved", rows), button("Bold", rows), button("Italic", rows)], role: "AXToolbar")
        let details = group([group([text(filler("BAR-STATUS Synced with the server", 60), rows)], role: "AXToolbar"),
                             group([text(filler("DETAILS-FILES", 200), rows)], subrole: "AXLandmarkComplementary")])
        return page([group([messages, group([toolbar, box("Message", rows), button("Send", rows)]), details], id: "chat")])
    }
}

struct PageScopeFourthReviewTests {

    @Test func aRegionWithAListInsideAFormLandmarkLeavesTheFormLandmarkTheForm() {
        let mailPage = Pages.attachmentsInForm()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail")
        let sent = frontText(mailPage)
        for part in ["MAIL-SUBJECT", "MSG-BODY-01", "MSG-BODY-04", "HELP-TEXT", "ATTACHMENT-01", "★ [field: Message Body]"] {
            #expect(sent.contains(part), "\(part)")
        }
        #expect(!sent.contains("INBOX-ROW") && !context(mailPage).threadPane)
    }

    @Test func twoShortLinesOnTwoLevelsMakeTheBranchThePane() {
        let chat = Pages.newChatWithTwoLines()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-TO") && sent.contains("CHAT-HINT") && sent.contains("★ [field: Message]"))
        #expect(!sent.contains("OTHER-CHAT") && context(chat).threadPane)
    }

    @Test(arguments: ["collapsed navigation", "navigation above", "table above"])
    func aPaneOutOfViewIsStillAPane(_ kind: String) {
        let chat = Pages.newChatBesidePaneOutOfView(kind)
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "pane", "\(kind)")
        let read = context(chat)
        #expect(read.scoped && read.visible == nil && read.threadPane, "\(kind)")
        #expect(read.thread?.contains("CHAT-NAME") == true && read.thread?.contains("★ [field: Message]") == true, "\(kind)")
        #expect(PageContext.isPane(Pages.paneOutOfView(kind), window), "\(kind)")
        let tiny = PageNode(role: "AXWebArea", frame: CGRect(x: 300, y: 300, width: 900, height: 1))
        #expect(!PageContext.isPane(tiny, window))
    }

    @Test(arguments: ["an outline", "a list of links with words", "rows of a link and a time"])
    func aListRightBeforeTheComposerIsTheThread(_ kind: String) {
        let chat = Pages.messagesBeforeReplyBar { rows in
            switch kind {
            case "an outline": Pages.outlineMessages(rows)
            case "a list of links with words": Pages.linkMessages(rows)
            default: Pages.linkRowMessages(rows)
            }
        }
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat", "\(kind)")
        let sent = frontText(chat)
        for part in ["CHAT-MSG-01", "CHAT-MSG-06", "Replying to Ann", "★ [field: Message]"] { #expect(sent.contains(part), "\(kind): \(part)") }
        #expect(!sent.contains("OTHER-CHAT") && !context(chat).threadPane, "\(kind)")
    }

    @Test func aColumnOfBareLinksRightBeforeTheComposerIsNoThread() {
        let chat = Pages.messagesBeforeReplyBar(Pages.bareLinks)
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "composer")
        let sent = frontText(chat)
        #expect(sent.contains("Replying to Ann") && !sent.contains("OTHER-CHAT") && context(chat).threadPane)
    }

    @Test func aDrawerBesideAWrappedMainTakesMainsPosts() {
        let forum = Pages.drawerBesideWrappedMain()
        #expect(PageContext.threadScope(in: forum, viewport: window)?.domID == "drawer")
        let sent = frontText(forum)
        #expect(sent.contains("POST-01") && sent.contains("POST-06") && sent.hasSuffix("★ [field: Reply]   ← you are here"))
        #expect(!sent.contains("SITE-BANNER"))
    }

    @Test func rowsOfALinkAndATimeBesideAShortMailAreAPane() {
        let mailPage = Pages.shortMailBesideLinkRows()
        #expect(PageContext.threadScope(in: mailPage, viewport: window)?.domID == "mail-pane")
        let sent = frontText(mailPage)
        #expect(sent.contains("MSG-BODY-01") && sent.contains("★ [field: Message Body]") && !sent.contains("INBOX-ROW"))
        #expect(context(mailPage).threadPane)
    }

    @Test func aBarsTextAndButtonsAreNoTextOfTheScope() {
        let chat = Pages.barsWithText()
        #expect(PageContext.threadScope(in: chat, viewport: window)?.domID == "chat")
        let sent = frontText(chat)
        #expect(sent.contains("CHAT-MSG-01") && sent.contains("CHAT-MSG-06") && sent.contains("★ [field: Message]"))
        for part in ["TOOLBAR-TEXT", "BAR-STATUS", "[button:", "Bold", "Send", "DETAILS-FILES"] { #expect(!sent.contains(part), "\(part)") }
        let rows = Rows()
        let plain = page([group([text(filler("POST", 300), rows), button("Go", rows)])])
        #expect(frontText(plain).contains("[button: Go]") && !context(plain).scoped)
    }
}

extension PageScopeGuardTests {
    static let fourthCases: [Case] = [
        Case(name: "attachments in a region inside a form landmark", last: "MSG-BODY-04", others: ["INBOX-ROW"]) { Pages.attachmentsInForm() },
        Case(name: "a new chat with two short lines", last: nil, others: ["OTHER-CHAT"]) { Pages.newChatWithTwoLines() },
        Case(name: "a new chat beside a collapsed navigation", last: nil,
             others: ["NAV-LABEL"]) { Pages.newChatBesidePaneOutOfView("collapsed navigation") },
        Case(name: "an outline of messages before a reply bar", last: "CHAT-MSG-06",
             others: ["OTHER-CHAT"]) { Pages.messagesBeforeReplyBar(Pages.outlineMessages) },
        Case(name: "messages with links before a reply bar", last: "CHAT-MSG-06",
             others: ["OTHER-CHAT"]) { Pages.messagesBeforeReplyBar(Pages.linkMessages) },
        Case(name: "rows of links and times before a reply bar", last: "CHAT-MSG-06",
             others: ["OTHER-CHAT"]) { Pages.messagesBeforeReplyBar(Pages.linkRowMessages) },
        Case(name: "bare links before a reply bar", last: nil, others: ["OTHER-CHAT"]) { Pages.messagesBeforeReplyBar(Pages.bareLinks) },
        Case(name: "a drawer beside a wrapped main", last: "POST-06", others: ["SITE-BANNER"]) { Pages.drawerBesideWrappedMain() },
        Case(name: "a short mail beside rows of links and times", last: nil, others: ["INBOX-ROW"]) { Pages.shortMailBesideLinkRows() },
        Case(name: "bars with text", last: "CHAT-MSG-06", others: ["DETAILS-FILES", "BAR-STATUS"]) { Pages.barsWithText() },
    ]
}
