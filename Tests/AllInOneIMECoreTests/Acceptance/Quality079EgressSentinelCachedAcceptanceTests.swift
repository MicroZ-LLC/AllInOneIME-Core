import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// Row 5 (7-G2), the cached and replayed forms: the sentinel entered the core earlier (a conversation's earlier round,
// a field's text read while the field was told nothing or none), then a later request is made after the word became
// hidden or the field was told a password field; and an `@question` conversation handed to a coding CLI, which gets
// the conversation again. What left before the change is allowed (it was ordinary text then): only what leaves after it
// is searched (`ESRig.mark`). The rig: Quality079EgressSentinelRig.swift.
//
// Not driven here (no stand-in for the process): the input method's own agent session (`ClaudeSessionManager`), whose
// questions are hidden as they are written to the process (`redacting(_:for:_:)`, its own tests); ⌘⏎'s "Claude
// session" entry resumes that process's own conversation in Terminal (`continueClaudeSession`), which holds only what
// was hidden before it was sent.

@Suite(.serialized)
struct Quality079EgressSentinelCachedAcceptanceTests {
    /// `@question` with the sentinel, answered; then the word is hidden (`hideBetween`), and a follow-up asked: the
    /// follow-up's request sends the conversation again.
    @Test(arguments: [ESSource.hiddenWord, .apiKey])
    func aFollowUpAfterTheWordIsHiddenSendsItHidden(_ source: ESSource) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(source, .cached)
            // A key is hidden all along (the detector is on); a word only from the second round on.
            let rig = ESRig(words: source == .hiddenWord ? [] : sentinel.words, app: ESRig.chatApp)
            rig.pick("question")
            rig.host.type("what is \(sentinel.planted)")
            rig.send()
            #expect(rig.providerRequests.count == 1, "the first round wasn't asked")
            let mark = source == .hiddenWord ? rig.mark() : ESRig.Mark()
            if source == .hiddenWord { rig.edit { $0.redaction.customWords = [sentinel.value] } }
            rig.host.type("and why")
            rig.send()
            #expect(rig.providerRequests.count == 2, "the follow-up wasn't asked")
            let leaks = rig.sinks(after: mark).leaks(of: sentinel.value, ignoring: Quality079EgressSentinelHiddenAcceptanceTests.ownStores)
            #expect(leaks.isEmpty, "cached × \(source): the earlier round went again as it was: \(leaks)")
        }
    }

    /// An `@question` conversation whose answer named the sentinel by its placeholder (shown with the real value), handed
    /// on with ⌘⏎ and its first entry: to Claude Code (the conversation the CLI gets) or to Claude on the web (the
    /// address opened, or the pasteboard where it is too long).
    @Test(arguments: [ESSource.hiddenWord, .apiKey], [ChatHandoff.Destination.claudeCode, .claudeWeb])
    func aConversationHandedOnHidesIt(_ source: ESSource, _ destination: ChatHandoff.Destination) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(source, .cliReplay)
            let placeholder = source == .hiddenWord ? "[ITEM_1]" : "[KEY_1]"
            let rig = ESRig(words: sentinel.words, answer: "Here is \(placeholder) again.", app: ESRig.chatApp)
            rig.edit { $0.questionContinueIn = [destination] }
            rig.pick("question")
            rig.host.type("explain \(sentinel.planted)")
            rig.send()
            rig.host.press(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
            rig.host.press(AskRowsRig.optionDigit(1))
            rig.wait(0.2)
            let sinks = rig.sinks()
            let sink = destination == .claudeCode ? "hand-off" : "opened"
            #expect(sinks.entries.contains { $0.sink == sink }, "nothing was handed over: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Quality079EgressSentinelHiddenAcceptanceTests.ownStores)
            #expect(leaks.isEmpty, "cliReplay × \(source) → \(destination): \(leaks)")
        }
    }

    /// `@question` with the sentinel (hidden), then `@reportissue`: the AI's draft request, the new-issue page and the
    /// trace hold no hidden value.
    @Test(arguments: [ESSource.hiddenWord, .apiKey])
    func aReportAfterAQuestionHidesIt(_ source: ESSource) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(source, .plain)
            let rig = ESRig(words: sentinel.words, app: ESRig.chatApp)
            rig.pick("question")
            rig.host.type("explain \(sentinel.planted)")
            rig.send()
            rig.host.press(FakeHost.escape)
            rig.host.press(FakeHost.escape)
            rig.host.document += "\n"
            rig.pick("reportissue")
            rig.send(timeout: 5)
            rig.host.press(FakeHost.enter)
            rig.wait(0.2)
            let sinks = rig.sinks()
            #expect(rig.host.opened.contains { $0.hasPrefix(IssueReport.newIssueAddress) }, "no new-issue page: \(rig.host.opened)")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Quality079EgressSentinelHiddenAcceptanceTests.ownStores)
            #expect(leaks.isEmpty, "report × \(source): \(leaks)")
        }
    }

    /// The paths that read a field, after the field's text was read while it was told nothing (keys read it), then the
    /// shell tells it is a password field: nothing of it leaves from then on.
    @Test(arguments: [ESPath.reply, .selection, .autocomplete, .frontContext])
    func aFieldReadBeforeItWasToldAPasswordFieldSendsNothingAfter(_ path: ESPath) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(.passwordField, .cached)
            let rig = ESRig(autocomplete: path == .autocomplete, app: path == .reply ? ESRig.chatApp : ESRig.editor)
            rig.host.document = "code \(sentinel.planted) and "
            rig.host.caretOffset = (rig.host.document as NSString).length
            rig.wait(0.05)
            rig.host.type("we")  // each key reads the field: its text is with the session now
            if path == .autocomplete { rig.pauseEnds() }  // sent: an ordinary field's text, then
            let mark = rig.mark()
            rig.host.passwordField = true
            rig.host.send(.passwordField(true, focus: rig.host.session.fieldSession))
            rig.wait(0.05)
            Quality079EgressSentinelPasswordAcceptanceTests.drive(path, rig, sentinel.planted, typed: sentinel.planted)
            let leaks = rig.sinks(after: mark).leaks(of: sentinel.value)
            #expect(leaks.isEmpty, "cached × \(path): \(leaks)")
        }
    }
}
