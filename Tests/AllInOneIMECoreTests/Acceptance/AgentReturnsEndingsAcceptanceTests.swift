import Foundation
import Testing
@testable import AllInOneIMECore

struct AgentReturnsEndingsAcceptanceTests {
    typealias Desk = AgentReturnsDesk

    static let day: TimeInterval = 86_400
    static let cutShort = ["failed", "error", "errored", "cancelled", "canceled", "killed", "stopped", "Stopped", "FAILED"]

    @Test(arguments: [nil, "", "  \n\t\n "] as [String?])
    func anEmptyReplyPutsNothing(reply: String?) throws {
        for behind in [false, true] {
            let desk = Desk()
            try desk.ask("a")
            if behind { desk.leave() }
            #expect(!desk.finish("a", reply), "the usual notification tells it")
            desk.look()
            desk.comeBack()
            #expect(desk.puts.isEmpty && desk.returns.isEmpty)
        }
    }

    @Test(arguments: ["I couldn't finish.", nil] as [String?])
    func aTaskThatDidNotSucceedPutsNothing(reply: String?) throws {
        let desk = Desk()
        try desk.ask("a")
        #expect(!desk.finish("a", reply, succeeded: false))
        desk.look()
        desk.comeBack()
        #expect(desk.puts.isEmpty && desk.returns.isEmpty)
    }

    @Test(arguments: ["x", "é", "字", "👍"])
    func onlyAReplyOverFourThousandCharactersIsTooLong(character: String) throws {
        for (count, goesIn) in [(3_999, true), (4_000, true), (4_001, false), (20_000, false)] {
            let desk = Desk()
            try desk.ask("a")
            let reply = String(repeating: character, count: count)
            #expect(desk.finish("a", reply) == goesIn, "\(count) of \(character)")
            #expect(desk.text == (goesIn ? reply : ""), "\(count) of \(character)")
        }
    }

    @Test(arguments: ["One line.", "First.\n\nSecond.", "- one\n- two", "会议十点开始。", "Done 👍🏽"])
    func theReplyGoesInAsItIs(reply: String) throws {
        let desk = Desk()
        try desk.ask("a")
        desk.finish("a", reply)
        #expect(desk.text == reply)
    }

