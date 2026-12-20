import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct FrontContextAskRowsLateAnswerAcceptanceTests {
    typealias Rig = AskRowsRig
    typealias Suite = FrontContextAcceptanceTests
    typealias Field = FrontContextAcceptanceTests.Field
    typealias Shell = FrontContextAcceptanceTests.Shell
    typealias Request = AskRowsRig.Request

    static let requests = [Request("", "总结这个", pinyin: "zongjiezhege"), Request("question", "总结这个", pinyin: "zongjiezhege")]

    static func lateField() -> Field {
        Field(Shell(Suite.window)) { $0.fieldReadsWait = true }
    }

    static func pending(_ host: FakeHost) -> FieldContext {
        var context = host.context
        (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true)
        return context
    }

    static func press(_ field: Field, _ key: KeyEvent) {
        field.host.press(key, with: pending(field.host))
    }

    static func type(_ field: Field, _ text: String) {
        for character in text {
            press(field, character == "@" ? FakeHost.at : character == " " ? FakeHost.space
                : KeyEvent(keyCode: 0, characters: String(character)))
        }
    }

    static func write(_ request: Request, _ field: Field) {
        type(field, "@" + request.command)
        if !request.command.isEmpty { press(field, FakeHost.tab) }
        if let pinyin = request.pinyin {
            type(field, pinyin)
            press(field, FakeHost.space)
        } else {
            type(field, request.text)
        }
    }

    @Test(arguments: requests)
    func r10_6_aKeyBeforeTheAnswerSendsThePlainQuestionAndReadsNothing(request: Request) async {
        let today = await Rig.today(request)
        let field = Self.lateField()
        Self.write(request, field)
        #expect(field.host.composer.draft == request.draft, "\(field.host.composer.draft)")
        await field.wait(Rig.quiet)
        #expect(!Rig.everShownSecond(field), "the second row before the answer: \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "before the answer: asked \(field.shell.asks), read \(field.shell.reads)")
        Self.press(field, FakeHost.enter)
        await field.wait(Rig.quiet)
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "at the key: asked \(field.shell.asks), read \(field.shell.reads)")
        #expect(!Rig.sentTheWindow(field), "at the key, the window went: \(Rig.prompts(field))")
        field.host.answerFieldReads()
        let sent = await Rig.sent(field)
        #expect(sent != nil && sent == today.sent, "now: \(sent ?? "nothing sent"); without the feature: \(today.sent ?? "nil")")
        await field.wait(Rig.quiet)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests: \(Rig.prompts(field))")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "once the answer came: asked \(field.shell.asks), read \(field.shell.reads)")
    }

    @Test(arguments: requests)
    func r10_6_theAnswerRedrawsThePanelWithTheSecondRowWithoutAnEdit(request: Request) async throws {
        let field = Self.lateField()
        Self.write(request, field)
        await field.wait(Rig.quiet)
        #expect(!Rig.everShownSecond(field), "the second row before the answer: \(Rig.shown(field))")
        #expect(field.shell.asks == 0 && field.shell.reads == 0, "before the answer: asked \(field.shell.asks), read \(field.shell.reads)")
        let draft = field.host.composer.draft
        field.host.answerFieldReads()
        try #require(await field.settle { Rig.secondIndex(field) != nil },
                     "the panel wasn't redrawn with the second row once the answer came: \(Rig.shown(field))")
        #expect(field.host.composer.draft == draft, "\(field.host.composer.draft)")
        #expect(Rig.secondIndex(field) == 0 && Rig.highlighted(field) == Rig.second, "\(Rig.shown(field))")
        #expect(await field.settle { field.shell.reads == 1 && Rig.comment(field).contains(Rig.windowChip) },
                "not read once the answer came: read \(field.shell.reads); \(Rig.shown(field))")
        #expect(field.model.requests.isEmpty, "sent without a key: \(Rig.prompts(field))")
        let sent = await field.returnSends()?.prompt
        #expect(sent?.contains(Rig.windowLine) == true, "⏎ didn't send the window's text: \(sent ?? "nothing sent")")
        await field.wait(Rig.quiet)
        #expect(field.model.requests.count == 1, "\(field.model.requests.count) requests")
        #expect(field.shell.asks == 1 && field.shell.reads == 1, "asked \(field.shell.asks), read \(field.shell.reads)")
    }
}
