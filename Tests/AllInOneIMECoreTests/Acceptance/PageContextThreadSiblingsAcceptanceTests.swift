import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

enum ThreadSiblingsRig {
    typealias Rig = PageScopeRig

    static let boxLabel = "Write a reply"
    static let draft = "Agreed, the lake house it is"
    static let first = "Firstword", last = "Lastword"

    static func ending(_ words: String, _ count: Int, _ end: String) -> String {
        about(words, count - end.count - 1) + " " + end
    }

    static let post = [
        "\(first) Which venue suits a spring offsite for twenty people?",
        "Postby Posted by Sasha Example · 3 hours ago",
        about("Postone We are choosing between a lake house two hours north and a converted barn closer to town.", 170),
        about("Posttwo The lake house has rooms for everyone and a hall; the barn is cheaper and has a terrace.", 170),
        ending("Postthree Has anyone booked either of them, and how were the catering and the travel?", 150, last),
    ]
    static let chat: [(sender: String, body: String)] = [
        ("Rowan Example · Dec 1", about("\(first) Can we hold the offsite at the lake house on the second weekend of May?", 125)),
        ("Sasha Example · Dec 2", about("Bodytwo The second weekend works for me, and the hall is free on both days.", 125)),
        ("Rowan Example · Dec 3", ending("Bodythree Then let us book it this week and pay the deposit together.", 125, last)),
    ]
    static let thisSubject = "Thisword Lake house dates for the offsite"
    static let formHint = "Replyhint Replying as Ann Example"

    static let siteBar = ["Headword Example Circles", "Headlink Log in"]
    static let tabBar = ["Headtabs Popular · All · Newest", "Headsort Sort by best"]
    static let aboutCard = [
        "Aboutword About this community",
        about("Proseword A friendly place for people who plan team offsites, retreats and small conferences: share the "
              + "venues you liked and ask about catering, rooms and travel.", 380),
        "Statword 12.4k members · 210 online",
    ]
    static let rulesCard = [
        "Rulesword Community rules",
        about("Ruleprose Be kind, stay on topic and do not advertise; venue owners say who they are in every post.", 220),
    ]
    static let profileCard = [
        "Profileword Wren Example",
        about("Bioword Event planner at a small design studio, organising two offsites a year and writing up what "
              + "worked and what did not for whoever plans the next one.", 330),
        "Followword 1,204 followers · 87 posts",
    ]
    static let names = ["Ines Example-Hartley", "Jon Example-Lundgren", "Kai Example-Marshall", "Lena Example-Novak",
                        "Milo Example-Okafor", "Nora Example-Prescott"]
        .enumerated().map { "Nameword\(two($0.offset + 1)) \($0.element)" }

    static func other(_ prefix: String, _ subject: String, _ messages: [(String, String)]) -> [String] {
        ["\(prefix)word \(subject)"] + messages.enumerated().flatMap { index, message in
            ["\(prefix)msg\(two(index + 1)) \(message.0)", about("\(prefix)body\(two(index + 1)) \(message.1)", 130)]
        }
    }

    static let otherA = other("Other", "Budget for the autumn fair", [
        ("Pat Example · Nov 3", "Here is the first draft of the budget for the autumn fair stands and the printing."),
        ("Quinn Example · Nov 4", "The printing costs look high to me; could we ask the second shop for a quote?"),
        ("Pat Example · Nov 5", "The second quote is on its way and should come in about a third lower."),
    ])
    static let otherB = other("Else", "Parking passes for the winter market", [
        ("Uma Example · Oct 28", "The council sends the parking passes for the winter market next Monday."),
        ("Vic Example · Oct 29", "Can we get two more passes for the vans that bring the tables and the lights?"),
        ("Uma Example · Oct 30", "Two more are fine; I will pick all of them up at the town hall on Tuesday."),
    ])

    static let extras: [String] = (siteBar + tabBar + aboutCard + rulesCard + profileCard + names + otherA + otherB)
        .compactMap { $0.split(separator: " ").first.map(String.init) }

    static func extent(_ nodes: [PageNode]) -> CGRect? {
        nodes.compactMap { $0.frame ?? extent($0.children) }
            .reduce(CGRect?.none) { total, frame in total.map { $0.union(frame) } ?? frame }
    }

    static func div(_ children: [PageNode], id: String? = nil) -> PageNode {
        PageNode(role: "AXGroup", domID: id, frame: extent(children), children: children)
    }

    static func strip(_ pieces: [String], y: CGFloat) -> [PageNode] {
        pieces.enumerated().map { index, words in
            let frame = CGRect(x: 400 + CGFloat(index) * 190, y: y, width: 180, height: 14)
            return div([PageNode(role: "AXStaticText", value: words, frame: frame)])
        }
    }

