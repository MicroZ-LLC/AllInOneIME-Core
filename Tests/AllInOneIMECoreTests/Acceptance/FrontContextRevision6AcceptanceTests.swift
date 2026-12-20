import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextRevision6AcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Follows = FrontContextFollowsTextAcceptanceTests
    typealias Revision5 = FrontContextRevision5AcceptanceTests
    typealias Request = FrontContextRevision5AcceptanceTests.Request

    static let summarizeThis = "@summarize this"

    static func key(_ name: String) -> KeyEvent { name == "Tab" ? FakeHost.tab : FakeHost.enter }

    static func oneAtReading() async -> Field? {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window, held: true), english: true)
        field.type(summarizeThis)
        guard Rig.secondIndex(field) != nil else {
            Issue.record("no \"\(Rig.second)\" row: \(Rig.shown(field))")
            field.shell.letGo(2)
            return nil
        }
        #expect(await field.settle { field.shell.reads == 1 && Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Suite.reading) },
                "not read: \(Rig.shown(field))")
        return field
    }

    @Test(arguments: ["Return", "Tab"])
    func point24_oneAtKeyWhileReadingIsHeldAndSendsWithTheWindowOnceRead(name: String) async throws {
        typealias Rig = AskRowsRig
        let paused = Field(Shell(Suite.window), english: true)
        paused.type(Self.summarizeThis)
        try #require(Rig.secondIndex(paused) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(paused))")
        #expect(await paused.settle { Rig.secondIndex(paused) == 0 && Rig.comment(paused).contains(Follows.windowChip) },
                "after a pause: \(Rig.shown(paused))")
        let pausedSent = await paused.returnSends()?.prompt

        let field = try #require(await Self.oneAtReading())
        defer { field.shell.letGo(2) }
        let rows = Rig.texts(field)
        let chosen = Rig.highlighted(field)
        #expect(chosen == Rig.second, "\(Rig.shown(field))")
        field.press(Self.key(name))
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "\(name) while \"Reading…\" showed sent: \(Rig.prompts(field))")
        #expect(field.host.composer.draft == Self.summarizeThis, "\(name) picked a row: \(field.host.composer.draft)")
        #expect(Rig.texts(field) == rows, "rows now: \(Rig.texts(field)); before \(name): \(rows)")
        #expect(Rig.highlighted(field) == chosen, "the chosen row moved: \(Rig.shown(field))")
        #expect(field.outside.withLock { $0 }.isEmpty && field.host.typedOut.isEmpty && field.host.document.isEmpty,
                "something started: \(field.outside.withLock { $0 }), \(field.host.typedOut), \(field.host.document)")
        field.shell.letGo()
        #expect(await field.settle { !field.model.requests.isEmpty }, "the held \(name) asked nothing once read")
        await field.wait(0.5)
        let sent = field.model.requests.first?.prompt
        #expect(Follows.sentTheWindow(field), "sent without the window: \(sent ?? "nil")")
        #expect(sent?.contains("summarize this") == true, "the AI wasn't asked the request: \(sent ?? "nil")")
        #expect(sent == pausedSent, "\(name) during \"Reading…\": \(sent ?? "nil"); a read before Return: \(pausedSent ?? "nil")")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(!field.noticesSaid.contains { $0.localizedCaseInsensitiveContains("again") }, "\(field.noticesSaid)")
    }

    @Test func point24_oneAtArrowMovedWhileReadingReturnRunsThatRowOnTheTypedWords() async throws {
        typealias Rig = AskRowsRig
        let today = await Rig.today(Request("", "summarize this"), row: Rig.plain)
        #expect(today.sent != nil, "the premise: no Ask AI row without the feature: \(today.rows)")

        let field = try #require(await Self.oneAtReading())
        defer { field.shell.letGo(2) }
        field.press(FakeHost.down)
        #expect(Rig.highlighted(field) == Rig.plain, "↓ didn't move the highlight to Ask AI: \(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil, "Return on Ask AI, while \"Reading…\" showed, ran nothing")
        #expect(sent == today.sent, "now: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(!Follows.sentTheWindow(field), "the window went: \(sent ?? "")")
        field.shell.letGo()
        await field.wait(0.8)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(!Follows.sentTheWindow(field), "the window went once read: \(Rig.prompts(field))")
    }

    static let notARequest: [Request] = [
        Request("", "I love this"),
        Request("", "我很喜欢这个", pinyin: "wohenxihuanzhege"),
        Request("", "I need this"),
    ]

    @Test(arguments: notARequest)
    func point25_aBareThisAfterNoRequestVerbKeepsTheUsualOrder(request: Request) async {
        await AskRowsRig.expectUsualOrder(request)
    }

    static let aRequest: [Request] = [
        Request("", "总结一下这个", pinyin: "zongjieyixiazhege"),
        Request("", "explain this to me"),
        Request("", "what is this"),
    ]

    @Test(arguments: aRequest)
    func point25_aBareThisAfterARequestVerbOrInAFramePutsTheSecondRowFirst(request: Request) async {
        await AskRowsRig.expectSecondFirstAndSent(request)
    }

    @Test func point26_translateThisCommaAnOpinionTranslatesTheTypedSentence() async {
        await Revision5.expectAsBeforeTheFeature(Request("translate", "这个，我觉得不行", pinyin: "zhegewojuedebuxing"))
    }

    @Test func point26_translateThisCommaAnInstructionWorksOnTheWindow() async {
        let field = Field(Shell(Suite.window))
        field.pick("translate")
        field.write(pinyin: "zhegezhengshiyidian")
        #expect(field.host.composer.draft == "@translate 这个，正式一点", "\(field.host.composer.draft)")
        #expect(await field.settle { field.header.contains(Follows.windowChip) }, "the chip: \(field.header)")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains("Bread \(Suite.marker)"), "the window's text isn't what is translated: \(prompt)")
        #expect(!prompt.contains("这个"), "the pointer was sent as text: \(prompt)")
        #expect(["正式", "formal"].contains { prompt.localizedCaseInsensitiveContains($0) }, "the instruction is lost: \(prompt)")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func point27_questionReturnWhileReadingSendsOnceRead() async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.conversation, held: true))
        defer { field.shell.letGo(2) }
        field.pick("question")
        field.write(pinyin: "zhegeshishenmeyisi")
        let draft = "@question 这个是什么意思"
        #expect(field.host.composer.draft == draft, "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Suite.reading) }, "not read: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        field.press(FakeHost.enter)
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "sent while \"Reading…\" showed: \(Rig.prompts(field))")
        #expect(field.host.composer.draft == draft, "the draft: \(field.host.composer.draft)")
        field.shell.letGo()
        #expect(await field.settle { !field.model.requests.isEmpty }, "the held Return sent nothing once read")
        await field.wait(0.5)
        let prompt = field.model.requests.first?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "sent without the window: \(prompt)")
        #expect(prompt.contains("这个是什么意思"), "the question isn't in the request: \(prompt)")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(!field.noticesSaid.contains { $0.localizedCaseInsensitiveContains("again") }, "\(field.noticesSaid)")
    }
}
