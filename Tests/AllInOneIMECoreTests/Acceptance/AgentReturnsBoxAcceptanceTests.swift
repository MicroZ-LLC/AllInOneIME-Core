import Foundation
import Testing
@testable import AllInOneIMECore

final class AgentReturnsDesk {
    enum Writing: Equatable { case takes, refuses, loses, shows(String) }
    enum Telling: CaseIterable {
        case everything, noAddress, anotherSite, noNumber, noBox, noTitle, noLabel, noPlace

        static let untoldNumber: [Telling] = [.noAddress, .anotherSite, .noNumber, .noBox]
        static let untold = untoldNumber + [.noTitle, .noLabel, .noPlace]
    }
    enum Use { case quiet, typing, using, both }

    struct Chat: Hashable, Sendable {
        var name: String
        var label: String
        var team = "T024BE7LD"
        var channel: String
        var thread: String?

        var address: String { "https://app.slack.com/client/\(team)/\(channel)" + (thread.map { "/thread/\($0)" } ?? "") }
        var place: FieldPlace { place(titled: AgentReturnsDesk.titles[0]) }
        var pane: AgentPane { AgentPane(holders: box + [AgentPane.Holder(page: URL(string: address))]) }

        var box: [AgentPane.Holder] {
            guard let thread else { return [.init(classes: ["p-workspace__input", "p-workspace__input--message_pane"])] }
            return [.init(id: "\(thread)-thread-list-Thread_input"), .init(classes: ["p-threads_footer__input"])]
        }

        func place(titled title: String) -> FieldPlace {
            FieldPlace(window: title.replacingOccurrences(of: "{chat}", with: name), label: label)
        }
    }

    struct Put: Equatable {
        var text: String
        var chat: Chat
        var before: String
    }

    static let slack = "com.tinyspeck.slackmacgap"
    static let notes = "com.apple.Notes"
    static let start = Date(timeIntervalSince1970: 1_900_000_000)
    static let ann = Chat(name: "Ann (DM)", label: "Message Ann", channel: "D024BE91L")
    static let secondAnn = Chat(name: "Ann (DM)", label: "Message Ann", channel: "D024BE92M")
    static let annElsewhere = Chat(name: "Ann (DM)", label: "Message Ann", team: "T024BE8MF", channel: "D024BE91L")
    static let annRelabelled = Chat(name: "Ann (DM)", label: "Message Ann Lee", channel: "D024BE91L")
    static let anna = Chat(name: "Anna (DM)", label: "Message Anna", channel: "D024BE93N")
    static let plans = Chat(name: "plans (Channel)", label: "Message #plans", channel: "C024BE91L")
    static let plansThread = thread("C024BE91L-1766690000.000100")
    static let secondThread = thread("C024BE91L-1766690000.000200")
    static let others = [secondAnn, annElsewhere, annRelabelled, anna, plans, plansThread]
    static let atTheKeys: [Use] = [.typing, .using, .both]
    static let titles = ["{chat} - Acme - Slack", "* {chat} - Acme - Slack", "! {chat} - Acme - 1 new item - Slack",
                         "{chat} - Acme - 12 new items - Slack", "{chat} - Acme - 3 个新项目 - Slack", "{chat} - Globex - Slack",
                         "Ann (DM) - Acme - Slack", "plans (Channel) - Acme - Slack", "Slack"]

    private static func thread(_ id: String) -> Chat {
        Chat(name: "plans (Channel)", label: "Reply to thread in plans", channel: "C024BE91L", thread: id)
    }

    var returns = AgentReturns()
    var front = slack
    var open = ann
    var toldBehind: String?
    var composing = false
    var secure = false
    var writing = Writing.takes
    var now = start
    var emptyBox = "\n"
    var telling = Telling.everything
    var title = titles[0]
    var addressAlreadyAt: Chat?
    var use = Use.quiet
    private var texts: [Chat: String] = [:]
    private(set) var puts: [Put] = []
    private(set) var tries: [String] = []
    private(set) var triesInUse: [String] = []
    private(set) var triesUntold: [String] = []
    private(set) var notified: [String] = []

    var text: String { text(in: open) }
    var overwritten: [String] { puts.map(\.before).filter { !$0.isEmpty } }

    func text(in chat: Chat) -> String { texts[chat] ?? "" }

    private var page: URL? {
        let address = (addressAlreadyAt ?? open).address
        switch telling {
        case .noAddress: return nil
        case .anotherSite: return URL(string: address.replacingOccurrences(of: "app.slack.com", with: "chat.example.com"))
        case .noNumber: return URL(string: "https://app.slack.com/client" + (open.thread == nil ? "/\(open.team)/later" : ""))
        default: return URL(string: address)
        }
    }

