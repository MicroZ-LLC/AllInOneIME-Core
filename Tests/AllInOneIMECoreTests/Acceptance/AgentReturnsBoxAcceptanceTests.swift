import Foundation
import Testing
@testable import AllInOneIMECore

final class AgentReturnsDesk {
    enum Writing: Equatable { case takes, refuses, loses, shows(String) }
    enum Naming: CaseIterable {
        case byName, blank, notAtAll, withoutItsHolder

        static let untold: [Naming] = [.blank, .notAtAll, .withoutItsHolder]
    }
    enum Use { case quiet, typing, using, both }

    struct Put: Equatable {
        var text: String
        var chat: FieldPlace
        var before: String
    }

    static let slack = "com.tinyspeck.slackmacgap"
    static let notes = "com.apple.Notes"
    static let start = Date(timeIntervalSince1970: 1_900_000_000)
    static let ann = chat("Ann (DM)", label: "Message Ann")
    static let anna = chat("Anna (DM)", label: "Message Anna")
    static let plans = chat("plans (Channel)", label: "Message #plans")
    static let plansThread = chat("plans (Channel)", label: "Reply to thread in plans")
    static let annElsewhere = chat("Ann (DM)", label: "Message Ann", in: "Globex")
    static let others = [anna, plans, plansThread, annElsewhere]
    static let atTheKeys: [Use] = [.typing, .using, .both]
    static let marks = ["", "* ", "! "]
    static let unreadCounts = ["", " - 1 new item", " - 3 new items", " - 12 new items", " - 3 个新项目"]
    private static let appName = " - Slack"

    var returns = AgentReturns()
    var front = slack
    var open: FieldPlace? = ann
    var toldBehind: String?
    var composing = false
    var secure = false
    var writing = Writing.takes
    var now = start
    var emptyBox = "\n"
    var naming = Naming.byName
    var titleOfBefore: String?
    var mark = ""
    var unread = ""
    var use = Use.quiet
    private var texts: [String: String] = [:]
    private(set) var puts: [Put] = []
    private(set) var tries: [String] = []
    private(set) var triesInUse: [String] = []
    private(set) var triesWithoutAName: [String] = []
    private(set) var notified: [String] = []

    static func chat(_ name: String, label: String, in workspace: String = "Acme") -> FieldPlace {
        FieldPlace(window: "\(name) - \(workspace)\(appName)", label: label)
    }

    private static func key(_ chat: FieldPlace?) -> String { "\(chat?.window ?? "")|\(chat?.label ?? "")" }

    var text: String { text(in: open) }
    var overwritten: [String] { puts.map(\.before).filter { !$0.isEmpty } }

    func text(in chat: FieldPlace?) -> String { texts[Self.key(chat)] ?? "" }

    private var workspace: String? {
        let title = open?.window?.components(separatedBy: " - ") ?? []
        guard naming == .byName || naming == .blank, title.count > 2 else { return nil }
        return naming == .blank ? "" : title[1..<(title.count - 1)].joined(separator: " - ")
    }

    private var pane: AgentPane {
        let box = AgentPane.Holder(classes: ["p-workspace__input", "p-workspace__input--message_pane"])
        let wrapper = AgentPane.Holder(classes: ["p-client_workspace_wrapper"], label: workspace)
        return AgentPane(holders: naming == .withoutItsHolder ? [box] : [box, wrapper])
    }

    private var titled: FieldPlace? {
        guard var place = open, let window = titleOfBefore ?? place.window, window.hasSuffix(Self.appName) else { return open }
        place.window = "\(mark)\(window.dropLast(Self.appName.count))\(unread)\(Self.appName)"
        return place
    }

    var seen: AgentField {
        let real = text.isEmpty ? emptyBox : text
        let told = front == Self.slack ? real : toldBehind ?? real
        return AgentField(app: Self.slack, place: secure ? nil : titled, pane: secure ? .unknown : pane, text: secure ? nil : told,
                          secure: secure, inFront: front == Self.slack, composing: front == Self.slack && composing,
                          justUsed: use == .using || use == .both, justTyped: use == .typing || use == .both)
    }

    func look() {
        defer { notified += returns.takeGivenUp().map(\.text) }
        guard let draft = returns.draft(for: seen) else { return }
        tries.append(draft.text)
        if use != .quiet { triesInUse.append(draft.text) }
        if naming != .byName { triesWithoutAName.append(draft.text) }
        switch writing {
        case .takes: write(draft.text, shown: draft.text)
        case let .shows(shown): write(draft.text, shown: shown)
        case .refuses, .loses: break
        }
        returns.put(draft, wrote: writing != .refuses, seen: writing == .takes)
    }

    private func write(_ result: String, shown: String) {
        puts.append(Put(text: result, chat: open ?? FieldPlace(), before: text))
        texts[Self.key(open)] = shown
    }

