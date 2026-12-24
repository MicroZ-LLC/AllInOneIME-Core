import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized, FrontContextOn())
struct WebViewApps079WakesTreeAcceptanceTests {
    typealias Rig = ReplyFixRig

    static let teams = "com.microsoft.teams2"
    static let chrome = "com.google.Chrome"
    static let editor = "com.example.editor"

    final class Gate {
        let host: FakeHost
        var asked: [String?] = []
        let secure: Bool

        init(app: String, wakes: Set<String>, secure: Bool = false, terminal: Bool = false) {
            self.secure = secure
            var services = SessionServices(loadSettings: { Config.default })
            services.frontContextAllowed = { true }
            services.secureInputActive = { secure }
            host = FakeHost(services: services)
            host.app = app
            host.terminal = terminal
            host.cannotTellPasswordField = true
            host.focus()
            host.session.services.wakesTree = { [weak self] app in
                self?.asked.append(app)
                return app.map(wakes.contains) ?? false
            }
            host.send(.passwordField(nil, focus: host.session.fieldSession))
        }

        var mayBeRead: Bool { host.session.frontMayBeRead() }
    }

    @Test func theWindowIsAskedForOnlyWhereTheReadTellsTheField() throws {
        let cases: [(app: String, wakes: Set<String>, read: Bool)] = [
            (Self.teams, [Self.teams], true),
            (Self.teams, [], false),
            (Self.editor, [Self.teams], false),
            (Self.editor, [], false),
            (Self.chrome, [], true),
        ]
        for (app, wakes, read) in cases {
            let gate = Gate(app: app, wakes: wakes)
            try #require(gate.host.session.passwordField == .unknown, "\(app): \(String(describing: gate.host.session.passwordField))")
            #expect(gate.host.session.readTellsField == read, "\(app), wakes \(wakes): readTellsField")
            #expect(gate.mayBeRead == read, "\(app), wakes \(wakes): frontMayBeRead")
        }
    }

    @Test func theServiceIsAskedAboutTheFieldsApp() {
        for app in [Self.teams, Self.editor] {
            let gate = Gate(app: app, wakes: [Self.teams])
            _ = gate.mayBeRead
            #expect(gate.asked.allSatisfy { $0 == app }, "\(app): asked about \(gate.asked)")
        }
    }

    @Test func everyOtherGuardHolds() {
        let secure = Gate(app: Self.teams, wakes: [Self.teams], secure: true)
        #expect(!secure.mayBeRead && !secure.host.session.readTellsField, "secure input")

        let password = Gate(app: Self.teams, wakes: [Self.teams])
        password.host.send(.passwordField(true, focus: password.host.session.fieldSession))
        #expect(!password.mayBeRead && !password.host.session.readTellsField, "a password field")

        let terminal = Gate(app: Self.teams, wakes: [Self.teams], terminal: true)
        #expect(!terminal.mayBeRead, "a terminal")
    }

    @Test func aFieldToldNoPasswordFieldIsReadAsBefore() {
        for wakes in [Set<String>(), [Self.teams]] {
            let gate = Gate(app: Self.teams, wakes: wakes)
            gate.host.send(.passwordField(false, focus: gate.host.session.fieldSession))
            #expect(gate.mayBeRead, "wakes \(wakes)")
        }
    }

    private func teamsField(_ shell: Rig.Shell, wakes: Bool) -> Rig.Field {
        Rig.Field(shell, app: Self.teams, english: true) { host in
            host.cannotTellPasswordField = true
            host.session.services.frontContextAllowed = { true }
            host.session.services.wakesTree = { wakes && $0 == Self.teams }
        }
    }

    @Test func replyInAWebViewHostReadsTheConversation() async {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = teamsField(shell, wakes: true)
        Rig.write(.englishWords, in: field)
        #expect(field.host.session.passwordField == .unknown)
        await Rig.returnAndAgain(field)
        #expect(shell.reads == 1, "read \(shell.reads) times (asked \(shell.asks))")
        #expect(shell.askedFor.allSatisfy { $0 == Self.teams }, "\(shell.askedFor)")
        #expect(Rig.sentTheWindow(field), "the conversation didn't go: \(Rig.prompts(field))")
    }

    @Test func replyWhereTheTreeIsNotWokenNeverReads() async {
        let shell = Rig.Shell(Rig.Suite.conversation)
        let field = teamsField(shell, wakes: false)
        Rig.write(.englishWords, in: field)
        await Rig.returnAndAgain(field, timeout: Rig.quiet)
        await field.wait(Rig.quiet)
        #expect(shell.asks == 0 && shell.reads == 0, "asked \(shell.asks), read \(shell.reads)")
        #expect(!Rig.sentTheWindow(field), "\(Rig.prompts(field))")
    }
}
