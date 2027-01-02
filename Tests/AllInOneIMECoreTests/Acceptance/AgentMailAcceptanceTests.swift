import Foundation
import Testing
@testable import AllInOneIMECore

final class AgentMailDesk {
    enum Part { case body, subject, recipients }

    struct Mail {
        var text: String
        var selected: Range<Int>
        let pane = AgentPane.box(UUID())
        var asked: AgentMailText?
        var tasks: [String] = []
        var isOpen = true
    }

    struct Put: Equatable {
        var text: String
        var mail: String
    }

    static let outlook = "com.microsoft.Outlook"
    static let safari = "com.apple.Safari"
    static let place = FieldPlace(window: "Re: Numbers", label: "Message body")
    static let rest = "\n\nBest,\nAnn\n\nOn Monday Bob wrote:\n> Can you send the numbers?\n"
    static let start = Date(timeIntervalSince1970: 1_900_000_000)

    var returns = AgentReturns()
    var mails: [String: Mail] = [:]
    var focused = "first"
    var front = outlook
    var isTyping = false
    var now = start
    private(set) var puts: [Put] = []
    private(set) var told: [String] = []

    init(_ text: String = "\n" + rest, caret: Int = 0) { open("first", text, caret: caret) }

    func open(_ name: String, _ text: String, caret: Int) {
        mails[name] = Mail(text: text, selected: caret..<caret)
        focused = name
    }

    func text(_ name: String = "first") -> String { mails[name]?.text ?? "" }

    func edit(_ text: String, selected: Range<Int>) {
        mails["first"]?.text = text
        mails["first"]?.selected = selected
    }

    func type(_ words: String, in name: String = "first") {
        guard var mail = mails[name] else { return }
        let all = mail.text as NSString
        mail.text = all.replacingCharacters(in: NSRange(location: mail.selected.lowerBound, length: mail.selected.count), with: words)
        let caret = mail.selected.lowerBound + words.utf16.count
        mail.selected = caret..<caret
        mails[name] = mail
        returns.typed(in: Self.outlook)
    }

    func field(_ name: String, part: Part = .body) -> AgentField? {
        guard let mail = mails[name], mail.isOpen else { return nil }
        let inFront = front == Self.outlook
        let text = part == .body ? mail.asked.map { $0.told(mail.text, selected: mail.selected) } : ""
        return AgentField(
            app: Self.outlook, place: part == .body ? Self.place : FieldPlace(window: Self.place.window, label: "\(part)"),
            pane: part == .body ? mail.pane : .unknown, text: text, inFront: inFront, justUsed: inFront && isTyping,
            justTyped: inFront && isTyping, selected: mail.selected)
    }

    func ask(_ id: String, in name: String = "first") throws {
        let mail = try #require(mails[name])
        let text = try #require(AgentMailText(mail.text, selected: mail.selected))
        let place = try #require(AgentPlace(app: Self.outlook, place: Self.place))
        if let before = mail.asked, before != text { mail.tasks.forEach { returns.onlyTell($0) } }
        returns.asked("token of \(id)", at: place, now: now)
        returns.found("token of \(id)", in: mail.pane)
        returns.began(id, asked: "token of \(id)", at: place, now: now)
        mails[name]?.asked = text
        mails[name]?.tasks.append(id)
        look()
    }

    func finish(_ id: String, _ reply: String?, succeeded: Bool = true) {
        if returns.ended(id, reply: reply, succeeded: succeeded) { look() } else if let reply { told.append(reply) }
        collect()
    }

    func look() {
        returns.expire(now: now)
        for name in mails.keys.sorted() {
            guard let field = field(name) else {
                mails[name]?.tasks.forEach { returns.giveUp($0) }
                continue
            }
            if let draft = returns.draft(for: field) { put(draft, in: name) } else { returns.giveUpIfChanged(field) }
        }
        collect()
    }

