import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct PasswordFieldAtFocusTests {
    private static let editor = "com.example.editor"

    private func host() -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.useSelection = true
        config.setOrder([Language.english, .chinese])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        let host = FakeHost(services: services)
        host.app = Self.editor
        host.document = "The report looks good"
        host.selection = 0..<21
        return host
    }

    private func macContext(_ host: FakeHost, for key: KeyEvent) -> FieldContext {
        let full = host.context
        var told = FieldContext(field: FieldInfo(app: host.app, terminal: host.terminal))
        while true {
            let missing = host.session.fieldWants(for: key, given: told).subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing)
            if missing.contains(.secure) { told.secure = full.secure }
            if missing.contains(.selectedRange) { told.selectedRange = full.selectedRange }
            if missing.contains(.selection) { told.selection = full.selection }
            if missing.contains(.beforeCaret) { told.beforeCaret = full.beforeCaret }
            if missing.contains(.text) { told.text = full.text }
            if missing.contains(.passwordField) { (told.passwordFieldUnknown, told.passwordFieldFollows) = (true, true) }
        }
    }

    private func outputs(_ host: FakeHost, _ event: SessionEvent) -> [SessionOutput] {
        host.inInterface { host.session.handle(event).outputs }
    }

    private func asks(_ outputs: [SessionOutput]) -> [Int] {
        outputs.compactMap { if case let .readPasswordField(focus) = $0 { return focus } else { return nil } }
    }

    @Test func theFocusAsksOnceAField() {
        let host = host()
        let field = FieldInfo(app: Self.editor, terminal: false)
        let first = outputs(host, .focus(field))
        #expect(asks(first) == [host.session.fieldSession], "\(first)")
        #expect(host.session.passwordField == nil, "not told until the shell answers")
        let key = outputs(host, .key(FakeHost.at, macContext(host, for: FakeHost.at)))
        #expect(asks(key).isEmpty, "asked again with a key: \(key)")
        let asked = host.session.fieldSession
        let second = outputs(host, .focus(field))
        #expect(asks(second) == [host.session.fieldSession] && host.session.fieldSession != asked, "\(second)")
    }

    @Test func noFocusAsksDuringSecureInputNorInAPasswordManager() {
        let secure = host()
        #expect(asks(outputs(secure, .focus(FieldInfo(app: Self.editor, terminal: false, secure: true)))).isEmpty)

        var config = Config.default
        config.uiLanguage = "en"
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.secureInputActive = { true }
        let system = FakeHost(services: services)
        #expect(asks(outputs(system, .focus(FieldInfo(app: Self.editor, terminal: false)))).isEmpty)

        let manager = host()
        let field = FieldInfo(app: "com.1password.1password", terminal: false)
        #expect(field.textStaysHere, "the premise: a password manager")
        #expect(asks(outputs(manager, .focus(field))).isEmpty)
    }

    @Test func theFirstAtReadsTheSelectionOnceToldNone() throws {
        let host = host()
        host.focus()
        try #require(host.passwordFieldReads == 1 && host.session.passwordField == nil)
        host.send(.passwordField(false, focus: host.session.fieldSession))
        #expect(host.session.passwordField == .no)
        let context = macContext(host, for: FakeHost.at)
        #expect(context.read.contains(.selection), "\(context.read)")
        host.press(FakeHost.at, with: context)
        #expect(host.composer.selection?.text == "The report looks good")
        #expect(host.passwordFieldReads == 1, "asked \(host.passwordFieldReads) times")
    }

    @Test func theFirstAtReadsNothingWhereTheShellCouldNotTell() throws {
        let host = host()
        host.cannotTellPasswordField = true
        host.focus()
        try #require(host.passwordFieldReads == 1)
        host.send(.passwordField(nil, focus: host.session.fieldSession))
        #expect(host.session.passwordField == .unknown)
        let context = macContext(host, for: FakeHost.at)
        #expect(!context.read.contains(.selection), "\(context.read)")
        host.press(FakeHost.at, with: context)
        #expect(host.composer.isComposing && host.composer.selection == nil && !host.composer.selectionPending)
        #expect(host.selectionReads.isEmpty && host.passwordFieldReads == 1)
    }

    @Test func anAtBeforeTheAnswerStartsOnNothing() throws {
        let host = host()
        host.fieldReadsWait = true
        host.focus()
        host.press(FakeHost.at, with: macContext(host, for: FakeHost.at))
        #expect(host.composer.isComposing && host.composer.selection == nil && host.passwordFieldReads == 1)
        host.answerFieldReads()
        #expect(host.session.passwordField == .no)
        host.press(FakeHost.escape, with: macContext(host, for: FakeHost.escape))
        try #require(!host.composer.isComposing)
        host.press(FakeHost.at, with: macContext(host, for: FakeHost.at))
        #expect(host.composer.selection?.text == "The report looks good")

        let asked = host.session.fieldSession
        host.focus()
        host.send(.passwordField(true, focus: asked))
        #expect(host.session.passwordField == nil, "the field it was asked in has lost the focus")
    }
}
