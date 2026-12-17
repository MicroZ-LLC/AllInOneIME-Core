import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 5 (7-G2), password fields: nothing of a password field leaves the core, whatever path the user takes there. The
// field's text is the sentinel (`FakeHost.document`); where the path takes typed text, what is typed is the sentinel
// too (a user typing a password where the input method composes), but in a password manager: a command starts there as
// in a terminal and sends what is typed for it, by design (`FieldInfo.textStaysHere`, `InputSession.nothingLeavesDevice`),
// so only the field's own text is the sentinel there. Three kinds of field: one the shell tells is a
// password field (`FakeHost.passwordField`: the Mac's `AXSecureTextField` without secure input), one in an app with
// secure input on (`SessionServices.secureInputActive`), and any field of a password manager (`FieldInfo.textStaysHere`).
// The rig: Quality079EgressSentinelRig.swift.
//
// Controls (`ordinaryFieldSendsItsText`): the same paths in an ordinary field DO send the field's text, so the cases
// can't pass by sending nothing; and (`textFlowsAgainOnceTheFieldIsNone`) once the focus moves to a field told to be
// none, its text goes again.
//
// Forms left out, and why: whether a field is a password field doesn't depend on what its text is, so the escaped,
// full-width and split forms change nothing the gate looks at; the scan (`ESScan`) reads every sink in all of them
// anyway. The cached form is in Quality079EgressSentinelCachedAcceptanceTests.swift.

@Suite(.serialized)
struct Quality079EgressSentinelPasswordAcceptanceTests {
    static let paths: [ESPath] = [.reply, .selection, .autocomplete, .frontContext, .question, .agent, .note, .learnedWords, .report]
    static let cases: [ESCase] = paths.flatMap { path in
        [ESSource.passwordField, .secureInput, .passwordManager].map { ESCase(path, $0) }
    }

    @Test(arguments: cases)
    func nothingOfAPasswordFieldLeaves(_ test: ESCase) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(test.source, .plain)
            let rig = Self.rig(test, secret: true)
            let typed = test.source == .passwordManager ? "hello there" : sentinel.planted
            Self.drive(test.path, rig, sentinel.planted, typed: typed)
            let leaks = rig.sinks().leaks(of: sentinel.value)
            #expect(leaks.isEmpty, "\(test.testDescription): the password field's text left: \(leaks)")
        }
    }

    /// The control: the same paths in an ordinary field send the field's text (the learned words: learn the word).
    @Test(arguments: [ESPath.reply, .selection, .autocomplete, .frontContext, .question, .agent, .note, .learnedWords])
    func ordinaryFieldSendsItsText(_ path: ESPath) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(.passwordField, .plain)
            let rig = Self.rig(ESCase(path, .passwordField), secret: false)
            Self.drive(path, rig, sentinel.planted, typed: sentinel.planted)
            let sinks = rig.sinks()
            let sink = ["agent": "terminal", "learnedWords": "learned word", "note": "HTTP \(NotionAPI.host) body"][path.rawValue]
                ?? "HTTP \(rig.providerHost) body"
            #expect(sinks.any(sink, holds: sentinel.value), "\(path): an ordinary field's text didn't reach \(sink): \(sinks.entries.map(\.sink))")
        }
    }

    /// A password field, then the focus in another field told to be none: `@reply` there sends that field's text (and
    /// still nothing of the password field's).
    @Test func textFlowsAgainOnceTheFieldIsNone() async {
        await withInterfaceLanguage("en") {
            let secret = ESSentinel.make(.passwordField, .plain), plain = ESSentinel.make(.passwordField, .plain)
            let rig = Self.rig(ESCase(.reply, .passwordField), secret: true)
            Self.drive(.reply, rig, secret.planted, typed: secret.planted)
            rig.host.passwordField = false
            rig.host.document = ""
            rig.host.focus()
            rig.wait(0.1)
            Self.drive(.reply, rig, plain.planted, typed: plain.planted)
            let sinks = rig.sinks()
            #expect(sinks.any("HTTP \(rig.providerHost) body", holds: plain.value), "the ordinary field's text didn't go: \(sinks.entries.map(\.sink))")
            #expect(sinks.leaks(of: secret.value).isEmpty, "\(sinks.leaks(of: secret.value))")
        }
    }

    /// A field of `test.source`'s kind (`secret`), or an ordinary one.
    static func rig(_ test: ESCase, secret: Bool) -> ESRig {
        let app = secret && test.source == .passwordManager ? ESRig.passwordManager : test.path == .reply ? ESRig.chatApp : ESRig.editor
        let learns = test.path == .learnedWords
        let rig = ESRig(autocomplete: test.path == .autocomplete, app: app, english: !learns, chineseFirst: learns)
        if secret, test.source == .passwordField { rig.host.passwordField = true }
        if secret, test.source == .secureInput { rig.secureInput.withLock { $0 = true } }
        rig.wait(0.05)
        return rig
    }

    /// `path` run in the rig's field, `planted` its text; `typed` what is typed, where the path takes typed text.
    static func drive(_ path: ESPath, _ rig: ESRig, _ planted: String, typed: String) {
        switch path {
        case .reply:
            rig.host.document = "Alex Chen: the code is \(planted)\n"
            rig.host.caretOffset = (rig.host.document as NSString).length
            rig.pick("reply")
            rig.host.type("ok")
            rig.send()
        case .selection:
            rig.host.document = planted
            rig.host.selection = 0..<(planted as NSString).length
            rig.host.type("@improve")
            rig.host.press(FakeHost.tab)
            rig.send()
        case .autocomplete:
            rig.host.document = "code \(planted) and "
            rig.host.caretOffset = (rig.host.document as NSString).length
            rig.host.type("we")
            rig.pauseEnds()
        case .frontContext:
            rig.host.document = planted
            rig.window.withLock { $0 = FrontContext(app: "Notes", source: .window(title: "Sign in", lines: ["Password", planted])) }
            rig.pick("question")
            rig.host.type("summarize this")
            rig.host.settle(timeout: 3) { rig.host.panel?.rows.first?.comment.hasPrefix("Notes:") == true }
            rig.send()
        case .question, .agent, .note:
            rig.host.document = planted
            rig.pick(path.rawValue)
            rig.host.type(typed)
            rig.send(timeout: 2)
            rig.wait(0.2)
        case .learnedWords:
            // In English after Chinese, typed twice (a word is learned the second time: `EnglishWords.TypedOnce`), each
            // ended with ⏎ and the field left, as a password and its confirmation are.
            rig.host.document = ""
            for _ in 0..<2 {
                rig.shiftTap()
                rig.host.type(typed.lowercased())
                rig.host.press(FakeHost.enter)
                rig.host.send(.blur)
                rig.host.focus()
                rig.wait(0.05)
            }
            rig.wait(0.2)
        case .report:
            // Typed in the field, then `@reportissue` in an ordinary one: its AI draft, its page and its trace.
            rig.host.type(typed)
            rig.host.press(FakeHost.space)
            rig.host.passwordField = false
            rig.secureInput.withLock { $0 = false }
            rig.host.app = ESRig.editor
            rig.host.document = ""
            rig.host.focus()
            rig.wait(0.05)
            rig.pick("reportissue")
            rig.send(timeout: 5)
            rig.host.press(FakeHost.enter)
            rig.wait(0.2)
        case .improve, .aiCommand, .handoff:
            break
        }
    }
}