    @Test(arguments: cutShort)
    func aTaskThatFailedOrWasStoppedIsNotCalledDone(state: String) async {
        let session = AgentSession(sessionId: "0123456789", state: state)
        #expect(session.progress == .done && !session.succeeded, "over, without a result")
        for (language, words) in [("en", ["done", "complete"]), ("zh-Hans", ["完成了"])] {
            let title = await withInterfaceLanguage(language) { session.endedTitle(asked: "clean the logs") }
            #expect(title.contains("clean the logs"))
            for word in words { #expect(!title.lowercased().contains(word), "\(state), \(language): \(title)") }
        }
    }

    @Test(arguments: ["done", "completed", "finished"])
    func aTaskThatFinishedIsCalledDone(state: String) async {
        let session = AgentSession(sessionId: "0123456789", name: "tidy up", state: state)
        #expect(session.succeeded)
        let english = await withInterfaceLanguage("en") { session.endedTitle(asked: "clean the logs") }
        let chinese = await withInterfaceLanguage("zh-Hans") { session.endedTitle(asked: "clean the logs") }
        #expect(english == "Claude is done: tidy up" && chinese == "Claude 完成了：tidy up")
    }

    @Test(arguments: [nil, "working", "running", "blocked"] as [String?])
    func aTaskThatIsNotOverHasNotSucceeded(state: String?) {
        #expect(!AgentSession(sessionId: "0123456789", state: state).succeeded)
    }

    @Test(arguments: [false, true])
    func aPlaceIsForgottenAfterADay(finished: Bool) throws {
        let desk = Desk()
        desk.type("mine")
        try desk.ask("a")
        if finished { desk.finish("a", "Done at last.") }
        desk.returns.expire(now: Desk.start + Self.day - 60)
        #expect(desk.returns.ids == ["a"], "a day isn't over")
        desk.returns.expire(now: Desk.start + Self.day + 60)
        #expect(desk.returns.isEmpty)
        #expect(finished || !desk.finish("a", "Done at last."), "the usual notification tells it")
        desk.emptyTheBox()
        desk.look()
        #expect(desk.puts.isEmpty && desk.notified == (finished ? ["Done at last."] : []))
    }

    @Test func aTaskAskedElsewhereIsNotKept() throws {
        let desk = Desk()
        try desk.ask("a")
        #expect(!desk.finish("asked in a terminal", "Hello."))
        desk.look()
        #expect(desk.puts.isEmpty && desk.returns.ids == ["a"])
    }

    enum Leaving: CaseIterable { case stays, leaves, leavesTellingTheOldText }

    @Test(arguments: Leaving.allCases)
    func severalResultsForOneBoxGoInOneAfterTheOther(leaving: Leaving) throws {
        let desk = Desk()
        for id in ["a", "b", "c"] { try desk.ask(id) }
        if leaving != .stays { desk.leave(told: leaving == .leaves ? nil : "\n") }
        for id in ["b", "a", "c"] { #expect(desk.finish(id, "Result of \(id).")) }
        for _ in 0..<3 { desk.look() }
        #expect(desk.puts.count == 1 && desk.overwritten.isEmpty, "one box holds one result")
        #expect(["a", "b", "c"].filter { desk.returns.isPut($0) }.count <= 1, "the ones that wait aren't said to be in")
        for round in 1...3 {
            desk.comeBack()
            #expect(desk.puts.count == round, "\(desk.puts.map(\.text))")
            desk.look()
            desk.emptyTheBox()
        }
        for _ in 0..<3 { desk.look() }
        #expect(desk.puts.map(\.text).sorted() == ["a", "b", "c"].map { "Result of \($0)." } && desk.overwritten.isEmpty)
        #expect(desk.returns.isEmpty)
    }

    @Test func resultsForTwoConversationsKeepApart() throws {
        let desk = Desk()
        try desk.ask("a")
        desk.open = Desk.plans
        desk.look()
        try desk.ask("b")
        desk.finish("a", "For Ann.")
        #expect(desk.puts.isEmpty, "Ann's box isn't on screen")
        desk.finish("b", "For the channel.")
        #expect(desk.text(in: Desk.plans) == "For the channel." && desk.text(in: Desk.ann).isEmpty)
        desk.comeBack(to: Desk.ann)
        #expect(desk.text(in: Desk.ann) == "For Ann." && desk.puts.count == 2)
    }

    @Test(arguments: 0..<200, [true, false])
    func whateverTheUserDoesNothingOfTheirsIsLostAndEveryResultArrivesOnce(seed: Int, boxIsAlwaysTold: Bool) throws {
        var walk = AgentReturnsWalk(seed: UInt64(seed), boxIsAlwaysTold: boxIsAlwaysTold)
        for _ in 0..<80 { try walk.step() }
        walk.endOfTheDay()
        let desk = walk.desk
        #expect(desk.triesInUse.isEmpty && desk.notified.isEmpty, "\(walk.steps)")
        #expect(desk.triesUntold.isEmpty, "\(walk.steps)")
        #expect(desk.overwritten.isEmpty, "\(walk.steps)")
        for put in desk.puts { #expect(walk.askedIn[put.text] == put.chat, "\(put): \(walk.steps)") }
        #expect(desk.puts.map(\.text).sorted() == walk.askedIn.keys.sorted(), "\(walk.steps)")
        #expect(desk.returns.isEmpty, "\(walk.steps)")
    }
}

struct AgentReturnsWalk {
    let desk = AgentReturnsDesk()
    var askedIn: [String: AgentReturnsDesk.Chat] = [:]
    var steps: [String] = []
    private var working: [String] = []
    private var over: [String] = []
    private var random: SplitMix64
    private let chats = [AgentReturnsDesk.ann, AgentReturnsDesk.secondAnn, AgentReturnsDesk.plans, AgentReturnsDesk.plansThread]
    private let boxIsAlwaysTold: Bool
    private var seenText = ""

    init(seed: UInt64, boxIsAlwaysTold: Bool) {
        random = SplitMix64(seed: seed)
        self.boxIsAlwaysTold = boxIsAlwaysTold
    }

    private var inSlack: Bool { desk.front == AgentReturnsDesk.slack }
    private var canAsk: Bool { inSlack && desk.telling == .everything && askedIn.count < 5 }

    mutating func step() throws {
        switch Int.random(in: 0..<(boxIsAlwaysTold ? 12 : 14), using: &random) {
        case 0 where inSlack: note("types") { $0.type("word ") }
        case 1 where inSlack: empty("sends")
        case 2 where inSlack: empty("deletes")
        case 3 where inSlack: leave()
        case 4 where !inSlack: note("comes back") { $0.comeBack() }
        case 5 where inSlack: open(chats[Int.random(in: 0..<chats.count, using: &random)])
        case 6: look()
        case 7 where !working.isEmpty: finish(working.remove(at: Int.random(in: 0..<working.count, using: &random)))
        case 8 where canAsk: try ask()
        case 9: use(desk.use == .quiet ? AgentReturnsDesk.atTheKeys.randomElement(using: &random) ?? .both : .quiet)
        case 10: news()
        case 11: reportAgain()
        case 12, 13: tell(desk.telling == .everything ? AgentReturnsDesk.Telling.untold.randomElement(using: &random) ?? .noAddress : .everything)
        default: return
        }
    }

    mutating func endOfTheDay() {
        use(.quiet)
        tell(.everything)
        if !inSlack { note("comes back") { $0.comeBack() } }
        for id in working { finish(id) }
        working = []
        for chat in chats {
            open(chat)
            for _ in 0...askedIn.count { empty("sends") }
        }
        look()
    }

    private mutating func note(_ what: String, _ act: (AgentReturnsDesk) -> Void) {
        steps.append(what)
        act(desk)
    }

    private mutating func look() {
        note("look") { $0.look() }
        seenText = desk.text
    }

    private mutating func empty(_ how: String) {
        look()
        note(how) { $0.emptyTheBox() }
        if how == "deletes" { desk.returns.typed(in: AgentReturnsDesk.slack) }
        look()
    }

    private mutating func open(_ chat: AgentReturnsDesk.Chat) {
        note("opens \(chat.label), \(chat.thread ?? chat.channel)") { $0.open = chat }
        look()
    }

    private mutating func leave() {
        let old = Bool.random(using: &random)
        let told = seenText.isEmpty ? desk.emptyBox : seenText
        note(old ? "leaves, telling \(told.debugDescription)" : "leaves") { $0.leave(told: old ? told : nil) }
    }

    private mutating func finish(_ id: String) {
        note("\(id) is done") { $0.finish(id, "Result of \(id).") }
        over.append(id)
        if inSlack { seenText = desk.text }
    }

    private mutating func reportAgain() {
        guard let id = over.randomElement(using: &random) else { return }
        let succeeded = Bool.random(using: &random)
        note("\(id) is done again") { $0.finish(id, "Something else about \(id).", succeeded: succeeded) }
        if inSlack { seenText = desk.text }
    }

    private mutating func use(_ use: AgentReturnsDesk.Use) { note("\(use) at the keys") { $0.use = use } }

    private mutating func tell(_ telling: AgentReturnsDesk.Telling) { note("the box tells \(telling)") { $0.telling = telling } }

    private mutating func news() {
        let title = AgentReturnsDesk.titles.randomElement(using: &random) ?? ""
        note("the title says \(title)") { $0.title = title }
    }

    private mutating func ask() throws {
        let id = "task \(askedIn.count)"
        steps.append("asks \(id)")
        askedIn["Result of \(id)."] = desk.open
        working.append(id)
        try desk.ask(id)
        seenText = desk.text
    }
}