    private func put(_ draft: AgentReturns.Draft, in name: String) {
        puts.append(Put(text: draft.text, mail: name))
        guard var mail = mails[name] else { return }
        let range = NSRange(location: mail.selected.lowerBound, length: mail.selected.count)
        mail.text = (mail.text as NSString).replacingCharacters(in: range, with: draft.text)
        let caret = mail.selected.lowerBound + draft.text.utf16.count
        mail.selected = caret..<caret
        mails[name] = mail
        returns.put(draft, wrote: true, seen: false)
        if let seen = field(name) { returns.saw(seen) }
    }

    private func collect() { told += returns.takeGivenUp().map(\.text) }
}

struct AgentMailAcceptanceTests {
    typealias Desk = AgentMailDesk

    static let result = "Hi Bob,\n\nHere they are: 12 and 14."
    static let asked = "\n" + Desk.rest
    static let caretInQuote = (asked as NSString).range(of: "Can you").location

    static func expectOnlyTold(_ desk: Desk, _ text: String, sourceLocation: SourceLocation = #_sourceLocation) {
        for app in [Desk.outlook, Desk.safari, Desk.outlook] {
            desk.front = app
            desk.look()
        }
        #expect(desk.puts.isEmpty, "put in \(desk.puts)", sourceLocation: sourceLocation)
        #expect(desk.told == [result] && desk.returns.ids.isEmpty, "told \(desk.told)", sourceLocation: sourceLocation)
        #expect(desk.text() == text, sourceLocation: sourceLocation)
    }

    @Test(arguments: [Desk.outlook, Desk.safari], ["", "Hi,\n", "Dear Bob, "])
    func theResultGoesInAtTheCaretAndTheRestStays(front: String, before: String) throws {
        let desk = Desk(before + Self.asked, caret: before.utf16.count)
        try desk.ask("a")
        #expect(desk.puts.isEmpty, "nothing goes in before the task is done")
        desk.front = front
        desk.finish("a", Self.result)
        #expect(desk.text() == before + Self.result + Self.asked)
        #expect(desk.returns.isPut("a") && desk.told.isEmpty)
    }

    @Test func anEmailWithNothingInItYetGetsTheResult() throws {
        let desk = Desk("", caret: 0)
        try desk.ask("a")
        desk.finish("a", Self.result)
        #expect(desk.text() == Self.result && desk.told.isEmpty)
    }

    @Test func theResultGoesInOnceHoweverOftenTheEmailIsLookedAt() throws {
        let desk = Desk()
        try desk.ask("a")
        desk.front = Desk.safari
        desk.finish("a", Self.result)
        for app in [Desk.safari, Desk.outlook, Desk.outlook, Desk.safari, Desk.outlook] {
            desk.front = app
            desk.look()
        }
        #expect(desk.puts == [.init(text: Self.result, mail: "first")] && desk.told.isEmpty)
        #expect(desk.text() == Self.result + Self.asked)
    }

    static let changes: [(String, Range<Int>)] = [
        ("I did it myself." + asked, 16..<16), ("?" + asked, 1..<1), (" " + asked, 1..<1),
        (asked + "PS", 0..<0), (asked.replacingOccurrences(of: "Ann", with: "Bea"), 0..<0),
        (asked.replacingOccurrences(of: "Best,\n", with: ""), 0..<0), ("", 0..<0), ("\n", 0..<0),
    ]

    @Test(arguments: changes)
    func anEmailWhoseTextChangedGetsNothing(text: String, selected: Range<Int>) throws {
        for whileWorking in [true, false] {
            let desk = Desk()
            try desk.ask("a")
            if whileWorking {
                desk.edit(text, selected: selected)
                desk.look()
                desk.finish("a", Self.result)
            } else {
                desk.isTyping = true
                desk.finish("a", Self.result)
                #expect(desk.puts.isEmpty && desk.told.isEmpty)
                desk.edit(text, selected: selected)
                desk.isTyping = false
                desk.look()
            }
            Self.expectOnlyTold(desk, text)
        }
    }