    static func card(_ texts: [String], _ column: PageColumn, heading: Bool = true) -> PageNode {
        div(texts.enumerated().map { index, words in index == 0 && heading ? column.heading(words) : column.text(words) })
    }

    static func siteBarNode(_ column: PageColumn) -> [PageNode] {
        [column.text(siteBar[0]), column.link(siteBar[1])]
    }

    static func header(_ column: PageColumn) -> PageNode {
        div(siteBarNode(column) + tabBar.map { column.text($0) })
    }

    enum Form { case region, plain }

    static func form(_ column: PageColumn, _ kind: Form) -> PageNode {
        let children = [column.text(formHint), column.field("AXTextArea", boxLabel, draft, focused: true),
                        column.button("Reply")]
        switch kind {
        case .region:
            return PageNode(role: "AXGroup", subrole: "AXLandmarkRegion", label: "Reply", frame: extent(children),
                            children: children)
        case .plain:
            return div(children)
        }
    }

    static func postBranch(_ column: PageColumn, form kind: Form) -> PageNode {
        let body = div([column.heading(post[0])] + post.dropFirst().map { column.text($0) })
        return div([body, form(column, kind)], id: "branch")
    }

    static func conversationBranch(_ column: PageColumn, subject: String? = nil, form kind: Form) -> PageNode {
        let heading = subject.map { [column.heading($0)] } ?? []
        let messages = div(chat.map { div([column.text($0.sender), column.text($0.body)]) })
        return div(heading + [messages, form(column, kind)], id: "branch")
    }

    static func otherConversation(_ texts: [String], _ column: PageColumn, split: Bool) -> [PageNode] {
        let heading = column.heading(texts.first ?? "")
        let lines = Array(texts.dropFirst())
        let messages = div(stride(from: 0, to: lines.count - 1, by: 2).map { index in
            div([column.text(lines[index]), column.text(lines[index + 1])])
        })
        return split ? [div([heading]), messages] : [div([heading, messages])]
    }

    static func aboutPage(wrapped: Bool) -> PageNode {
        let top = PageColumn(x: 0, y: 50), side = PageColumn(x: wrapped ? 0 : 1100), main = PageColumn(x: 400)
        let branch = postBranch(main, form: .region)
        return Rig.web([div([header(top), card(aboutCard, side), wrapped ? div([branch], id: "wrapper") : branch],
                            id: "level")])
    }

    static func profilePage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), main = PageColumn(x: 400)
        return Rig.web([div([header(top), card(profileCard, main, heading: false), postBranch(main, form: .plain)],
                            id: "level")])
    }

    static func twoLevelPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), side = PageColumn(x: 0), main = PageColumn(x: 400)
        return Rig.web([div([
            div(siteBarNode(top)),
            div(tabBar.map { top.text($0) }),
            div([card(aboutCard, side), card(rulesCard, side), postBranch(main, form: .region)], id: "inner"),
        ], id: "level")])
    }

    static func namesPage(wrapped: Bool) -> PageNode {
        let side = PageColumn(x: 0), main = PageColumn(x: 400)
        let people = wrapped ? names.map { div([side.text($0)]) } : strip(names, y: 108)
        let branch = conversationBranch(main, form: wrapped ? .plain : .region)
        return Rig.web([div(people + [wrapped ? div([branch], id: "wrapper") : branch], id: "level")])
    }

    static func headerAndNamesPage() -> PageNode {
        let top = PageColumn(x: 0, y: 50), main = PageColumn(x: 400)
        return Rig.web([div([header(top)] + strip(Array(names.prefix(5)), y: 114) + [postBranch(main, form: .region)],
                            id: "level")])
    }

    enum Others { case one, split, two }

    static func otherPage(_ others: Others) -> PageNode {
        let main = PageColumn(x: 400)
        let before: [PageNode]
        switch others {
        case .one: before = otherConversation(otherA, main, split: false)
        case .split: before = otherConversation(otherA, main, split: true)
        case .two: before = otherConversation(otherB, main, split: false) + otherConversation(otherA, main, split: false)
        }
        return Rig.web([div(before + [conversationBranch(main, subject: thisSubject, form: .region)], id: "level")])
    }

    static let cases: [PageScopeCase] = [
        PageScopeCase("(a) a header and an About card before the post, the card in a column to its right") {
            aboutPage(wrapped: false)
        },
        PageScopeCase("(a) a header and an About card on the left, the post wrapped in one more div") {
            aboutPage(wrapped: true)
        },
        PageScopeCase("(a) one column: a header, a profile card with no heading, the post; the form a plain div") {
            profilePage()
        },
        PageScopeCase("(a) two levels: a site bar and a tab bar above, an About card and a rules card beside the post") {
            twoLevelPage()
        },
        PageScopeCase("(b) a strip of six names above the conversation") { namesPage(wrapped: false) },
        PageScopeCase("(b) six names down the side, the conversation wrapped in one more div, the form a plain div") {
            namesPage(wrapped: true)
        },
        PageScopeCase("(a, b) a header and a strip of five names before the post") { headerAndNamesPage() },
        PageScopeCase("(c) another conversation before this one") { otherPage(.one) },
        PageScopeCase("(c) another conversation as two divs, its subject's and its messages'") { otherPage(.split) },
        PageScopeCase("(c) two other conversations before this one") { otherPage(.two) },
    ]
}

