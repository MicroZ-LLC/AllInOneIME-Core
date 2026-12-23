import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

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

    static func rig(_ test: ESCase, secret: Bool) -> ESRig {
        let app = secret && test.source == .passwordManager ? ESRig.passwordManager : test.path == .reply ? ESRig.chatApp : ESRig.editor
        let learns = test.path == .learnedWords
        let rig = ESRig(autocomplete: test.path == .autocomplete, app: app, english: !learns, chineseFirst: learns)
        if secret, test.source == .passwordField { rig.host.passwordField = true }
        if secret, test.source == .secureInput { rig.secureInput.withLock { $0 = true } }
        rig.wait(0.05)
        return rig
    }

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
            if rig.isPrivate {
                rig.wait(0.3)
            } else {
                rig.host.settle { rig.host.panel?.rows.first?.comment.hasPrefix("Notes:") == true }
            }
            rig.send()
        case .question, .agent, .note:
            rig.host.document = planted
            rig.pick(path.rawValue)
            rig.host.type(typed)
            rig.send(timeout: 2)
            rig.wait(0.2)
        case .learnedWords:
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
