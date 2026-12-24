import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Review076RevFix1KeptDraftOptionTapAcceptanceTests {
    private func host() -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.actionKey = .optionTap
        config.setOrder([Language.english, .chinese])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    private func heldReplyDraft() throws -> FakeHost {
        let host = host()
        host.type("@reply")
        host.press(FakeHost.tab)
        host.type("ok")
        try #require(host.composer.draftCommand == .reply && host.composer.actionKey == .optionTap)
        host.send(.blur)
        try #require(host.session.keepsDraft)
        host.session.holdKeptDraft()
        host.focus()
        try #require(host.session.keepsDraft)
        return host
    }

    private let commandUp = ModifierChange(key: .modifier(.command, .left), modifiers: [], timestamp: 1)

    @Test func letGoOfCommandWhileThePasswordFieldIsAskedLeavesTheReplyDraftHeld() throws {
        let host = try heldReplyDraft()
        var context = FieldContext(read: [.secure, .passwordField], field: FieldInfo(app: host.app))
        (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true)
        host.send(.modifiers(commandUp, context))
        #expect(host.session.keepsDraft, "the held draft went on a modifier that does nothing")
        host.releaseKeptDraft()
        #expect(host.composer.isComposing && !host.session.keepsDraft, "the draft doesn't come back")
    }

    @Test func aPasswordFieldToldStillDropsTheReplyDraft() throws {
        let host = try heldReplyDraft()
        var context = FieldContext(read: [.secure, .passwordField], field: FieldInfo(app: host.app, secure: true))
        context.passwordFieldFollows = false
        host.send(.modifiers(commandUp, context))
        #expect(!host.session.keepsDraft)
    }

    @Test func aKeyBeforeTheFieldIsToldStillDropsTheReplyDraft() throws {
        let host = try heldReplyDraft()
        var context = FieldContext(read: [.secure, .passwordField], field: FieldInfo(app: host.app))
        (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true)
        host.appTypesKeys = true
        host.press(KeyEvent(keyCode: 0, characters: "x"), with: context)
        #expect(!host.session.keepsDraft && !host.preedit.contains("ok"), "\(host.preedit)")
    }
}
