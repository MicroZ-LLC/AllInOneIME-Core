import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Quality079EgressSentinelCachedAcceptanceTests {
    @Test(arguments: [ESSource.hiddenWord, .apiKey])
    func aFollowUpAfterTheWordIsHiddenSendsItHidden(_ source: ESSource) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(source, .cached)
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
            let sink = destination == .claudeCode ? "hand-off" : "opened"
            rig.waitUntilSent(to: sink)
            let sinks = rig.sinks()
            #expect(sinks.entries.contains { $0.sink == sink }, "nothing was handed over: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Quality079EgressSentinelHiddenAcceptanceTests.ownStores)
            #expect(leaks.isEmpty, "cliReplay × \(source) → \(destination): \(leaks)")
        }
    }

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
            rig.sendReportThenOpenIt()
            let sinks = rig.sinks()
            #expect(sinks.entries.filter { $0.sink == "sent report" }.count == 1, "not sent to us once: \(sinks.entries.map(\.sink))")
            #expect(rig.host.opened.contains { $0.hasPrefix(IssueReport.newIssueAddress) }, "no new-issue page: \(rig.host.opened)")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Quality079EgressSentinelHiddenAcceptanceTests.ownStores)
            #expect(leaks.isEmpty, "report × \(source): \(leaks)")
        }
    }

    @Test(arguments: [ESPath.reply, .selection, .autocomplete, .frontContext])
    func aFieldReadBeforeItWasToldAPasswordFieldSendsNothingAfter(_ path: ESPath) async {
        await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(.passwordField, .cached)
            let rig = ESRig(autocomplete: path == .autocomplete, app: path == .reply ? ESRig.chatApp : ESRig.editor)
            rig.host.document = "code \(sentinel.planted) and "
            rig.host.caretOffset = (rig.host.document as NSString).length
            rig.wait(0.05)
            rig.host.type("we")
            if path == .autocomplete { rig.pauseEnds() }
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
