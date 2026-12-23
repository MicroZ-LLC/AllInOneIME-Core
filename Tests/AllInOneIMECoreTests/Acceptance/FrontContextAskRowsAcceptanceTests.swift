import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let neverEnds: TimeInterval = 3600

    static let summarizeXia = Request("", "总结下", pinyin: "zongjiexia")

    static func summarizeThis(_ command: String) -> Request { Request(command, "总结这个", pinyin: "zongjiezhege") }

    static func reading(_ request: Request, answer: FrontContext? = Suite.window) async throws -> Field {
        let field = Field(Shell(answer, held: true), english: request.english)
        request.write(field)
        guard Rig.secondIndex(field) != nil else {
            field.shell.letGo(3)
            try #require(Bool(false), "no \"\(Rig.second)\" row: \(Rig.shown(field))")
            return field
        }
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.reading) }, "not read: \(Rig.shown(field))")
        return field
    }

    @Test func r10_1_readAfterATypingPauseNotPerKey() async throws {
        let field = Field(Shell(Suite.window), english: true)
        field.type("@what about i")
        let typed = Date()
        field.type("t")
        #expect(field.shell.asks == 0, "read with a key: asked \(field.shell.asks)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 }, "not read after the pause")
        #expect(Date().timeIntervalSince(typed) >= 0.45, "read \(Date().timeIntervalSince(typed)) s after the last key")
        await field.wait(Rig.quiet)
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(field.model.requests.isEmpty, "sent: \(Rig.prompts(field))")
    }

    @Test func r10_1_aPauseThatEndsAfterTheNextKeyReadsNothing() async {
        let field = Field(Shell(Suite.window), english: true)
        field.host.session.services.frontPause = 0
        field.type("@what about i")
        let ended = field.host.waitForAnswer { event in
            if case .task(_, .frontPaused) = event { true } else { false }
        }
        #expect(ended, "no key before the last one started a pause")
        field.host.session.services.frontPause = Self.neverEnds
        field.type("t")
        await field.wait(Rig.quiet)
        #expect(field.shell.asks == 0, "read while the text was still typed: asked \(field.shell.asks)")
    }

    @Test func r10_1_aGoodReadStandsWhileTheTextIsEdited() async throws {
        let field = Field(Shell(Suite.window))
        Self.summarizeXia.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        field.write(pinyin: "zhege")
        #expect(field.host.composer.draft == "@总结下这个", "\(field.host.composer.draft)")
        await field.wait(Rig.quiet)
        #expect(Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Rig.windowChip), "\(Rig.shown(field))")
        #expect(field.shell.asks == 1, "read again: asked \(field.shell.asks) times")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(Rig.windowLine) == true, "\(sent ?? "nothing sent")")
    }

    @Test(arguments: [false, true])
    func r10_2_questionsTwoRowsInTheOrderTheWordsChoose(points: Bool) async throws {
        let request = Request("question", points ? "总结下这个" : "总结下", pinyin: points ? "zongjiexiazhege" : "zongjiexia")
        let field = Field(Shell(Suite.window))
        request.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        let first = points ? [Rig.second, Rig.plain] : [Rig.plain, Rig.second]
        #expect(Array(Rig.texts(field).prefix(2)) == first, "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == first[0], "\(Rig.shown(field))")
    }

    @Test(arguments: [false, true], [false, true])
    func r10_2_theOrderNeverChangesWithWhatTheReadAnswered(points: Bool, readable: Bool) async throws {
        let field = try await Self.reading(points ? Self.summarizeThis("") : Self.summarizeXia, answer: readable ? Suite.window : nil)
        defer { field.shell.letGo(2) }
        let rows = Rig.texts(field), chosen = Rig.highlighted(field)
        #expect((rows.first == Rig.second) == points, "\(Rig.shown(field))")
        field.shell.letGo()
        #expect(await field.settle { Rig.comment(field).contains(readable ? Rig.windowChip : Rig.cantRead) }, "\(Rig.shown(field))")
        #expect(Rig.texts(field) == rows, "once read: \(Rig.texts(field)); while reading: \(rows)")
        #expect(Rig.highlighted(field) == chosen, "once read: \(Rig.shown(field)); while reading: \(chosen ?? "none")")
    }

    @Test(arguments: Rig.Way.allCases, ["", "question"])
    func point28_aKeyOnTheSecondRowWhileReadingSendsOnceTheReadAnswers(way: Rig.Way, command: String) async throws {
        let field = try await Self.reading(Self.summarizeThis(command))
        defer { field.shell.letGo(2) }
        let draft = field.host.composer.draft
        Rig.pick(field, row: try #require(Rig.secondIndex(field)), by: way)
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "\(way) while \"Reading…\" showed sent: \(Rig.prompts(field))")
        #expect(field.host.composer.draft == draft, "\(way): the draft: \(field.host.composer.draft)")
        field.shell.letGo()
        let sent = await Rig.sent(field)
        #expect(sent?.contains(Rig.windowLine) == true, "\(way): once read: \(sent ?? "nothing sent")")
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(!field.noticesSaid.contains { $0.localizedCaseInsensitiveContains("again") }, "\(field.noticesSaid)")
    }

    @Test(arguments: ["", "question"])
    func point29_theSecondRowShownFirstTheKeyBeforeThePauseSendsWithTheWindow(command: String) async throws {
        let field = Field(Shell(Suite.window))
        Self.summarizeThis(command).write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(Rig.secondIndex(field) == 0 && Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        field.press(FakeHost.enter)
        let sent = await Rig.sent(field)
        #expect(sent?.contains(Rig.windowLine) == true, "\(sent ?? "nothing sent")")
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.reads == 1, "read \(field.shell.reads) times")
    }

    static let drops = ["the text edited", "the highlight moved", "the draft ended", "another app"]

    @Test(arguments: drops, ["", "question"])
    func point30_aHeldKeyIsDropped(how: String, command: String) async throws {
        let field = try await Self.reading(Self.summarizeThis(command))
        defer { field.shell.letGo(2) }
        field.press(FakeHost.enter)
        await field.wait(0.3)
        switch how {
        case "the text edited": field.write(pinyin: "zhege")
        case "the highlight moved": field.press(FakeHost.down)
        case "the draft ended": field.press(FakeHost.escape)
        default:
            field.host.send(.blur)
            field.host.app = "com.example.other"
            field.host.focus()
        }
        field.shell.letGo()
        await field.settle(2) { !field.model.requests.isEmpty }
        #expect(field.model.requests.isEmpty, "\(how): the held key sent: \(Rig.prompts(field))")
        if how == "the highlight moved" {
            #expect(Rig.highlighted(field) == Rig.plain, "the highlight left its row: \(Rig.shown(field))")
        }
    }

    @Test(arguments: Rig.Way.allCases)
    func point31_nothingReadableTheDimmedRowsKeysSendNothing(way: Rig.Way) async throws {
        let today = await Rig.today(Self.summarizeXia, row: Rig.plain)
        let field = Field(Shell(nil))
        Self.summarizeXia.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        let row = try #require(Rig.secondIndex(field))
        #expect(row == Rig.plainIndex(field).map { $0 + 1 }, "not in its place: \(Rig.shown(field))")
        let draft = field.host.composer.draft
        Rig.pick(field, row: row, by: way)
        #expect(await Rig.sendsNothing(field), "\(way): the dimmed row sent: \(Rig.prompts(field))")
        #expect(field.host.composer.draft == draft, "\(way): the draft: \(field.host.composer.draft)")
        #expect(Rig.secondIndex(field) == row && Rig.comment(field).contains(Rig.cantRead), "\(Rig.shown(field))")
        #expect(Rig.toldCantRead(field), "\(way): not told: \(field.noticesSaid); \(Rig.statusLine(field.host.panel))")
        Rig.move(field, to: try #require(Rig.plainIndex(field)))
        let sent = await field.returnSends()?.prompt
        #expect(sent == today.sent, "Ask AI: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
    }

    @Test func point31_theDimmedRowIsDrawnDimmed() async throws {
        let readable = Field(Shell(Suite.window))
        Self.summarizeThis("").write(readable)
        try #require(Rig.secondIndex(readable) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(readable))")
        #expect(await readable.settle { Rig.comment(readable).contains(Rig.windowChip) }, "\(Rig.shown(readable))")
        #expect(Rig.secondRow(readable)?.kind != .original, "dimmed with the window read: \(Rig.shown(readable))")

        let field = Field(Shell(nil))
        Self.summarizeThis("").write(field)
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        #expect(Rig.secondRow(field)?.kind == .original, "not drawn dimmed: \(String(describing: Rig.secondRow(field)))")
    }

    @Test func point32_aHeldKeyThenNothingReadableSendsNothing() async throws {
        let field = try await Self.reading(Self.summarizeXia, answer: nil)
        defer { field.shell.letGo(2) }
        Rig.move(field, to: try #require(Rig.secondIndex(field)))
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        let draft = field.host.composer.draft
        field.press(FakeHost.tab)
        await field.wait(0.3)
        field.shell.letGo()
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        #expect(await Rig.sendsNothing(field), "the held key sent: \(Rig.prompts(field))")
        #expect(Rig.toldCantRead(field), "not told: \(field.noticesSaid); \(Rig.statusLine(field.host.panel))")
        #expect(Rig.highlighted(field) == Rig.second, "the highlight moved: \(Rig.shown(field))")
        #expect(field.host.composer.draft == draft, "the draft: \(field.host.composer.draft)")
    }

    @Test func point33_questionEditedSoItNoLongerPointsThePlainRowFirst() async throws {
        let today = Rig.switchedOff(english: false)
        Self.summarizeThis("question").write(today)
        today.press(backspaceKey)
        today.press(backspaceKey)
        let todaySent = await today.returnSends()?.prompt

        let field = Field(Shell(nil))
        Self.summarizeThis("question").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        field.press(backspaceKey)
        field.press(backspaceKey)
        #expect(field.host.composer.draft == "@question 总结", "\(field.host.composer.draft)")
        await field.wait(Rig.quiet)
        #expect(Array(Rig.texts(field).prefix(2)) == [Rig.plain, Rig.second], "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.plain, "\(Rig.shown(field))")
        #expect(Rig.comment(field).contains(Rig.cantRead), "the second row enabled again: \(Rig.shown(field))")
        #expect(field.shell.asks == 1, "read again: asked \(field.shell.asks) times")
        let sent = await field.returnSends()?.prompt
        #expect(sent == todaySent, "now: \(sent ?? "nil"); without the feature: \(todaySent ?? "nil")")
    }

    @Test func point33_oneAtEditedSoItNoLongerPointsKeepsTheUsualOrder() async throws {
        let today = Rig.switchedOff(english: false)
        Self.summarizeThis("").write(today)
        today.press(backspaceKey)
        today.press(backspaceKey)
        await today.wait(Rig.quiet)
        let todayRows = Rig.texts(today), todayChosen = Rig.highlighted(today)
        let todaySent = await today.returnSends()?.prompt

        let field = Field(Shell(nil))
        Self.summarizeThis("").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        field.press(backspaceKey)
        field.press(backspaceKey)
        #expect(field.host.composer.draft == "@总结", "\(field.host.composer.draft)")
        await field.wait(Rig.quiet)
        #expect(Rig.withoutSecond(Rig.texts(field)) == todayRows, "now: \(Rig.texts(field)); usual: \(todayRows)")
        #expect(Rig.secondIndex(field) == Rig.plainIndex(field).map { $0 + 1 }, "\(Rig.shown(field))")
        #expect(Rig.comment(field).contains(Rig.cantRead), "the second row enabled again: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == todayChosen, "\(Rig.shown(field))")
        #expect(field.shell.asks == 1, "read again: asked \(field.shell.asks) times")
        let sent = await field.returnSends()?.prompt
        #expect(sent == todaySent, "now: \(sent ?? "nil"); without the feature: \(todaySent ?? "nil")")
    }

    @Test(arguments: ["", "question"])
    func point34_afterNothingReadableAPastedScreenshotGoesWithAskAI(command: String) async throws {
        let field = Field(Shell(nil), recognizer: Suite.Recognizer())
        field.host.clipboard = .image(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        Self.summarizeThis(command).write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        field.press(FakeHost.controlV)
        #expect(await field.settle { field.headersShown.contains { $0.contains("Screenshot") } && !field.host.composer.readingScreenshot },
                "the screenshot wasn't attached: \(field.header)")
        #expect(Rig.secondIndex(field) == nil, "the second row beside the screenshot: \(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains("Invoice 2291") == true, "the screenshot didn't go: \(sent ?? "nothing sent")")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func r10_6_theSecondRowHighlightedBeforeThePauseIsTheRowActedOn() async throws {
        let field = Field(Shell(Suite.window), english: true)
        field.type("@summarize this")
        let row = try #require(Rig.secondIndex(field), "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        Rig.move(field, to: row)
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        field.press(FakeHost.enter)
        let sent = await Rig.sent(field)
        #expect(sent?.contains(Rig.windowLine) == true, "\(sent ?? "nothing sent")")
        await field.wait(0.5)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
    }

    @Test(arguments: ["the field loses the focus", "the Mac locks"])
    func r10_8_aPendingPauseIsDropped(how: String) async throws {
        let field = Field(Shell(Suite.window), english: true)
        field.type("@summarize this")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        if how == "the Mac locks" { field.host.userAway() } else { field.host.send(.blur) }
        await field.wait(1.0)
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(how): asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(field.model.requests.isEmpty, "\(how): sent \(Rig.prompts(field))")
    }

    @Test func r10_8_aPendingReadIsDroppedWhenTheDraftIsPutAway() async throws {
        let field = try await Self.reading(Self.summarizeThis(""))
        defer { field.shell.letGo(2) }
        field.press(FakeHost.enter)
        await field.wait(0.3)
        field.host.send(.blur)
        field.shell.letGo()
        await field.wait(0.5)
        field.host.focus()
        await field.settle(2) { !field.model.requests.isEmpty }
        #expect(field.model.requests.isEmpty, "sent after the draft was put away: \(Rig.prompts(field))")
    }

    @Test(arguments: [false, true], [false, true])
    func r10_9_aMovedHighlightStaysWhenTheReadFinishes(toSecond: Bool, readable: Bool) async throws {
        let field = try await Self.reading(Self.summarizeXia, answer: readable ? Suite.window : nil)
        defer { field.shell.letGo(2) }
        if toSecond {
            Rig.move(field, to: try #require(Rig.secondIndex(field)))
        } else {
            field.press(FakeHost.down)
        }
        let moved = try #require(Rig.highlighted(field), "nothing highlighted: \(Rig.shown(field))")
        field.shell.letGo()
        #expect(await field.settle { Rig.comment(field).contains(readable ? Rig.windowChip : Rig.cantRead) }, "\(Rig.shown(field))")
        await field.wait(0.3)
        #expect(Rig.highlighted(field) == moved, "moved to \(moved), now: \(Rig.shown(field))")
    }
}

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsSlowAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    @Test func slow_aReadThatTimesOutIsNothingReadable() async throws {
        let request = Request("", "总结这个", pinyin: "zongjiezhege")
        let today = await Rig.today(request, row: Rig.plain)
        let field = Field(Shell(Suite.window, held: true))
        defer { field.shell.letGo(3) }
        request.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        let rows = Rig.texts(field)
        #expect(await field.settle { field.shell.reads == 1 }, "not read")
        let started = Date()
        field.press(FakeHost.enter)
        let dimmed = await field.settle(FrontContext.timeout + Suite.patience) { Rig.comment(field).contains(Rig.cantRead) }
        #expect(dimmed, "not dimmed after the time-out: \(Rig.shown(field))")
        #expect(Date().timeIntervalSince(started) >= FrontContext.timeout - 1, "dimmed after \(Date().timeIntervalSince(started)) s")
        #expect(await Rig.sendsNothing(field), "the held key sent: \(Rig.prompts(field))")
        #expect(Rig.texts(field) == rows && Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        #expect(Rig.toldCantRead(field), "not told: \(field.noticesSaid); \(Rig.statusLine(field.host.panel))")
        Rig.move(field, to: try #require(Rig.plainIndex(field)))
        let sent = await field.returnSends()?.prompt
        #expect(sent == today.sent, "Ask AI: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func slow_aReadStandsTenSecondsThenTheNextPauseReadsAgain() async throws {
        let field = Field(Shell(Suite.window))
        Request("", "总结下", pinyin: "zongjiexia").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 }, "not read")
        let read = Date()
        field.write(pinyin: "zhege")
        await field.wait(Rig.quiet)
        #expect(field.shell.reads == 1, "read again within 10 s: \(field.shell.reads)")
        await field.wait(max(0, 10.5 - Date().timeIntervalSince(read)))
        field.press(backspaceKey)
        #expect(await field.settle { field.shell.reads == 2 }, "not read again after 10 s: read \(field.shell.reads)")
    }

    @Test func slow_theSecondRowPickedOnAReadOlderThanTenSecondsReadsAgainFirst() async throws {
        let field = Field(Shell(Suite.window))
        Request("", "总结这个", pinyin: "zongjiezhege").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "not read")
        await field.wait(10.5)
        field.press(FakeHost.enter)
        let sent = await Rig.sent(field)
        #expect(sent?.contains(Rig.windowLine) == true, "\(sent ?? "nothing sent")")
        #expect(field.shell.reads >= 2, "the read of more than 10 s ago went: read \(field.shell.reads) times")
    }
}
