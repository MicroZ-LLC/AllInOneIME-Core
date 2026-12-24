import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct ReplyGateNoticeAcceptanceTests {
    typealias Rig = ReplyFixRig

    private func editorField(_ shell: Rig.Shell, english: Bool, uiLanguage: String = "en",
                             passwordField: Bool? = nil) -> Rig.Field {
        var config = Rig.Suite.config()
        config.uiLanguage = uiLanguage
        return Rig.Field(shell, config: config, app: Rig.editor, english: english) { host in
            if let passwordField {
                host.passwordField = passwordField
            } else {
                host.cannotTellPasswordField = true
            }
            host.session.services.frontContextAllowed = { true }
            host.session.services.wakesTree = { _ in false }
        }
    }

    @Test(arguments: ["en", "zh-Hans"], Rig.Typed.both)
    func passwordUnknownSaysNothingReadable(uiLanguage: String, typed: Rig.Typed) async {
        let shell = Rig.Shell(Rig.Suite.window)
        let field = editorField(shell, english: typed.english, uiLanguage: uiLanguage)
        Rig.write(typed, in: field)
        #expect(field.host.composer.draft == "@reply " + typed.text, "\(field.host.composer.draft)")
        #expect(field.host.session.passwordField == .unknown, "the password check: \(String(describing: field.host.session.passwordField))")
        let notice = FrontContext.nothingReadable(InterfaceWords(language: field.host.composer.messages.language))
        let sent = await Rig.returnAndAgain(field)
        await field.wait(Rig.quiet)
        #expect(Rig.noticesTold(field).contains { $0.contains(notice) },
                "no \"\(notice)\" notice: \(Rig.noticesTold(field).filter { !$0.isEmpty })")
        #expect(shell.asks == 0 && shell.reads == 0, "asked \(shell.asks), read \(shell.reads)")
        #expect(sent, "nothing was sent: draft \(field.host.composer.draft)")
        #expect(Rig.prompts(field).first?.contains(typed.text) == true, "the typed words didn't go: \(Rig.prompts(field))")
        #expect(!Rig.sentTheWindow(field), "the window went: \(Rig.prompts(field))")
    }

    @Test func passwordFieldReadsNothing() async {
        let shell = Rig.Shell(Rig.Suite.window)
        let field = editorField(shell, english: true, passwordField: true)
        Rig.write(.englishWords, in: field)
        field.press(FakeHost.enter)
        await field.wait(Rig.quiet)
        if field.model.requests.isEmpty, !field.host.composer.draft.isEmpty { field.press(FakeHost.enter) }
        await field.wait(Rig.quiet)
        #expect(shell.asks == 0 && shell.reads == 0, "asked \(shell.asks), read \(shell.reads)")
        #expect(!Rig.sentTheWindow(field), "the window went from a password field: \(Rig.prompts(field))")
    }
}
