import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, FrontContextOn())
struct PasswordFieldCancelledCommandAcceptanceTests {
    typealias Rig = FrontContextAcceptanceTests

    @Test func aCancelledCommandStartsNoReadWhenTheAnswerComes() async throws {
        let shell = Rig.Shell(nil)
        let field = Rig.Field(shell, app: Rig.Suite.editor) { host in
            host.cannotTellPasswordField = true
        }
        let host = field.host
        host.send(.passwordField(nil, focus: host.session.fieldSession))
        try #require(host.session.passwordField == .unknown)
        let asked = host.passwordFieldReads
        field.pick("reply")
        field.write(pinyin: "zhegezenmehui")
        host.fieldReadsWait = true
        field.press(FakeHost.enter)
        try #require(host.passwordFieldReads == asked + 1, "asked \(host.passwordFieldReads) times, was \(asked); draft \(host.composer.draft) reading \(host.composer.readingFrontContext) \(String(describing: host.session.passwordField))")
        for _ in 0..<4 where host.composer.isComposing { field.press(FakeHost.escape) }
        try #require(!host.composer.isComposing)
        host.send(.passwordField(false, focus: host.session.fieldSession))
        await field.wait(AskRowsRig.quiet)
        #expect(shell.reads == 0, "the window was read \(shell.reads) times for a cancelled command")
    }
}