    @Test(arguments: [1..<1, caretInQuote..<caretInQuote, 0..<3, caretInQuote..<(caretInQuote + 7)])
    func aCaretMovedOrWordsSelectedKeepTheResultOut(selected: Range<Int>) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.edit(Self.asked, selected: selected)
        desk.front = Desk.safari
        desk.finish("a", Self.result)
        Self.expectOnlyTold(desk, Self.asked)
    }

    @Test func anEmptyLineAddedIsAChangeToo() throws {
        let desk = Desk()
        try desk.ask("a")
        desk.type("\n")
        desk.front = Desk.safari
        desk.finish("a", Self.result)
        Self.expectOnlyTold(desk, "\n" + Self.asked)
    }

    @Test(arguments: ["\n", "\n\n"], [0, 7])
    func anEmptyLineAddedDoesNotHideThatTheCaretWentIntoTheQuote(lines: String, selected: Int) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.type(lines)
        let caret = Self.caretInQuote + lines.utf16.count
        desk.edit(lines + Self.asked, selected: caret..<(caret + selected))
        desk.front = Desk.safari
        desk.finish("a", Self.result)
        Self.expectOnlyTold(desk, lines + Self.asked)
    }

    @Test func wordsSelectedWhenAskedAreNeverReplaced() {
        #expect(AgentMailText(Self.asked, selected: 2..<6) == nil)
    }

    @Test func aClosedEmailGetsNothingAndNeitherDoesAnotherWithTheSameText() throws {
        for closed in [true, false] {
            let desk = Desk()
            try desk.ask("a")
            desk.open("twin", Self.asked, caret: 0)
            desk.mails["twin"]?.asked = AgentMailText(Self.asked, selected: 0..<0)
            if closed { desk.mails["first"]?.isOpen = false }
            desk.finish("a", Self.result)
            desk.look()
            #expect(desk.text("twin") == Self.asked && !desk.puts.contains { $0.mail == "twin" })
            #expect(desk.puts.count == (closed ? 0 : 1) && desk.told == (closed ? [Self.result] : []), "closed: \(closed)")
        }
    }

    @Test(arguments: [Desk.Part.subject, .recipients])
    func theSubjectAndTheRecipientsGetNothing(part: Desk.Part) throws {
        let desk = Desk()
        try desk.ask("a")
        let waits = desk.returns.ended("a", reply: Self.result, succeeded: true)
        #expect(waits)
        for front in [Desk.outlook, Desk.safari] {
            desk.front = front
            let field = try #require(desk.field("first", part: part))
            let draft = desk.returns.draft(for: field)
            #expect(draft == nil, "in front: \(front)")
        }
        desk.look()
        #expect(desk.puts == [.init(text: Self.result, mail: "first")])
    }

    @Test(arguments: [true, false])
    func typingInAnotherEmailHoldsTheResultBackWithoutTellingIt(leaves: Bool) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.open("other", "Dear Carl", caret: 9)
        desk.isTyping = true
        desk.finish("a", Self.result)
        for word in [", how", " are", " you"] {
            desk.type(word, in: "other")
            desk.look()
        }
        #expect(desk.puts.isEmpty && desk.told.isEmpty && desk.returns.ids == ["a"])
        #expect(desk.returns.isReady("a"), "it waits only for a pause")
        if leaves { desk.front = Desk.safari } else { desk.isTyping = false }
        desk.look()
        #expect(desk.text() == Self.result + Self.asked && desk.told.isEmpty)
        #expect(desk.text("other") == "Dear Carl, how are you")
    }

    @Test(arguments: [["a", "b"], ["b", "a"]])
    func askedTwiceWithWordsInBetweenOnlyTheSecondGoesIn(order: [String]) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.type("The numbers:\n")
        try desk.ask("b")
        for id in order { desk.finish(id, "Result of \(id).") }
        desk.look()
        #expect(desk.puts == [.init(text: "Result of b.", mail: "first")] && desk.told == ["Result of a."])
        #expect(desk.text() == "The numbers:\nResult of b." + Self.asked)
    }

    @Test func askedTwiceAtTheSameCaretNoResultIsLost() throws {
        let desk = Desk()
        for id in ["a", "b"] { try desk.ask(id) }
        for id in ["a", "b"] { desk.finish(id, "Result of \(id).") }
        desk.look()
        #expect((desk.puts.map(\.text) + desk.told).sorted() == ["Result of a.", "Result of b."])
        #expect(desk.text().hasSuffix(Self.asked))
    }

    @Test func twoEmailsEachGetTheirOwnResult() throws {
        let desk = Desk()
        try desk.ask("a")
        desk.open("second", Self.asked, caret: 0)
        try desk.ask("b", in: "second")
        for id in ["b", "a"] { desk.finish(id, "Result of \(id).") }
        #expect(desk.text() == "Result of a." + Self.asked && desk.text("second") == "Result of b." + Self.asked)
        #expect(desk.told.isEmpty)
    }

    @Test(arguments: [(4_000, true), (4_001, false)])
    func aResultOverFourThousandCharactersIsOnlyTold(count: Int, goesIn: Bool) throws {
        let desk = Desk()
        try desk.ask("a")
        let reply = String(repeating: "字", count: count)
        desk.finish("a", reply)
        #expect(desk.puts.count == (goesIn ? 1 : 0) && desk.told == (goesIn ? [] : [reply]))
    }

    @Test func aResultThatWaitedForADayIsOnlyTold() throws {
        let desk = Desk()
        try desk.ask("a")
        desk.isTyping = true
        desk.finish("a", Self.result)
        desk.now += 86_401
        desk.isTyping = false
        desk.look()
        Self.expectOnlyTold(desk, Self.asked)
    }

    @Test func afterARestartNoEmailIsTakenForTheOneAsked() throws {
        let desk = Desk()
        try desk.ask("a")
        let pane = try #require(desk.mails["first"]).pane
        let stored = try JSONEncoder().encode(pane)
        #expect(try JSONDecoder().decode(AgentPane.self, from: stored) == .unknown)
        desk.returns = AgentReturns()
        desk.finish("a", Self.result)
        Self.expectOnlyTold(desk, Self.asked)
    }

    @Test func claudeIsToldThatItWritesIntoAnEmailAndNothingOfTheEmail() throws {
        typealias Session = AgentReturnsSessionAcceptanceTests
        let question = "answer Bob with the numbers"
        let shell = Session.Shell(app: Desk.outlook)
        shell.ask(question, in: Desk.place)
        #expect(shell.host.settle { !shell.asked.ids.isEmpty })
        let paragraph = try Session.paragraph(behind: question, in: #require(shell.asked.prompts.first))
        #expect(paragraph.contains("email") && paragraph.contains("draft") && !paragraph.contains("chat"))
        #expect(!paragraph.contains("Numbers") && !paragraph.contains("Message body"))
        #expect(try shell.places == [#require(AgentPlace(app: Desk.outlook, place: Desk.place))])
        shell.theBoxIsUntouched()
    }

    @Test func theTaskListSaysThatItGoesBackToAnEmail() async throws {
        let back = AgentTaskReturn(to: try #require(AgentPlace(app: Desk.outlook, place: Desk.place)))
        let lines = await withInterfaceLanguage("en") { [back, back.waiting, back.putIn].map(\.line) }
        for line in lines { #expect(line.contains("email") && !line.contains("message box"), "\(line)") }
        #expect(Set(lines).count == 3 && back.isMail)
    }

    @Test(arguments: ["com.microsoft.edgemac", "com.apple.mail", "com.google.Chrome", "com.microsoft.teams2"])
    func noOtherAppIsTakenForOutlook(app: String) {
        #expect(!AgentPlace.isMail(app) && AgentPlace(app: app, place: Desk.place) == nil)
    }

    @Test func aSlackBoxWithWordsInItStillHoldsItsResultUntilItIsEmpty() throws {
        let desk = AgentReturnsDesk()
        try desk.ask("a")
        desk.type("I'll look")
        #expect(desk.finish("a", Self.result))
        desk.returns.giveUpIfChanged(desk.seen)
        desk.look()
        #expect(desk.puts.isEmpty && desk.notified.isEmpty && desk.returns.ids == ["a"], "it waits, and isn't given up like an email's")
        desk.emptyTheBox()
        desk.look()
        #expect(desk.text == Self.result && desk.puts.count == 1 && desk.notified.isEmpty)
    }
}