    func ask(_ id: String, startsLater: Bool = false) throws {
        let place = try #require(AgentPlace(app: Self.slack, place: titled, pane: .unknown))
        returns.asked("token of \(id)", at: place, now: now)
        returns.found("token of \(id)", in: pane)
        look()
        if !startsLater { begins(id, at: place) }
    }

    func begins(_ id: String, at place: AgentPlace) {
        returns.began(id, asked: "token of \(id)", at: place, now: now)
        look()
    }

    @discardableResult
    func finish(_ id: String, _ reply: String?, succeeded: Bool = true) -> Bool {
        guard returns.ended(id, reply: reply, succeeded: succeeded) else { return false }
        look()
        return true
    }

    func type(_ words: String) {
        texts[Self.key(open)] = text + words
        returns.typed(in: front)
    }

    func appears(_ words: String) { texts[Self.key(open)] = text + words }

    func emptyTheBox() { texts[Self.key(open)] = "" }

    func leave(for app: String = notes, told: String? = nil) {
        (front, toldBehind) = (app, told)
        returns.left(seen)
    }

    func comeBack(to chat: FieldPlace? = nil) {
        (front, toldBehind) = (Self.slack, nil)
        if let chat { open = chat }
        look()
    }
}

struct AgentReturnsBoxAcceptanceTests {
    typealias Desk = AgentReturnsDesk

    static let result = "It broke because the disk was full."
    static let own = "I'll look at it tomorrow"

    static func asked(emptyBox: String = "\n") throws -> Desk {
        let desk = Desk()
        desk.emptyBox = emptyBox
        try desk.ask("a")
        #expect(desk.puts.isEmpty, "nothing goes in before the task is done")
        return desk
    }

    @Test(arguments: ["", "\n", "\u{FEFF}", "\u{FEFF}\n"])
    func theResultComesBackByItselfWhileStillInSlack(emptyBox: String) throws {
        let desk = try Self.asked(emptyBox: emptyBox)
        desk.look()
        #expect(desk.finish("a", Self.result))
        #expect(desk.text == Self.result && (desk.returns.isPut("a") || desk.returns.isEmpty))
        #expect(desk.puts == [.init(text: Self.result, chat: Desk.ann, before: "")])
    }

    @Test(arguments: ["", "\n", "\u{FEFF}\n"])
    func theResultComesBackWhileAnotherAppIsInFront(emptyBox: String) throws {
        let desk = try Self.asked(emptyBox: emptyBox)
        desk.leave()
        desk.finish("a", Self.result)
        #expect(desk.text == Self.result && desk.front == Desk.notes)
        #expect(desk.returns.isPut("a"), "nothing left to tell the user about")
        desk.comeBack()
        #expect(desk.text == Self.result && desk.puts.count == 1)
    }