    private var pane: AgentPane {
        let box = telling == .noBox ? [] : open.box
        return AgentPane(holders: box + [AgentPane.Holder(page: page)])
    }

    private var place: FieldPlace? {
        var place = open.place(titled: title)
        switch telling {
        case .noPlace: return nil
        case .noTitle: place.window = nil
        case .noLabel: place.label = nil
        default: break
        }
        return place
    }

    var seen: AgentField {
        let real = text.isEmpty ? emptyBox : text
        let told = front == Self.slack ? real : toldBehind ?? real
        return AgentField(app: Self.slack, place: secure ? nil : place, pane: secure ? .unknown : pane, text: secure ? nil : told,
                          secure: secure, inFront: front == Self.slack, composing: front == Self.slack && composing,
                          justUsed: use == .using || use == .both, justTyped: use == .typing || use == .both)
    }

    func look() {
        defer { notified += returns.takeGivenUp().map(\.text) }
        guard let draft = returns.draft(for: seen) else { return }
        tries.append(draft.text)
        if use != .quiet { triesInUse.append(draft.text) }
        if telling != .everything { triesUntold.append(draft.text) }
        switch writing {
        case .takes: write(draft.text, shown: draft.text)
        case let .shows(shown): write(draft.text, shown: shown)
        case .refuses, .loses: break
        }
        returns.put(draft, wrote: writing != .refuses, seen: writing == .takes)
    }

    private func write(_ result: String, shown: String) {
        puts.append(Put(text: result, chat: open, before: text))
        texts[open] = shown
    }

    func ask(_ id: String, startsLater: Bool = false) throws {
        let place = try asks(id)
        finds(id)
        if !startsLater { begins(id, at: place) }
    }

    func asks(_ id: String) throws -> AgentPlace {
        let asked = try #require(AgentPlace(app: Self.slack, place: place, pane: .unknown))
        returns.asked("token of \(id)", at: asked, now: now)
        return asked
    }

    func finds(_ id: String) {
        returns.found("token of \(id)", in: pane)
        look()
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
        texts[open] = text + words
        returns.typed(in: front)
    }

    func appears(_ words: String) { texts[open] = text + words }

    func emptyTheBox() { texts[open] = "" }

    func leave(for app: String = notes, told: String? = nil) {
        (front, toldBehind) = (app, told)
        returns.left(seen)
    }

    func comeBack(to chat: Chat? = nil) {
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
        desk.begins("a", at: try #require(AgentPlace(app: Desk.slack, place: Desk.ann.place, pane: Desk.ann.pane)))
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

    @Test(arguments: Desk.others, Desk.Telling.allCases)
    func anotherConversationGetsNothing(other: Desk.Chat, telling: Desk.Telling) throws {
        for behind in [false, true] {
            let desk = try Self.asked()
            (desk.open, desk.telling) = (other, telling)
            desk.look()
            if behind { desk.leave() }
            #expect(desk.finish("a", Self.result))
            desk.look()
            #expect(desk.puts.isEmpty && !desk.returns.isPut("a"), "\(other), behind: \(behind)")
            desk.comeBack(to: other)
            #expect(desk.puts.isEmpty, "\(other), behind: \(behind)")
            desk.telling = .everything
            desk.comeBack(to: Desk.ann)
            #expect(desk.text(in: Desk.ann) == Self.result && desk.text(in: other).isEmpty && desk.puts.count == 1)
        }
    }

    static let title = AgentReturnsDesk.ann.place.window
    static let label = AgentReturnsDesk.ann.label

    @Test(arguments: [nil, FieldPlace(), FieldPlace(window: title), FieldPlace(label: label), FieldPlace(window: "", label: label),
                      FieldPlace(window: title, label: "")])
    func aBoxWithoutATitleOrALabelGetsNothing(place: FieldPlace?) throws {
        let desk = try Self.asked()
        desk.open = Desk.plans
        #expect(desk.finish("a", Self.result))
        for inFront in [true, false] {
            let field = AgentField(app: Desk.slack, place: place, pane: Desk.ann.pane, text: "\n", inFront: inFront)
            #expect(desk.returns.draft(for: field) == nil, "in front: \(inFront)")
        }
        #expect(desk.returns.ids == ["a"] && !desk.returns.isPut("a"), "it waits")
        desk.comeBack(to: Desk.ann)
        #expect(desk.text == Self.result)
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
            let field = AgentField(app: Desk.slack, place: Desk.ann.place, pane: Desk.ann.pane, text: text, secure: true, inFront: inFront)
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
