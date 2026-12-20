import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct ReplyAlwaysFrontAcceptanceTests {
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell

    static let chip = "Slack: conversation, 3 messages"
    static let declining = "婉拒"
    static let englishInstruction = "say no politely"
    static let selected = "The board meets on Thursday."
    static let pasted = "Are we still on for lunch tomorrow?"

    static let explain = CustomCommand(name: "explain", type: .prompt, prompt: "Explain it.")
    static let others = ["translate", "improve", explain.name]

    static func config(switchOn: Bool = true) -> Config {
        var config = Suite.config(switchOn: switchOn)
        config.customCommands.append(explain)
        return config
    }

    static func slack(_ shell: Shell = Shell(Suite.conversation), config: Config = ReplyAlwaysFrontAcceptanceTests.config(),
                      english: Bool = false, selected: String? = nil, field: (FakeHost) -> Void = { _ in }) -> Field {
        let made = Field(shell, config: config, app: Suite.slackApp, english: english, selected: selected, field: field)
        if case let .engine(engine) = made.host.session.services.levelOne(), let fake = engine as? FakeEngine {
            fake.dictionary["wanju"] = [declining]
        }
        return made
    }

    static func writeReplyDeclining(_ field: Field) {
        field.pick("reply")
        field.write(pinyin: "wanju")
    }

    static func windowShown(_ field: Field) -> Bool {
        field.headersShown.contains { $0 == chip || $0 == Suite.reading }
    }

    static func windowSent(_ field: Field) -> Bool {
        field.model.requests.contains { $0.prompt.contains(Suite.marker) }
    }

    static func prompts(_ field: Field) -> [String] { field.model.requests.map(\.prompt) }

    @Test func a_chineseInstructionStillTakesTheWindow() async throws {
        let field = Self.slack(Shell(Suite.conversation, held: true))
        defer { field.shell.letGo(2) }
        Self.writeReplyDeclining(field)
        try #require(field.host.composer.draft == "@reply 婉拒", "the premise: \(field.host.composer.draft)")
        #expect(await field.settle { field.shell.reads == 1 && field.header.contains(Suite.reading) },
                "the window isn't read, or \"Reading…\" not shown: read \(field.shell.reads) times; header \(field.header)")
        #expect(field.model.requests.isEmpty, "sent before the action key: \(Self.prompts(field))")
        field.shell.letGo()
        #expect(await field.settle { field.header.contains(Self.chip) }, "the panel doesn't name the window: \(field.header)")
        #expect(!field.header.contains(Suite.reading), "\(field.header)")
        #expect(field.model.requests.isEmpty, "sent before the action key: \(Self.prompts(field))")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "the window's text wasn't sent: \(prompt)")
        #expect(prompt.contains(Self.declining), "the instruction isn't in the prompt: \(prompt)")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func a_englishInstructionStillTakesTheWindow() async throws {
        let field = Self.slack(english: true)
        field.pick("reply")
        field.type(Self.englishInstruction)
        try #require(field.host.composer.draft == "@reply \(Self.englishInstruction)", "the premise: \(field.host.composer.draft)")
        #expect(await field.settle { field.header.contains(Self.chip) }, "the panel doesn't name the window: \(field.header)")
        #expect(field.model.requests.isEmpty, "sent before the action key: \(Self.prompts(field))")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "the window's text wasn't sent: \(prompt)")
        #expect(prompt.contains(Self.englishInstruction), "the instruction isn't in the prompt: \(prompt)")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func a_actionKeyWhileReadingIsAsToday() async throws {
        let field = Self.slack(Shell(Suite.conversation, held: true))
        defer { field.shell.letGo(2) }
        Self.writeReplyDeclining(field)
        let draft = field.host.composer.draft
        try #require(draft == "@reply 婉拒", "the premise: \(draft)")
        #expect(await field.settle { field.shell.reads == 1 && field.header.contains(Suite.reading) },
                "the window isn't read, or \"Reading…\" not shown: read \(field.shell.reads) times; header \(field.header)")
        field.press(FakeHost.enter)
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "sent while \"Reading…\" showed: \(Self.prompts(field))")
        field.shell.letGo()
        #expect(await field.settle { field.header.contains(Self.chip) }, "the named chip: \(field.header)")
        await field.wait(0.5)
        #expect(field.model.requests.isEmpty, "sent when the read ended, before another key: \(Self.prompts(field))")
        #expect(field.host.composer.draft == draft, "the draft: \(field.host.composer.draft)")
        let again = field.noticesSaid.filter { $0.localizedCaseInsensitiveContains("again") }
        #expect(again.count == 1, "the notice: \(field.noticesSaid)")
        field.press(FakeHost.enter)
        #expect(await field.settle { !field.model.requests.isEmpty }, "the next action key sent nothing")
        let prompt = field.model.requests.first?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "sent without the window's text: \(prompt)")
        #expect(prompt.contains(Self.declining), "the instruction isn't in the prompt: \(prompt)")
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1, "asked \(field.shell.asks) times")
    }

    @Test func b_aSelectionIsSentInsteadOfTheWindow() async throws {
        let field = Self.slack(selected: Self.selected)
        Self.writeReplyDeclining(field)
        try #require(field.host.composer.draft == "@reply 婉拒", "the premise: \(field.host.composer.draft)")
        await field.wait(0.8)
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains(Self.selected), "the selection isn't what is answered: \(prompt)")
        #expect(prompt.contains(Self.declining), "the instruction isn't in the prompt: \(prompt)")
        #expect(!Self.windowSent(field), "the window went: \(Self.prompts(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Self.windowShown(field), "the panel named the window: \(field.headersShown)")
    }

    @Test func b_aPastedMessageIsSentInsteadOfTheWindow() async throws {
        let field = Self.slack()
        field.host.clipboard = .text(Self.pasted)
        field.pick("reply")
        field.press(FakeHost.controlV)
        #expect(await field.settle { field.header.contains { $0.contains("Copied message") } }, "not attached: \(field.header)")
        field.write(pinyin: "wanju")
        try #require(field.host.composer.draft == "@reply 婉拒", "the premise: \(field.host.composer.draft)")
        await field.wait(0.8)
        #expect(!field.header.contains(Self.chip) && !field.header.contains(Suite.reading), "two attachments: \(field.header)")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains("lunch tomorrow"), "the pasted message isn't what is answered: \(prompt)")
        #expect(prompt.contains(Self.declining), "the instruction isn't in the prompt: \(prompt)")
        #expect(!Self.windowSent(field), "the window went: \(Self.prompts(field))")
    }

    @Test(arguments: ["secure input", "password field"])
    func b_secureInputOrAPasswordFieldReadsNothing(kind: String) async throws {
        let field = Self.slack(field: { host in host.passwordField = kind == "password field" })
        field.secureInput.withLock { $0 = kind == "secure input" }
        await field.wait(0.2)
        Self.writeReplyDeclining(field)
        try #require(field.host.composer.draft == "@reply 婉拒", "\(kind), the premise: \(field.host.composer.draft)")
        await field.wait(0.8)
        _ = await field.returnSends(timeout: 1)
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "\(kind): asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Self.windowShown(field), "\(kind): the panel named the window: \(field.headersShown)")
        #expect(!Self.windowSent(field), "\(kind): the window went: \(Self.prompts(field))")
    }

    @Test(arguments: ["agentPageContext", "Features.frontContext"])
    func b_theSwitchOffReadsNothing(switchedOff: String) async throws {
        if switchedOff == "Features.frontContext" {
            try await Features.$frontContextInTests.withValue(false) {
                try await Self.expectSentWithoutTheWindow(Self.slack(), switchedOff)
            }
        } else {
            try await Self.expectSentWithoutTheWindow(Self.slack(config: Self.config(switchOn: false)), switchedOff)
        }
    }

    static func expectSentWithoutTheWindow(_ field: Field, _ switchedOff: String) async throws {
        writeReplyDeclining(field)
        try #require(field.host.composer.draft == "@reply 婉拒", "\(switchedOff) off, the premise: \(field.host.composer.draft)")
        await field.wait(0.8)
        let sent = await field.returnSends()?.prompt
        #expect(field.shell.asks == 0 && field.shell.reads == 0,
                "\(switchedOff) off: asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!windowShown(field), "\(switchedOff) off: the panel named the window: \(field.headersShown)")
        let prompt = try #require(sent, "\(switchedOff) off: the request wasn't sent")
        #expect(!prompt.contains(Suite.marker), "\(switchedOff) off: the window went: \(prompt)")
        #expect(prompt.contains(declining), "\(switchedOff) off: the instruction isn't in the prompt: \(prompt)")
    }

    @Test(arguments: others)
    func c_otherCommandsNotPointingSendNoWindow(command: String) async throws {
        let field = Self.slack()
        field.pick(command)
        field.write(pinyin: "nihao")
        try #require(field.host.composer.draft == "@\(command) 你好", "the premise: \(field.host.composer.draft)")
        await field.wait(0.8)
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains("你好"), "@\(command): what was typed isn't in the prompt: \(prompt)")
        #expect(!Self.windowSent(field), "@\(command): the window went: \(Self.prompts(field))")
        #expect(field.shell.asks == 0, "@\(command): asked \(field.shell.asks) times")
        #expect(!Self.windowShown(field), "@\(command): the panel named the window: \(field.headersShown)")
    }

    @Test(arguments: others)
    func c_otherCommandsPointingTakeTheWindow(command: String) async throws {
        let field = Self.slack()
        field.pick(command)
        field.write(pinyin: "zhege")
        try #require(field.host.composer.draft == "@\(command) 这个", "the premise: \(field.host.composer.draft)")
        #expect(await field.settle { field.header.contains(Self.chip) }, "@\(command): the window isn't named: \(field.header)")
        #expect(field.model.requests.isEmpty, "@\(command): sent before the action key: \(Self.prompts(field))")
        let prompt = await field.returnSends()?.prompt ?? ""
        #expect(prompt.contains(Suite.marker), "@\(command): the window's text wasn't sent: \(prompt)")
        #expect(field.shell.asks == 1, "@\(command): asked \(field.shell.asks) times")
    }
}