struct PageContextThreadSiblingsAcceptanceTests {
    typealias Rig = PageScopeRig
    typealias Siblings = ThreadSiblingsRig

    @Test(arguments: ThreadSiblingsRig.cases)
    func nothingBeforeTheBranchGoesWithTheThread(_ shape: PageScopeCase) throws {
        let page = shape.page()
        let context = PageContext.make(page: page, url: Rig.url, title: Rig.title, selection: nil, viewport: Rig.window)
        #expect(context.scoped, "\(shape.name): not scoped; the visible page goes: \(context.visible ?? "nothing")")
        let thread = try #require(context.thread, "\(shape.name): no thread taken")
        let seen = "threadScope takes \(Rig.taken(page)); the thread \(thread.count) characters"
        var failed = false
        func check(_ ok: Bool, _ what: String) {
            failed = failed || !ok
            #expect(ok, "\(shape.name): \(what) [\(seen)]")
        }

        check(!context.threadPane, "taken as the box's pane, not its thread")
        check(thread.count <= Rig.scopeMost, "the thread is over \(Rig.scopeMost) characters")
        check(thread.contains("[field: \(Siblings.boxLabel)]") && thread.contains(Rig.here), "the box's line isn't in it")
        let lacking = [Siblings.first, Siblings.last].filter { !thread.contains($0) }
        check(lacking.isEmpty, "the branch's own words aren't in it: \(lacking)")
        let leaked = Siblings.extras.filter { thread.contains($0) }
        check(leaked.isEmpty, "what lies before the branch is in it: \(leaked)")
        let sentBy = Rig.commands(page).filter { command in Siblings.extras.contains { command.text.contains($0) } }
        check(sentBy.isEmpty, "what lies before the branch is sent by \(sentBy.map { $0.name })")
        if failed {
            Issue.record("\(shape.name): the thread taken, \(thread.count) characters:\n\(thread)")
        }
    }

    @Test func thePagesAreTheReviewedShapes() {
        typealias S = ThreadSiblingsRig
        func size(_ texts: [String]) -> Int { texts.reduce(0) { $0 + $1.count + 1 } }
        let chatTexts = S.chat.flatMap { [$0.sender, $0.body] }
        let post = size(S.post), chat = size(chatTexts)
        #expect(post >= 400 && chat >= 400, "the post is \(post) characters, the conversation \(chat)")
        let beside: [(name: String, texts: [String], branch: Int)] = [
            ("the header and the About card", S.siteBar + S.tabBar + S.aboutCard, post),
            ("the About card alone", S.aboutCard, post),
            ("the header and the profile card", S.siteBar + S.tabBar + S.profileCard, post),
            ("the About and the rules cards", S.aboutCard + S.rulesCard, post),
            ("six names", S.names, chat),
            ("the header and five names", S.siteBar + S.tabBar + Array(S.names.prefix(5)), post),
            ("another conversation", S.otherA, chat),
        ]
        for item in beside {
            #expect(Double(size(item.texts)) >= 0.33 * Double(item.branch),
                    "\(item.name): \(size(item.texts)) characters beside a branch of \(item.branch)")
        }
        let branch = (S.post + chatTexts + [S.thisSubject, S.formHint, S.draft, S.boxLabel]).joined(separator: "\n")
        for marker in S.extras {
            #expect(S.extras.filter { $0.contains(marker) }.count == 1, "\(marker) is said by more than one piece")
            #expect(!branch.contains(marker), "\(marker) is in the branch")
        }
        let largest = max(size(S.siteBar + S.tabBar + S.aboutCard + S.rulesCard + S.post),
                          size(S.otherA + S.otherB + [S.thisSubject] + chatTexts))
        #expect(largest + 150 <= Rig.scopeMost, "the largest page is \(largest) characters")
    }
}
