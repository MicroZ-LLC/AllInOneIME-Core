import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsOwnerAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let summarizeXia = Request("", "总结下", pinyin: "zongjiexia")
    static let summarizeXiaThis = Request("", "总结下这个", pinyin: "zongjiexiazhege")

    static func readField(_ request: Request, _ answer: FrontContext? = Suite.window, chip: String = Rig.windowChip) async throws -> Field {
        let field = Field(Shell(answer), english: request.english)
        request.write(field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(chip) }, "\(Rig.shown(field))")
        return field
    }

    @Test func owner_summarizeXiaKeepsTheUsualOrderWithTheSecondRowRightAfterAskAI() async throws {
        let today = await Rig.today(Self.summarizeXia)
        let field = try await Self.readField(Self.summarizeXia)
        #expect(Rig.withoutSecond(Rig.texts(field)) == today.rows, "now: \(Rig.texts(field)); usual: \(today.rows)")
        let plain = try #require(Rig.plainIndex(field), "no Ask AI row: \(Rig.shown(field))")
        #expect(Rig.secondIndex(field) == plain + 1, "\(Rig.shown(field))")
        #expect(Rig.secondIndex(field) != 0, "the second row first without a pointer: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == today.highlighted, "highlighted: \(Rig.shown(field)); usual: \(today.highlighted ?? "none")")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
        #expect(field.model.requests.isEmpty, "sent before a key: \(Rig.prompts(field))")
        #expect(!Rig.headerShown(field, Rig.windowChip), "a chip in the header: \(field.headersShown)")
    }

    @Test(arguments: Rig.Way.allCases)
    func owner_summarizeXiaPickingTheSecondRowSendsTheWindow(way: Rig.Way) async throws {
        let field = try await Self.readField(Self.summarizeXia)
        let row = try #require(Rig.secondIndex(field))
        Rig.pick(field, row: row, by: way)
        let sent = await Rig.sent(field)
        #expect(sent?.contains(Rig.windowLine) == true, "\(way): the window's text didn't go: \(sent ?? "nothing sent")")
        #expect(sent?.contains("总结下") == true, "\(way): the request didn't go: \(sent ?? "nothing sent")")
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func owner_summarizeXiaPickingAskAISendsOnlyTheTypedWords() async throws {
        let today = await Rig.today(Self.summarizeXia, row: Rig.plain)
        let field = try await Self.readField(Self.summarizeXia)
        Rig.move(field, to: try #require(Rig.plainIndex(field)))
        let sent = await field.returnSends()?.prompt
        #expect(sent != nil, "Ask AI sent nothing")
        #expect(sent == today.sent, "now: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
    }

    @Test func owner_summarizeXiaTheOtherRowsNeverTakeTheWindow() async throws {
        let usual = await Rig.today(Self.summarizeXia).rows.filter { $0 != Rig.plain }.prefix(2)
        try #require(!usual.isEmpty, "the premise: no other rows")
        for text in usual {
            let today = await Rig.today(Self.summarizeXia, row: text)
            let field = try await Self.readField(Self.summarizeXia)
            Rig.move(field, to: try #require(Rig.index(of: text, in: field), "no \(text): \(Rig.shown(field))"))
            let sent = await field.returnSends()?.prompt
            #expect(sent == today.sent, "\(text): \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
            #expect(!Rig.sentTheWindow(field), "\(text): the window went: \(Rig.prompts(field))")
        }
    }

    @Test func owner_summarizeXiaThisPutsTheSecondRowFirstAndOneKeySends() async throws {
        let field = Field(Shell(Suite.window))
        Self.summarizeXiaThis.write(field)
        #expect(field.host.composer.draft == "@总结下这个", "\(field.host.composer.draft)")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(Rig.secondIndex(field) == 0 && Rig.plainIndex(field) == 1, "as typed: \(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.second, "as typed: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
        #expect(Rig.secondIndex(field) == 0 && Rig.highlighted(field) == Rig.second, "once read: \(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(Rig.windowLine) == true, "the window's text didn't go: \(sent ?? "nothing sent")")
        #expect(sent?.contains("总结下这个") == true, "the request didn't go: \(sent ?? "nothing sent")")
        await field.wait(0.3)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test(arguments: Suite.nothingReadable)
    func owner_nothingReadableDimsTheSecondRowAndAskAIStillWorks(answer: FrontContext?) async throws {
        let today = await Rig.today(Self.summarizeXiaThis, row: Rig.plain)
        let shown = answer == nil ? Rig.cantRead : Rig.nothingInWindow
        let field = try await Self.readField(Self.summarizeXiaThis, answer, chip: shown)
        #expect(Rig.secondIndex(field) == 0 && Rig.plainIndex(field) == 1, "\(Rig.shown(field))")
        #expect(Rig.highlighted(field) == Rig.second, "the highlight moved: \(Rig.shown(field))")
        let told = answer == nil ? Rig.toldCantRead(field) : Rig.statusLine(field.host.panel).contains(shown)
        #expect(told, "not told: \(field.noticesSaid); \(Rig.statusLine(field.host.panel))")
        let draft = field.host.composer.draft
        field.press(FakeHost.enter)
        #expect(await Rig.sendsNothing(field), "the dimmed row sent: \(Rig.prompts(field))")
        #expect(field.host.composer.draft == draft, "the draft: \(field.host.composer.draft)")
        #expect(Rig.secondIndex(field) == 0 && Rig.comment(field).contains(shown), "\(Rig.shown(field))")
        Rig.move(field, to: try #require(Rig.plainIndex(field)))
        let sent = await field.returnSends()?.prompt
        #expect(sent == today.sent, "Ask AI: \(sent ?? "nil"); without the feature: \(today.sent ?? "nil")")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "asked \(field.shell.asks), read \(field.shell.reads)")
    }

    static let barred = ["the switch off", "secure input", "a password field", "a field that can't be told from a password field",
                         "a password manager", "a terminal", "an app with No AI", "no reader"]

    static func barredField(_ barred: String) -> Field {
        switch barred {
        case "the switch off": return Field(Shell(Suite.window), config: Suite.config(switchOn: false))
        case "a password field": return Field(Shell(Suite.window)) { $0.passwordField = true }
        case "a field that can't be told from a password field": return Field(Shell(Suite.window)) { $0.cannotTellPasswordField = true }
        case "a password manager": return Field(Shell(Suite.window), app: "com.1password.1password")
        case "a terminal": return Field(Shell(Suite.window), app: "com.apple.Terminal") { $0.terminal = true }
        case "an app with No AI": return Field(Shell(Suite.window), app: Suite.bankApp)
        case "no reader": return Field(Shell(Suite.window), reader: false)
        default:
            let field = Field(Shell(Suite.window))
            field.secureInput.withLock { $0 = true }
            return field
        }
    }

    @Test(arguments: barred, ["", "question"])
    func privacy_noSecondRowAndTheReaderNeverAsked(barred: String, command: String) async {
        let field = Self.barredField(barred)
        await field.wait(0.2)
        Request(command, "总结这个", pinyin: "zongjiezhege").write(field)
        await field.wait(Rig.quiet)
        #expect(!Rig.everShownSecond(field), "\(barred): \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(barred): asked \(field.shell.asks), read \(field.shell.reads)")
        field.press(FakeHost.enter)
        await field.wait(Rig.quiet)
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(barred), the key: asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Rig.sentTheWindow(field), "\(barred): the window went: \(Rig.prompts(field))")
        #expect(!Rig.everShownSecond(field), "\(barred): \(Rig.shown(field))")
    }

    @Test(arguments: ["", "question"])
    func privacy_aSelectionNoSecondRowNothingRead(command: String) async {
        let selected = "The board meets on Thursday."
        let field = Field(Shell(Suite.window), selected: selected)
        Request(command, "总结这个", pinyin: "zongjiezhege").write(field)
        await field.wait(Rig.quiet)
        #expect(!Rig.everShownSecond(field), "\(Rig.shown(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(selected) == true, "the selection didn't go: \(sent ?? "nothing sent")")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)")
    }

    @Test(arguments: ["", "question"])
    func privacy_aPastedScreenshotNoSecondRowNothingRead(command: String) async {
        let field = Field(Shell(Suite.window), recognizer: Suite.Recognizer())
        field.host.clipboard = .image(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        Request(command, "总结这个", pinyin: "zongjiezhege").write(field)
        field.press(FakeHost.controlV)
        #expect(await field.settle { field.headersShown.contains { $0.contains("Screenshot") } && !field.host.composer.readingScreenshot },
                "the screenshot wasn't attached: \(field.header)")
        await field.wait(Rig.quiet)
        #expect(Rig.secondIndex(field) == nil, "the second row beside a screenshot: \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains("Invoice 2291") == true, "the screenshot didn't go: \(sent ?? "nothing sent")")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
    }

    @Test(arguments: ["john", "tr", "3*7", "john.doe"])
    func r10_7_oneTokenNoSecondRowNoRead(token: String) async {
        let field = Field(Shell(Suite.window), english: true)
        field.type("@" + token)
        await field.wait(1.0)
        #expect(!Rig.everShownSecond(field), "\"@\(token)\": \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\"@\(token)\": asked \(field.shell.asks), read \(field.shell.reads)")
    }

    @Test func r10_7_aSpaceAfterTheTokenBringsTheSecondRowAndTheRead() async throws {
        let field = Field(Shell(Suite.window), english: true)
        field.type("@john what does this mean")
        try #require(Rig.secondIndex(field) != nil, "no \"\(Rig.second)\" row: \(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) }, "\(Rig.shown(field))")
    }

    @Test func chinese_theRowsAndTheLineInChinese() async throws {
        var config = Suite.config()
        config.uiLanguage = "zh"
        let field = Field(Shell(nil), config: config)
        Self.summarizeXiaThis.write(field)
        let rows = Rig.texts(field)
        try #require(rows.contains("问 AI · 带上眼前的内容"), "no second row: \(rows)")
        #expect(Array(rows.prefix(2)) == ["问 AI · 带上眼前的内容", "问 AI"], "\(rows)")
        #expect(await field.settle { field.host.panel?.rows.first?.comment.contains("读不到当前应用") == true },
                "\(field.host.panel?.rows.first.map { "\($0.text) | \($0.comment)" } ?? "no rows")")
        let lines = Rig.panels(field).map(Rig.statusLine) + field.noticesSaid
        #expect(lines.contains { $0.contains("读不到当前应用：截图后按") && $0.contains("粘贴") }, "\(lines)")
    }
}
