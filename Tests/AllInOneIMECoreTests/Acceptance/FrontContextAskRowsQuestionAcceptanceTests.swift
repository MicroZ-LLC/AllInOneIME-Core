import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsQuestionAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let answer = "OK"

    static func readField(_ request: Request, _ answer: FrontContext? = Suite.window) async throws -> Field {
        let field = Field(Shell(answer), english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        return field
    }

    static func sentTheWindowAnywhere(_ field: Field) -> Bool {
        field.model.requests.contains { request in
            ([request.instructions, request.prompt] + request.examples.flatMap { [$0.prompt, $0.response] })
                .contains { $0.contains(Suite.marker) }
        }
    }

    static func answered(_ field: Field, rounds: Int) -> Bool {
        let composer = field.host.composer
        return composer.isQuestionChat && composer.chatRounds.count == rounds
            && composer.chatRounds.allSatisfy { $0.answer.contains(answer) }
    }

    @Test(arguments: [Request("", "总结下", pinyin: "zongjiexia"), Request("", "thank you for the gift"),
                      Request("", "how do I return a parcel")])
    func q1_freeTextHasAskAIFirstAndTheSecondRowRightAfterIt(request: Request) async throws {
        let today = await Rig.today(request)
        #expect(today.rows.first == Rig.plain && today.highlighted == Rig.plain, "the premise (#290): \(today.rows)")
        let field = Field(Shell(Suite.window), english: request.english)
        request.write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(Array(Rig.texts(field).prefix(2)) == [Rig.plain, Rig.second], "as typed: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.plain, "as typed: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        #expect(Array(Rig.texts(field).prefix(2)) == [Rig.plain, Rig.second], "once read: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.plain, "once read: \(Rig.shown(field))")
        #expect(Array(Rig.texts(field).dropFirst(2)) == Array(today.rows.dropFirst()), "the rest: \(Rig.texts(field)); usual: \(today.rows)")
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil && sent == today.sent, "now: \(sent ?? "nil"); usual: \(today.sent ?? "nil")")
        #expect(!Self.sentTheWindowAnywhere(field), "the window went: \(field.model.requests)")
        #expect(await field.settle { Self.answered(field, rounds: 1) }, "Ask AI opened no conversation")
    }

    @Test(arguments: [Request("", "总结这个", pinyin: "zongjiezhege"), Request("", "what does this page say about revenue")])
    func q2_pointingTextHasTheSecondRowFirstAndAskAISecond(request: Request) async throws {
        let today = await Rig.today(request, row: Rig.plain)
        let field = try await Self.readField(request)
        #expect(Array(Rig.texts(field).prefix(2)) == [Rig.second, Rig.plain], "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        let usual = today.rows.filter { $0 != Rig.plain }
        #expect(Array(Rig.texts(field).dropFirst(2)) == usual, "the rest: \(Rig.texts(field)); usual: \(today.rows)")
        field.press(FakeHost.down)
        #expect(Rig.highlighted(field) == Rig.plain, "↓: \(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil && sent == today.sent, "Ask AI: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
    }

    struct Turn: Sendable, CustomTestStringConvertible {
        var opener: Request
        var next: String
        var pinyin: String?
        var testDescription: String { "\(opener.draft) → \(next)" }
    }

    static let turns = [
        Turn(opener: Request("", "总结下", pinyin: "zongjiexia"), next: "总结这个", pinyin: "zongjiezhege"),
        Turn(opener: Request("question", "总结下", pinyin: "zongjiexia"), next: "这个", pinyin: "zhege"),
        Turn(opener: Request("", "how do I return a parcel"), next: "what does this page say about revenue"),
        Turn(opener: Request("question", "how do I return a parcel"), next: "make it shorter"),
    ]

    @Test(arguments: turns)
    func q3_anAnsweredConversationOffersNoSecondRowAndReadsNothing(turn: Turn) async throws {
        let field = try await Self.readField(turn.opener)
        try #require(Rig.highlighted(field) == Rig.plain, "Ask AI not first: \(Rig.shown(field))")
        field.press(FakeHost.enter)
        try #require(await field.settle { Self.answered(field, rounds: 1) }, "no answer in: \(Rig.shown(field))")
        let (asks, reads, shown) = (field.shell.asks, field.shell.reads, Rig.panels(field).count)
        if let pinyin = turn.pinyin { field.write(pinyin: pinyin) } else { field.type(turn.next) }
        #expect(field.host.composer.refineText == turn.next, "the next question: \(field.host.composer.refineText)")
        await field.wait(1.0)
        let since = Rig.panels(field).dropFirst(shown)
        #expect(!since.contains { Rig.texts($0).contains(Rig.second) }, "a second row in the conversation: \(Rig.shown(field))")
        #expect(!since.contains { panel in [Rig.reading, Rig.cantRead].contains { Suite.text(of: panel).contains($0) } },
                "the window spoken of in the conversation: \(since.map(Suite.text(of:)))")
        #expect(field.shell.asks == asks && field.shell.reads == reads, "asked \(field.shell.asks), read \(field.shell.reads)")
        field.press(FakeHost.enter)
        #expect(await field.settle { Self.answered(field, rounds: 2) }, "⏎ didn't ask the next question: \(Rig.prompts(field))")
        await field.wait(Rig.quiet)
        #expect(field.model.requests.count == 2, "\(field.model.requests.count) requests")
        #expect(field.model.requests.last?.prompt.contains(turn.next) == true, "\(Rig.prompts(field))")
        #expect(!Self.sentTheWindowAnywhere(field), "the window went: \(field.model.requests)")
        #expect(field.shell.asks == asks && field.shell.reads == reads, "at the key: asked \(field.shell.asks), read \(field.shell.reads)")
    }

    @Test func q3_afterNothingReadableTheConversationReadsNothingAndSaysNothingOfIt() async throws {
        let field = Field(Shell(nil))
        Request("", "总结下", pinyin: "zongjiexia").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { Rig.comment(field).contains(Rig.cantRead) }, "\(Rig.shown(field))")
        Rig.move(field, to: try #require(Rig.plainIndex(field)))
        field.press(FakeHost.enter)
        try #require(await field.settle { Self.answered(field, rounds: 1) }, "no answer in: \(Rig.shown(field))")
        let (asks, shown) = (field.shell.asks, Rig.panels(field).count)
        field.write(pinyin: "zongjiezhege")
        await field.wait(1.0)
        let since = Rig.panels(field).dropFirst(shown)
        #expect(!since.contains { Rig.texts($0).contains(Rig.second) }, "a second row in the conversation: \(Rig.shown(field))")
        #expect(!since.contains { Suite.text(of: $0).contains(Rig.cantRead) }, "\(since.map(Suite.text(of:)))")
        #expect(field.shell.asks == asks, "asked \(field.shell.asks) times")
        field.press(FakeHost.enter)
        #expect(await field.settle { Self.answered(field, rounds: 2) }, "⏎ didn't ask the next question: \(Rig.prompts(field))")
        #expect(field.shell.asks == asks, "at the key: asked \(field.shell.asks) times")
        #expect(!Self.sentTheWindowAnywhere(field), "the window went: \(field.model.requests)")
    }

    @Test(arguments: [("总结下", "zongjiexia"), ("这个", "zhege")])
    func q3_aConversationOpenedWithTheWindowDoesNotReadItAgain(next: String, pinyin: String) async throws {
        let field = try await Self.readField(Request("", "总结这个", pinyin: "zongjiezhege"))
        try #require(Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        field.press(FakeHost.enter)
        try #require(await field.settle { Self.answered(field, rounds: 1) }, "no answer in: \(Rig.shown(field))")
        #expect(Rig.sentTheWindow(field), "the second row sent without the window: \(Rig.prompts(field))")
        let shown = Rig.panels(field).count
        field.write(pinyin: pinyin)
        await field.wait(1.0)
        #expect(!Rig.panels(field).dropFirst(shown).contains { Rig.texts($0).contains(Rig.second) },
                "a second row in the conversation: \(Rig.shown(field))")
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "asked \(field.shell.asks), read \(field.shell.reads)")
        field.press(FakeHost.enter)
        #expect(await field.settle { Self.answered(field, rounds: 2) }, "⏎ didn't ask the next question: \(Rig.prompts(field))")
        #expect(field.model.requests.last?.prompt.contains(next) == true, "\(Rig.prompts(field))")
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "at the key: asked \(field.shell.asks), read \(field.shell.reads)")
    }

    static let exits = ["Esc", "→", "⇧⏎"]

    @Test(arguments: exits, [false, true])
    func q4_theWindowReadThenTheDraftLeftAsTypedSendsNothing(exit: String, points: Bool) async throws {
        let request = points ? Request("", "总结这个", pinyin: "zongjiezhege") : Request("", "总结下", pinyin: "zongjiexia")
        let field = try await Self.readField(request)
        switch exit {
        case "Esc": field.press(FakeHost.escape)
        case "→": field.press(FakeHost.right)
        default: field.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift))
        }
        #expect(await Rig.sendsNothing(field), "\(exit): sent \(Rig.prompts(field))")
        #expect(!field.host.document.contains(Suite.marker), "\(exit): the window put in the field: \(field.host.document)")
        #expect(field.shell.reads == 1, "\(exit): read \(field.shell.reads) times")
    }
}