    @Test func leavingBeforeTheTaskHasEvenStarted() throws {
        let desk = Desk()
        try desk.ask("a", startsLater: true)
        desk.leave()
        desk.now += 5
        desk.begins("a", at: try #require(AgentPlace(app: Desk.slack, place: Desk.ann, pane: .chat(in: "Acme"))))
        desk.finish("a", Self.result)
        #expect(desk.text == Self.result && desk.front == Desk.notes)
    }

    @Test(arguments: [nil, "", "\n", own])
    func wordsTypedJustBeforeLeavingAreNeverTouched(toldBehind: String?) throws {
        let desk = try Self.asked()
        desk.type(Self.own)
        desk.leave(told: toldBehind)
        #expect(desk.finish("a", Self.result))
        for _ in 0..<3 { desk.look() }
        #expect(desk.text == Self.own && desk.puts.isEmpty, "the app behind told \(toldBehind ?? "what is there")")
        #expect(!desk.returns.isPut("a") && desk.returns.ids == ["a"], "it waits, and that can be told")
        desk.comeBack()
        #expect(desk.text == Self.own && desk.puts.isEmpty)
        desk.look()
        desk.emptyTheBox()
        desk.look()
        #expect(desk.text == Self.result && desk.puts.count == 1, "once they sent their own words")
    }

    @Test func wordsWrittenBeforeOrWhileTheTaskWorksAreNeverTouched() throws {
        for before in [true, false] {
            let desk = Desk()
            if before { desk.type(Self.own) }
            try desk.ask("a")
            if !before { desk.type(Self.own) }
            desk.finish("a", Self.result)
            desk.look()
            #expect(desk.text == Self.own && desk.puts.isEmpty, "while in Slack")
            desk.leave()
            desk.look()
            #expect(desk.text == Self.own && desk.puts.isEmpty, "with another app in front")
        }
    }

    @Test(arguments: [" ", "\t", "?", "👍", "\u{3000}"])
    func evenASingleCharacterOfTheirsStays(typed: String) throws {
        let desk = try Self.asked()
        desk.type(typed)
        desk.leave(told: "")
        desk.finish("a", Self.result)
        desk.look()
        #expect(desk.text == typed && desk.puts.isEmpty)
    }

    @Test func lettersStillBeingComposedAreTheUsers() throws {
        let desk = try Self.asked()
        desk.composing = true
        desk.finish("a", Self.result)
        desk.look()
        #expect(desk.puts.isEmpty, "the box still reads as empty while letters are composed over it")
        desk.leave(told: "\n")
        desk.look()
        #expect(desk.puts.isEmpty, "and after leaving with them")
        desk.composing = false
        desk.comeBack()
        #expect(desk.text == Self.result)
    }

    @Test(arguments: AgentReturnsDesk.others, AgentReturnsDesk.Naming.allCases)
    func anotherConversationGetsNothing(other: FieldPlace, naming: Desk.Naming) throws {
        for behind in [false, true] {
            let desk = try Self.asked()
            (desk.open, desk.naming) = (other, naming)
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Self.result))
            desk.look()
            #expect(desk.puts.isEmpty && !desk.returns.isPut("a"), "\(other.window ?? ""), behind: \(behind)")
            desk.comeBack(to: other)
            #expect(desk.puts.isEmpty, "\(other.window ?? ""), behind: \(behind)")
            desk.naming = .byName
            desk.comeBack(to: Desk.ann)
            #expect(desk.text(in: Desk.ann) == Self.result && desk.text(in: other).isEmpty && desk.puts.count == 1)
        }
    }

    @Test(arguments: [nil, FieldPlace(), FieldPlace(window: ann.window), FieldPlace(label: ann.label), FieldPlace(window: "Slack", label: ann.label)])
    func aBoxThatCannotBeToldForSureGetsNothing(place: FieldPlace?) throws {
        let desk = try Self.asked()
        desk.open = place
        desk.finish("a", Self.result)
        desk.leave()
        desk.look()
        #expect(desk.puts.isEmpty)
    }

    static let ann = AgentReturnsDesk.ann

    @Test(arguments: [("", " - 1 new item"), ("", " - 12 new items"), ("", " - 3 个新项目"), ("* ", ""), ("! ", " - 2 new items")])
    func newMessagesElsewhereDoNotMakeItAnotherConversation(mark: String, unread: String) throws {
        let (quiet, marked, later) = (("", ""), (mark, unread), ("", " - 7 new items"))
        for (asked, now) in [(quiet, marked), (marked, quiet), (marked, later)] {
            for behind in [false, true] {
                let desk = Desk()
                (desk.mark, desk.unread) = asked
                try desk.ask("a")
                if behind { desk.leave() }
                (desk.mark, desk.unread) = now
                desk.look()
                desk.finish("a", Self.result)
                #expect(desk.text == Self.result, "asked with \(asked), now \(now), behind: \(behind)")
            }
        }
    }

    @Test(arguments: [true, false])
    func aPasswordFieldOrSecureInputGetsNothing(inFront: Bool) throws {
        let desk = try Self.asked()
        desk.secure = true
        if !inFront { desk.leave() }
        desk.finish("a", Self.result)
        desk.look()
        #expect(desk.puts.isEmpty)
        for text in ["", nil] as [String?] {
            let field = AgentField(app: Desk.slack, place: Desk.ann, pane: .chat(in: "Acme"), text: text, secure: true, inFront: inFront)
            #expect(desk.returns.draft(for: field) == nil)
        }
        desk.secure = false
        desk.comeBack()
        #expect(desk.text == Self.result)
    }

    @Test func aBoxThatRefusesTheTextGetsItLater() throws {
        for behind in [false, true] {
            let desk = try Self.asked()
            if behind { desk.leave() }
            desk.writing = .refuses
            desk.finish("a", Self.result)
            #expect(!desk.returns.isPut("a") && desk.returns.ids == ["a"], "not lost, and not said to be in")
            desk.writing = .takes
            desk.comeBack()
            #expect(desk.text == Self.result && desk.puts.count == 1)
        }
    }

    @Test func aResultSentRightAwayDoesNotComeBackIn() throws {
        let desk = try Self.asked()
        desk.finish("a", Self.result)
        #expect(desk.text == Self.result)
        desk.emptyTheBox()
        for _ in 0..<3 { desk.look() }
        #expect(desk.text.isEmpty && desk.puts.count == 1, "the user sent it before the next look at the box")
    }

    @Test func aResultReadAndThenSentOrDeletedDoesNotComeBackIn() throws {
        let desk = try Self.asked()
        desk.leave()
        desk.finish("a", Self.result)
        desk.comeBack()
        desk.emptyTheBox()
        for _ in 0..<3 { desk.look() }
        desk.leave()
        desk.look()
        desk.comeBack()
        #expect(desk.text.isEmpty && desk.puts.count == 1)
    }
}
