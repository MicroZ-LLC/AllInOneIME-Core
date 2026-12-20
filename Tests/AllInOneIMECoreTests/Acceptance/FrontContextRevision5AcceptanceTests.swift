import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextRevision5AcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Follows = FrontContextFollowsTextAcceptanceTests

    static let commandR = KeyEvent(keyCode: 0x0F, characters: "r", charactersIgnoringModifiers: "r", modifiers: .command)
    static let conversationChip = "Slack: conversation, 3 messages"
    static let japanese = ["Japanese", "日本語", "日语"]

    struct Request: Sendable, CustomTestStringConvertible {
        var command: String
        var text: String
        var pinyin: String?

        init(_ command: String, _ text: String, pinyin: String? = nil) {
            (self.command, self.text, self.pinyin) = (command, text, pinyin)
        }

        var english: Bool { pinyin == nil }
        var draft: String { (command.isEmpty ? "@" : "@\(command) ") + text }
        var testDescription: String { draft }

        func write(_ field: Field) {
            if command.isEmpty { field.type("@") } else { field.pick(command) }
            if let pinyin { field.write(pinyin: pinyin) } else { field.type(text) }
        }
    }

    static func expectAsBeforeTheFeature(_ request: Request, sourceLocation: SourceLocation = #_sourceLocation) async {
        let today = Follows.without(english: request.english)
        request.write(today)
        await today.wait(0.8)
        let todaySent = await today.returnSends()?.prompt

        let field = Field(Shell(Suite.window), english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)", sourceLocation: sourceLocation)
        await field.wait(0.8)
        #expect(field.shell.asks == 0, "asked \(field.shell.asks) times", sourceLocation: sourceLocation)
        let sent = await field.returnSends()?.prompt
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)",
                sourceLocation: sourceLocation)
        #expect(!field.headersShown.contains(Suite.reading) && !field.headersShown.contains(Follows.windowChip),
                "a chip: \(field.headersShown)", sourceLocation: sourceLocation)
        #expect(sent != nil, "the request wasn't sent", sourceLocation: sourceLocation)
        #expect(sent == todaySent, "now: \(sent ?? "nil"); without the feature: \(todaySent ?? "nil")", sourceLocation: sourceLocation)
        #expect(!Follows.sentTheWindow(field), "the window went: \(sent ?? "")", sourceLocation: sourceLocation)
        if !request.command.isEmpty {
            #expect(sent?.contains(request.text) == true, "the typed sentence isn't what is worked on: \(sent ?? "nil")",
                    sourceLocation: sourceLocation)
        }
    }

    static let sentences: [Request] = [
        Request("translate", "这个怎么卖", pinyin: "zhegezenmemai"),
        Request("translate", "我很喜欢这个", pinyin: "wohenxihuanzhege"),
        Request("translate", "I love this"),
        Request("translate", "This page is under construction"),
        Request("translate", "what does this mean"),
        Request("improve", "I love this"),
        Request("improve", "这个怎么卖", pinyin: "zhegezenmemai"),
    ]

    @Test(arguments: sentences)
    func point19_aSentenceWithAPointerIsTranslatedAsTyped(request: Request) async {
        await Self.expectAsBeforeTheFeature(request)
    }

    @Test func revision5_oneAtTranslateRowTranslatesTheSentenceAsTyped() async {
        func translateRow(_ field: Field) async -> String? {
            field.type("@")
            field.write(pinyin: "zhegezenmemai")
            await field.wait(0.8)
            guard let panel = field.host.panel, let row = panel.rows.firstIndex(where: { $0.comment == "@translate" }) else {
                return nil
            }
            let from = panel.highlighted ?? 0
            for _ in 0..<abs(row - from) { field.press(row > from ? FakeHost.down : FakeHost.up) }
            return await field.returnSends()?.prompt
        }
        let today = Follows.without()
        let todaySent = await translateRow(today)
        #expect(todaySent != nil, "the premise: no Translate row in One @ before the feature: \(Follows.rows(today))")
        let field = Field(Shell(Suite.window))
        let sent = await translateRow(field)
        #expect(sent != nil, "no Translate row: \(Follows.rows(field))")
        #expect(sent == todaySent, "now: \(sent ?? "nil"); without the feature: \(todaySent ?? "nil")")
        #expect(!Follows.sentTheWindow(field), "the window was translated: \(sent ?? "")")
    }

    struct Worked: Sendable, CustomTestStringConvertible {
        var request: Request
        var context: FrontContext
        var chip: String
        var line: String
        var pointer: String
        var language: [String]
        var testDescription: String { request.draft }
    }

    static let worked: [Worked] = [
        Worked(request: Request("translate", "这个", pinyin: "zhege"), context: Suite.window, chip: Follows.windowChip,
               line: "Bread \(Suite.marker)", pointer: "这个", language: []),
        Worked(request: Request("translate", "this page into Japanese"), context: Suite.page, chip: "Page: Quarterly results",
               line: "Revenue rose 4% (\(Suite.marker))", pointer: "this page", language: japanese),
        Worked(request: Request("translate", "上面的，翻成日语", pinyin: "shangmiandefanchengriyu"), context: Suite.window,
               chip: Follows.windowChip, line: "Bread \(Suite.marker)", pointer: "上面", language: japanese),
        Worked(request: Request("translate", "把这个翻成日语", pinyin: "bazhegefanchengriyu"), context: Suite.window,
               chip: Follows.windowChip, line: "Bread \(Suite.marker)", pointer: "这个", language: japanese),
    ]

    @Test(arguments: worked)
    func point20_thePointerAloneTranslatesTheWindow(worked: Worked) async {
        let field = Field(Shell(worked.context), english: worked.request.english)
        worked.request.write(field)
        #expect(field.host.composer.draft == worked.request.draft, "\(field.host.composer.draft)")
        #expect(await field.settle { field.header.contains(worked.chip) }, "the chip: \(field.header)")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains(worked.line), "the window's text isn't what is translated: \(prompt)")
        #expect(!prompt.contains(worked.pointer), "the pointer was sent as text: \(prompt)")
        if !worked.language.isEmpty {
            #expect(worked.language.contains { prompt.contains($0) }, "the instruction (Japanese) is lost: \(prompt)")
        }
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    static let places: [Request] = [
        Request("translate", "书在桌子上面", pinyin: "shuzaizhuozishangmian"),
        Request("translate", "需要三个月以上", pinyin: "xuyaosangeyueyishang"),
    ]

    @Test(arguments: places)
    func point21_aLocationWordAsAPlaceNeverAsks(request: Request) async {
        await Self.expectAsBeforeTheFeature(request)
    }

    @Test func point21_aLocationWordAsAPlaceKeepsOneAtsUsualOrder() async {
        await AskRowsRig.expectUsualOrder(Request("", "the temperature is above 30 degrees"))
    }

    static let above: [Request] = [
        Request("", "总结上面", pinyin: "zongjieshangmian"),
        Request("", "summarize the message above"),
    ]

    @Test(arguments: above)
    func point21_aLocationWordForWhatIsAbovePutsTheSecondRowFirst(request: Request) async {
        await AskRowsRig.expectSecondFirstAndSent(request)
    }

    @Test func revision5_heSaidAsTheWholeRequestAndAfterAVerb() async {
        let translate = Field(Shell(Suite.window))
        translate.pick("translate")
        translate.write(pinyin: "tashuode")
        #expect(translate.host.composer.draft == "@translate 他说的", "\(translate.host.composer.draft)")
        #expect(await translate.settle { translate.header.contains(Follows.windowChip) }, "the chip: \(translate.header)")
        let prompt = await translate.returnSends()?.prompt ?? ""
        #expect(prompt.contains("Bread \(Suite.marker)"), "the window's text isn't what is translated: \(prompt)")
        #expect(!prompt.contains("他说的"), "the pointer was sent as text: \(prompt)")

        await AskRowsRig.expectSecondFirstAndSent(Request("", "总结他说的", pinyin: "zongjietashuode"))
    }

    @Test(arguments: ["what does this page say", "总结这个"])
    func point23_askingASavedQuestionAgainNeverReadsTheWindow(question: String) async {
        let answer = "It says hello."
        let history = QuestionHistory(entries: [QuestionHistory.Entry(question: question, answer: answer,
                                                                      date: Date(timeIntervalSince1970: 1))])
        let field = Field(Shell(Suite.window), english: true, history: history)
        field.pick("question")
        field.type("1")
        await field.wait(0.8)
        await field.settle { field.host.composer.showsSavedAnswer }
        let shown = field.host.panel.map(Suite.text(of:)) ?? ""
        #expect(field.host.composer.showsSavedAnswer && shown.contains(answer), "the premise: the saved answer: \(shown)")
        #expect(field.shell.asks == 0, "asked when the saved question was picked: \(field.shell.asks)")
        field.press(Self.commandR)
        #expect(await field.settle { !field.model.requests.isEmpty }, "⌘R asked nothing")
        await field.wait(0.8)
        let prompt = field.model.requests.first?.prompt ?? ""
        #expect(prompt.contains(question), "not the saved question: \(prompt)")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!field.headersShown.contains(Suite.reading) && !field.headersShown.contains(Follows.windowChip),
                "a chip: \(field.headersShown)")
        #expect(!Follows.sentTheWindow(field), "the window went: \(prompt)")
    }

    @Test(arguments: [Request("translate", "这个", pinyin: "zhege")])
    func revision5_heldActionKeySendsOnlyAfterTheNamedChipWasShown(request: Request) async {
        let field = Field(Shell(Suite.conversation, held: true))
        defer { field.shell.letGo(2) }
        request.write(field)
        #expect(await field.settle { field.shell.reads == 1 }, "not read")
        #expect(field.header.contains(Suite.reading), "\(field.header)")
        field.press(FakeHost.enter)
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "sent while \"Reading…\" showed: \(field.model.requests.map(\.prompt))")
        field.shell.letGo()
        #expect(await field.settle { field.header.contains(Self.conversationChip) }, "after the read, no chip: \(field.header)")
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "the held key sent by itself once read: \(field.model.requests.map(\.prompt))")
        field.press(FakeHost.enter)
        #expect(await field.settle { !field.model.requests.isEmpty }, "the next action key sent nothing")
        let prompt = field.model.requests.first?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "sent without the window: \(prompt)")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
    }

    @Test(arguments: ["", "question"])
    func revision5_actionKeyDuringReadingInTheHoldPathDoesNotSend(command: String) async throws {
        typealias Rig = AskRowsRig
        let field = Field(Shell(Suite.window, held: true), english: true)
        defer { field.shell.letGo(2) }
        Request(command, "summarize this").write(field)
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.secondIndex(field) == 0 && Rig.comment(field).contains(Suite.reading) },
                "not read: \(Rig.shown(field))")
        field.press(FakeHost.enter)
        await field.wait(0.3)
        field.press(FakeHost.enter)
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "a key during \"Reading…\" sent: \(Rig.prompts(field))")
        field.shell.letGo()
        #expect(await field.settle { !field.model.requests.isEmpty }, "the held key sent nothing once read")
        await field.wait(0.5)
        #expect(Follows.sentTheWindow(field), "sent without the window: \(Rig.prompts(field))")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
    }
}
