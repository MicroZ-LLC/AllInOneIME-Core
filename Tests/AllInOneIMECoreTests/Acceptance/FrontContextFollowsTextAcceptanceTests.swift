import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextFollowsTextAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell

    static let windowChip = "Notes: window text, 4 lines"
    static let windowLines = ["Eggs", "Bread \(Suite.marker)", "Coffee"]

    static func rows(_ field: Field) -> [String] {
        field.host.panel?.rows.map { ProcessWideNames.leftOut(of: $0) }.map { "\($0.label) \($0.text) | \($0.comment)" } ?? []
    }

    static func sentTheWindow(_ field: Field) -> Bool {
        field.model.requests.contains { request in windowLines.contains { request.prompt.contains($0) } }
    }

    static func without(english: Bool = false) -> Field {
        Field(Shell(nil), config: Suite.config(switchOn: false), english: english)
    }

    @Test func point13_deletedPointerThenOtherTextSendsNothingOfTheWindow() async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window))
        field.type("@")
        field.write(pinyin: "zhege")
        #expect(field.host.composer.draft == "@这个", "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Self.windowChip) }, "\(Rig.shown(field))")
        field.press(backspaceKey)
        field.press(backspaceKey)
        #expect(field.host.composer.draft == "@", "\(field.host.composer.draft)")
        field.write(pinyin: "jintiantianqizenmeyang")
        #expect(field.host.composer.draft == "@今天天气怎么样", "\(field.host.composer.draft)")
        await field.wait(0.8)
        let today = await Rig.today(Rig.Request("", "今天天气怎么样", pinyin: "jintiantianqizenmeyang"))
        #expect(Rig.withoutSecond(Rig.texts(field)) == today.rows, "now: \(Rig.texts(field)); usual: \(today.rows)")
        #expect(Rig.secondIndex(field) == Rig.plainIndex(field).map { $0 + 1 }, "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == today.highlighted, "\(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil, "the request wasn't sent")
        #expect(!Self.sentTheWindow(field), "the window went: \(sent ?? "")")
        #expect(sent == today.sent, "now: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
    }

    @Test func point13_setAsideComesBackWhenTheTextPointsAgain() async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window))
        field.type("@")
        field.write(pinyin: "zhege")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Self.windowChip) }, "\(Rig.shown(field))")
        field.write(pinyin: "jintiantianqizenmeyang")
        #expect(field.host.composer.draft == "@这个今天天气怎么样", "\(field.host.composer.draft)")
        await field.wait(0.8)
        #expect(Rig.secondIndex(field) != 0 && Rig.secondIndex(field) == Rig.plainIndex(field).map { $0 + 1 },
                "not pointing, the second row isn't right after Ask AI: \(Rig.shown(field))")
        for _ in 0..<7 { field.press(backspaceKey) }
        #expect(field.host.composer.draft == "@这个", "\(field.host.composer.draft)")
        #expect(Rig.secondIndex(field) == 0 && Rig.highlighted(field) == Rig.second, "not first again: \(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt ?? ""
        #expect(Self.sentTheWindow(field), "the window didn't go once the text pointed again: \(sent)")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test(arguments: [true, false])
    func point13_estoOnTheWayToEstoyNeverPutsTheSecondRowFirst(oneAt: Bool) async throws {
        typealias Rig = AskRowsRig
        let request = Rig.Request(oneAt ? "" : "question", "estoy cansado")
        let today = await Rig.today(request)
        let field = Field(Shell(Suite.window), english: true)
        request.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads > 0 }, "never read")
        await field.wait(0.5)
        #expect(field.shell.reads == 1, "read \(field.shell.reads) times")
        #expect(!Rig.panels(field).contains { Rig.texts($0).first == Rig.second }, "the second row was first on the way")
        let sent = await field.returnSends()?.prompt
        #expect(sent == today.sent, "now: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(!Self.sentTheWindow(field), "the window went")
        #expect(!Rig.headerShown(field, Suite.reading), "\(field.headersShown)")
    }

    @Test func point13_pauseOnEstoThenEstoySendsNothingOfTheWindow() async {
        let field = Field(Shell(Suite.window), english: true)
        field.pick("question")
        field.type("esto")
        await field.wait(1.0)
        field.type("y cansado")
        #expect(field.host.composer.draft == "@question estoy cansado", "\(field.host.composer.draft)")
        await field.wait(1.0)
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil, "the request wasn't sent")
        #expect(!Self.sentTheWindow(field), "the window went: \(sent ?? "")")
    }

    @Test(arguments: [false, true])
    func point14_firstRowDoesNotChangeWhileReading(english: Bool) async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window, held: true), english: english)
        defer { field.shell.letGo(2) }
        field.type("@")
        if english { field.type("summarize this") } else { field.write(pinyin: "zongjiezhege") }
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Suite.reading) }, "never read: \(Rig.shown(field))")
        await field.wait(0.6)
        #expect(Rig.comment(field).contains(Suite.reading), "the read ended: \(Rig.shown(field))")
        let rows = Rig.texts(field)
        #expect(rows.first == Rig.second && Rig.highlighted(field) == Rig.second, "while reading: \(Rig.shown(field))")
        let reading = Rig.panels(field).filter { panel in panel.rows.contains { $0.text == Rig.second && $0.comment.contains(Suite.reading) } }
        let pointing = english ? reading.filter { Rig.texts($0).first == Rig.second } : reading
        #expect(!pointing.isEmpty)
        for panel in pointing {
            #expect(Rig.texts(panel) == rows, "while reading: \(Rig.texts(panel)); then: \(rows)")
            #expect(Rig.highlighted(panel) == Rig.second, "highlighted while reading: \(Rig.highlighted(panel) ?? "none")")
        }
        field.shell.letGo()
        #expect(await field.settle { Rig.comment(field).contains(Self.windowChip) }, "\(Rig.shown(field))")
        #expect(Rig.texts(field) == rows, "once read: \(Rig.texts(field)); while reading: \(rows)")
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
    }

    @Test(arguments: ["@please improve this sentence"])
    func point15_improveThisSentenceBehavesAsBefore(keys: String) async throws {
        typealias Rig = AskRowsRig
        let today = Self.without(english: true)
        today.type(keys)
        await today.wait(1.0)
        let field = Field(Shell(Suite.window), english: true)
        field.type(keys)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await Rig.readAfterThePause(field), "not read after the pause: read \(field.shell.reads); \(Rig.shown(field))")
        await field.wait(Rig.quiet)
        #expect(field.host.composer.draft == today.host.composer.draft, "\(field.host.composer.draft)")
        #expect(field.shell.reads == 1, "read \(field.shell.reads) times")
        #expect(Rig.withoutSecond(Rig.texts(field)) == Rig.texts(today), "rows now: \(Rig.texts(field)); before: \(Rig.texts(today))")
        #expect(Rig.secondIndex(field) == Rig.plainIndex(field).map { $0 + 1 }, "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.highlighted(today), "the chosen row moved: \(Rig.shown(field))")
        #expect(field.header == today.header, "header now: \(field.header); before: \(today.header)")
        let todaySent = await today.returnSends()?.prompt
        let sent = await field.returnSends()?.prompt
        #expect(sent == todaySent, "sent now: \(sent ?? "nil"); before: \(todaySent ?? "nil")")
        #expect(!Self.sentTheWindow(field), "the window went: \(sent ?? "")")
        #expect(field.host.composer.draft == today.host.composer.draft, "\(field.host.composer.draft)")
    }

    @Test func point15_improveCommandWithAColonBehavesAsBefore() async throws {
        typealias Rig = AskRowsRig
        let keys = "@improve this sentence: I has a apple"
        let today = Self.without(english: true)
        today.type(keys)
        await today.wait(1.0)
        let field = Field(Shell(Suite.window), english: true)
        field.type(keys)
        await field.wait(1.0)
        #expect(field.host.composer.draft == keys, "\(field.host.composer.draft)")
        #expect(field.host.composer.draft == today.host.composer.draft, "before: \(today.host.composer.draft)")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Rig.everShownSecond(field), "a second row: \(Rig.shown(field))")
        #expect(Self.rows(field) == Self.rows(today), "rows now: \(Self.rows(field)); before: \(Self.rows(today))")
        #expect(field.host.panel?.highlighted == today.host.panel?.highlighted, "the chosen row moved: \(Rig.shown(field))")
        #expect(field.header == today.header, "header now: \(field.header); before: \(today.header)")
        #expect(!field.headersShown.contains { $0.contains(Suite.reading) || $0.contains(Self.windowChip) }, "\(field.headersShown)")
        let todaySent = await today.returnSends()?.prompt
        let sent = await field.returnSends()?.prompt
        #expect(todaySent != nil, "the premise: ⏎ improves the typed text where the feature can't act")
        #expect(sent == todaySent, "sent now: \(sent ?? "nil"); before: \(todaySent ?? "nil")")
        #expect(sent?.contains("I has a apple") == true, "the typed text didn't go: \(sent ?? "nil")")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "at the key: asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Self.sentTheWindow(field), "the window went: \(sent ?? "")")
    }

    @Test(arguments: ["translate"])
    func point16_actionKeyAtOnceShowsTheChipAndTheNextSends(command: String) async {
        let keys: (Field) -> Void = { field in
            if command.isEmpty { field.type("@") } else { field.pick(command) }
            field.type(command == "translate" ? "this" : "summarize this")
        }
        let paused = Field(Shell(Suite.window), english: true)
        keys(paused)
        #expect(await paused.settle { paused.header.contains(Self.windowChip) }, "no chip after a pause: \(paused.header)")
        let pausedSent = await paused.returnSends()?.prompt

        let field = Field(Shell(Suite.window), english: true)
        keys(field)
        let draft = field.host.composer.draft
        #expect(field.shell.asks == 0, "asked before the pause or the key: \(field.shell.asks)")
        field.press(FakeHost.enter)
        #expect(await field.settle { field.header.contains(Self.windowChip) }, "the chip: \(field.header)")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "sent with the key that brought the window: \(field.model.requests.map(\.prompt))")
        #expect(field.host.composer.draft == draft, "the draft: \(field.host.composer.draft)")
        let again = { field.noticesSaid.filter { $0.localizedCaseInsensitiveContains("again") } }
        #expect(again().count == 1, "the notice: \(field.noticesSaid)")
        if command.isEmpty {
            #expect(field.host.panel?.rows.isEmpty == false, "One @'s rows are gone: a row was picked")
            #expect(Self.rows(field).first?.contains("Ask AI") == true, "first once read: \(Self.rows(field))")
        }
        field.press(FakeHost.enter)
        #expect(await field.settle { !field.model.requests.isEmpty }, "the second action key sent nothing")
        #expect(Self.sentTheWindow(field), "sent without the window: \(field.model.requests.map(\.prompt))")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(again().count == 1, "the notice again: \(field.noticesSaid)")
        let sent = field.model.requests.first?.prompt
        #expect(sent == pausedSent, "⏎ at once, then ⏎: \(sent ?? "nil"); a pause, then ⏎: \(pausedSent ?? "nil")")
        if command.isEmpty {
            #expect(sent?.contains("summarize this") == true, "the AI wasn't asked the request: \(sent ?? "nil")")
        }
    }

    @Test(arguments: ["", "question"])
    func point16_actionKeyAtOnceActsOnTheRowsAsShown(command: String) async throws {
        typealias Rig = AskRowsRig
        let request = Rig.Request(command, "summarize this")
        let today = Rig.switchedOff(english: true)
        request.write(today)
        let todaySent = await today.returnSends()?.prompt

        let field = Field(Shell(Suite.window), english: true)
        request.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        let shown = field.host.panel
        #expect(Rig.texts(shown).first != Rig.second && Rig.highlighted(shown) != Rig.second, "before the pause: \(Rig.shown(field))")
        field.press(FakeHost.enter)
        let sent = await Rig.sent(field)
        #expect(sent != nil, "⏎ sent nothing")
        #expect(sent == todaySent, "now: \(sent ?? "nil"); without the feature: \(todaySent ?? "nil")")
        await field.wait(Rig.quiet)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(!Self.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
        #expect(!field.noticesSaid.contains { $0.localizedCaseInsensitiveContains("again") }, "\(field.noticesSaid)")
    }

    @Test func point17_pauseOnAPointerThatEndsTheTextShowsTheChip() async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window), english: true)
        field.type("@summarize this")
        let typed = Date()
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(Rig.secondIndex(field) != 0 && Rig.secondIndex(field) == Rig.plainIndex(field).map { $0 + 1 },
                "before the pause: \(Rig.shown(field))")
        #expect(field.shell.asks == 0, "asked before the pause: \(field.shell.asks)")
        let askedEarly = await field.settle(0.3) { field.shell.asks > 0 }
        #expect(!askedEarly, "asked before 0.5 s")
        #expect(await field.settle { Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Self.windowChip) },
                "after the pause: \(Rig.shown(field))")
        let elapsed = Date().timeIntervalSince(typed)
        #expect(elapsed >= 0.45, "first after \(elapsed) s")
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(field.model.requests.isEmpty, "sent without the action key")
        #expect(field.host.composer.draft == "@summarize this", "\(field.host.composer.draft)")
    }

    @Test(arguments: ["improve"])
    func point18_iKnowThatNeverAsks(command: String) async {
        let keys: (Field) -> Void = { field in
            if command.isEmpty { field.type("@") } else { field.pick(command) }
            field.type("I know that")
        }
        let today = Self.without(english: true)
        keys(today)
        await today.wait(1.0)
        let todaySent = await today.returnSends()?.prompt

        let field = Field(Shell(Suite.window), english: true)
        keys(field)
        await field.wait(1.0)
        #expect(field.shell.asks == 0, "asked \(field.shell.asks) times")
        let sent = await field.returnSends()?.prompt
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked at the action key: \(field.shell.asks)")
        #expect(!field.headersShown.contains(Suite.reading), "\(field.headersShown)")
        #expect(sent == todaySent, "sent now: \(sent ?? "nil"); before: \(todaySent ?? "nil")")
    }

    @Test func point18_iKnowThatKeepsOneAtsUsualOrder() async {
        await AskRowsRig.expectUsualOrder(AskRowsRig.Request("", "I know that"))
    }
}
