import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The third review of 0.7.9/egress-sentinel (at 67c3121): a launch's own order, reproduced end to end through a real
// `InputSession` (the sentinel's rig, Quality079EgressSentinelRig.swift, and the second review's helpers, used as they
// are). Written by a separate test author (AGENTS.md rule 11). The review's other findings:
// Quality079EgressReview3AcceptanceTests.swift.
//
// 2. A launch that waits for the page (`@agent` in Terminal or in the background, `@reply`: `withPage`,
//    `readPageContext`) starts as soon as the page is in, unless its field was told a password field by then
//    (`launchWithheld`). The shell's answer for the field (asked as it took the focus, `SessionOutput.readPasswordField`,
//    off the main thread on the Mac: Accessibility, which may wait on a slow app) can come after the page: then the
//    prompt has gone, and the answer can't call it back. The tests so far gave the answer first. Here both orders, with
//    the focus kept and moved to an ordinary field: the launch waits for its field's answer as it waits for the page
//    (its field "pending" until the shell answers), whichever comes last; a password field, nothing goes; none, it goes.
// 5. (From the last round.) A launch from the key (`@agent` in Terminal or in the background, a custom terminal
//    command) checks what it sends (`Egress.check`: the hidden words, the key detectors) on the key's thread: in
//    `Composer.startInTerminal`, and again in `InputSession.runAgent` without a page (`leavingForAgent`). The Mac's key
//    thread is the main thread (rule 6: it must never be held). Two readings of "off the key's thread": what is launched
//    is launched once the check, done elsewhere, is in (not while the key is handled: `theLaunchWaitsForItsCheck…`); and
//    a check made slow (many hidden words, a long prompt; its cost measured here first) doesn't hold the key
//    (`aSlowCheckDoesNotHoldTheKey`). In both, what goes is what went before (the same arguments, the same prompt, the
//    same notice).

@Suite(.serialized)
struct Quality079EgressLaunchAcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    typealias Review2 = Quality079EgressReview2AcceptanceTests
    typealias Pending = Quality079EgressReview2AcceptanceTests.Pending

    // MARK: - 2. A launch waiting for the page, and its field's password check

    struct LaunchCase: Sendable, CustomTestStringConvertible {
        let pending: Pending
        /// The page read before the field's answer comes in (else after).
        let pageFirst: Bool
        /// The focus moved to an ordinary field (told none) before either.
        let focusMoves: Bool
        /// What the field it was written in is: a password field, or none.
        let passwordField: Bool
        var testDescription: String {
            [pending.rawValue, pageFirst ? "page first" : "answer first", focusMoves ? "focus moved" : "focus kept",
             passwordField ? "password field" : "no password field"].joined(separator: " · ")
        }
    }

    static let launchCases: [LaunchCase] = Pending.allCases.flatMap { pending in
        [true, false].flatMap { pageFirst in
            [false, true].flatMap { focusMoves in
                [true, false].map { LaunchCase(pending: pending, pageFirst: pageFirst, focusMoves: focusMoves, passwordField: $0) }
            }
        }
    }

    /// What reached `sink` holding `control`.
    static func went(_ rig: ESRig, _ sink: String, _ control: String) -> [String] {
        rig.sinks().entries.filter { $0.sink.hasPrefix(sink) && ESScan.holds($0.text, control) }.map { "\($0.sink): \($0.text.prefix(160))" }
    }

    /// Submitted in a field not told yet (the shell's answer, asked as it took the focus, held back), the page read
    /// slowly. Then, in the case's order, the page and the field's answer. Page first: nothing goes until the answer is
    /// in. Once both are: a password field, nothing has gone (and `@reply`'s panel waits for no answer); none, it goes.
    @Test(arguments: launchCases)
    func aLaunchWaitingForThePageWaitsForItsFieldsPasswordCheckToo(_ test: LaunchCase) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(test.pending.frontContext) {
                let page = Review2.page()
                let rig = Review2.rig(test.pending, page: page)
                rig.host.passwordField = test.passwordField
                rig.host.fieldReadsWait = true  // the shell's answer for this field, asked at its focus, held back
                let control = Review.control()
                Review2.submit(test.pending, rig, "\(control) fix it")
                let sink = test.pending.sink(rig)
                #expect(rig.host.session.waitsForPage, "\(test): no page asked for: \(rig.host.session.notice ?? "-")")
                #expect(!rig.host.session.nothingLeavesDevice(), "\(test): the field was already told (the case is wrong)")
                let written = rig.host.session.fieldSession
                if test.focusMoves {
                    rig.host.passwordField = false
                    rig.host.focus()
                    rig.host.send(.passwordField(false, focus: rig.host.session.fieldSession))
                    #expect(rig.host.session.fieldSession != written, "\(test): the focus didn't move (the case is wrong)")
                }
                if test.pageFirst {
                    page.release()
                    let read = rig.host.waitForAnswer(timeout: 5) { event in
                        if case let .task(_, update) = event, case .page = update { return true }
                        return false
                    }
                    #expect(read, "\(test): the page wasn't read (the case is wrong)")
                    rig.wait(0.3)  // the page handed to the session, the field's answer still held back
                    let early = Self.went(rig, sink, control)
                    #expect(early.isEmpty, "\(test): went before its field's password check was in: \(early)")
                    rig.host.answerFieldReads()  // the field it was written in: its answer comes in only now
                } else {
                    rig.host.answerFieldReads()
                    page.release()
                }
                rig.host.settle(timeout: 5) { !rig.host.session.waitsForPage }
                if test.passwordField { rig.wait(0.3) } else { rig.host.settle(timeout: 3) { !Self.went(rig, sink, control).isEmpty } }
                let went = Self.went(rig, sink, control)
                if test.passwordField {
                    #expect(went.isEmpty, "\(test): written in a password field, it went: \(went)")
                    if test.pending == .reply { #expect(!rig.busy, "\(test): the panel still waits for an answer") }
                } else {
                    #expect(!went.isEmpty, "\(test): written in an ordinary field, it didn't go: \(rig.sinks().entries.map(\.sink))")
                }
            }
        }
    }

    // MARK: - 5. The check of a launch from the key, off the key's thread

    /// A launch from the key, without a page (the field in an editor, not a browser).
    enum Launch: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agentInTerminal, agentInBackground, terminalCommand
        var testDescription: String { rawValue }

        /// The rig's sink it leaves by.
        var sink: String { self == .agentInBackground ? "background agent" : "terminal" }
        /// The command typed.
        var command: String { self == .terminalCommand ? "deploy" : "agent" }

        static let deploy = CustomCommand(name: "deploy", type: .terminal, argv: ["deploy", "--note", "{input}"])

        /// A rig hiding `words` that launches so.
        func rig(words: [String]) -> ESRig {
            let rig = ESRig(words: words, app: ESRig.editor)
            rig.edit {
                $0.claudeInBackground = self == .agentInBackground
                if self == .terminalCommand { $0.customCommands.append(Self.deploy) }
            }
            return rig
        }

        /// What the sink gets for the prompt `sent` as it may go (hidden): as before.
        func expected(_ sent: String) -> String {
            switch self {
            case .agentInTerminal: return ((AgentKind.claude.terminalArguments() ?? []) + [sent]).joined(separator: "\n")
            case .agentInBackground: return sent
            case .terminalCommand: return ["deploy", "--note", sent].joined(separator: "\n")
            }
        }

        /// The notice once it went, one value hidden: as before (in Terminal; in the background it says it started).
        func notice(_ messages: Composer.Messages) -> String? {
            switch self {
            case .agentInTerminal: return Egress.told(messages.openedTerminal, hidden: 1, language: messages.language)
            case .terminalCommand: return Egress.told(messages.ranInTerminal, hidden: 1, language: messages.language)
            case .agentInBackground: return nil
            }
        }
    }

    /// `@agent <prompt>` or `@deploy <prompt>` ⏎, a hidden word in the prompt: nothing is launched while the key is
    /// handled (the check is done elsewhere, its answer handed back as the session's work is); then the same arguments,
    /// the same prompt (the word as its placeholder) and the same notice as before.
    @Test(arguments: [Launch.agentInTerminal, .terminalCommand])
    func theLaunchWaitsForItsCheckDoneOffTheKeysThread(_ launch: Launch) async {
        await withInterfaceLanguage("en") {
            let word = "Zorquil" + ESSentinel.letters(6)
            let control = Review.control()
            let rig = launch.rig(words: [word])
            rig.pick(launch.command)
            rig.host.type("\(control) \(word) ok")
            let mark = rig.mark()
            rig.host.press(FakeHost.enter)
            let atOnce = rig.sinks(after: mark).entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(atOnce.isEmpty, "\(launch): launched while the key was handled (its check ran on the key's thread): \(atOnce)")
            rig.host.settle(timeout: 5) { rig.sinks(after: mark).any(launch.sink, holds: control) }
            let launched = rig.sinks(after: mark).entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(launched == [launch.expected("\(control) [ITEM_1] ok")], "\(launch): not what went before: \(launched)")
            #expect(rig.host.session.notice == launch.notice(rig.composer.messages),
                    "\(launch): the notice: \(rig.host.session.notice ?? "none")")
        }
    }

    /// The prompt and the hidden words that make checking it take at least `target` seconds here, and what it takes: a
    /// prompt as long as a paste into the draft may be (`Composer.maxPasteLength`), a word hidden in it, the rest of it
    /// "a a a …"; and phrases hidden that it doesn't hold, each "a a a …" up to a word of its own, so that each of the
    /// prompt's "a" starts a match of a hundred words that fails at the last (a long prompt against a long list, made
    /// small), as many as it takes for the check (their patterns made already, `Redaction.wordRegexes`) to take that
    /// long, the fastest of three.
    static func slowCheck(word: String, control: String, target: TimeInterval = 0.3) -> (words: [String], prompt: String, cost: TimeInterval) {
        let prompt = "\(control) \(word) " + String(repeating: "a ", count: 800) + "ok"
        func phrase() -> String { String(repeating: "a ", count: 100) + "qv" + ESSentinel.letters(8) }
        var words = [word] + (0..<4).map { _ in phrase() }
        while true {
            let settings = RedactionSettings(enabled: true, customWords: words)
            _ = Egress.check([prompt], to: .handOff, settings: settings)
            let cost = (0..<3).map { _ -> TimeInterval in
                let started = Date()
                _ = Egress.check([prompt], to: .handOff, settings: settings)
                return Date().timeIntervalSince(started)
            }.min() ?? 0
            if cost >= target || words.count > 20_000 { return (words, prompt, cost) }
            let times = Int(min(16, max(2, (target / max(cost, 0.001) * 1.3).rounded(.up))))
            words += (0..<((words.count - 1) * (times - 1))).map { _ in phrase() }
        }
    }

    /// The same with a check made slow (`slowCheck`): the key that launches isn't held by it (it takes less than half the
    /// check's own time, where checking on the key's thread takes the whole of it, twice for `@agent`); what goes is
    /// what went before.
    @Test(arguments: Launch.allCases)
    func aSlowCheckDoesNotHoldTheKey(_ launch: Launch) async {
        await withInterfaceLanguage("en") {
            let (word, control) = ("Zorquil" + ESSentinel.letters(6), Review.control())
            let (words, prompt, cost) = Self.slowCheck(word: word, control: control)
            #expect(cost >= 0.15 && prompt.count <= Composer.maxPasteLength,
                    "the check isn't slow enough to tell (the case is wrong): \(cost)s, \(words.count) words, \(prompt.count) characters")
            let rig = launch.rig(words: words)
            rig.pick(launch.command)
            rig.host.clipboard = .text(prompt)
            rig.host.press(FakeHost.controlV)
            rig.host.settle(timeout: 5) { rig.composer.draft.hasSuffix(prompt) }
            #expect(rig.composer.draft.hasSuffix(prompt), "\(launch): the prompt isn't in the draft (the case is wrong)")
            let mark = rig.mark()
            let started = Date()
            rig.host.press(FakeHost.enter)
            let held = Date().timeIntervalSince(started)
            #expect(held < cost / 2,
                    "\(launch): the key was held \(held)s by a check that takes \(cost)s (\(words.count) words): it ran on the key's thread")
            rig.host.settle(timeout: 10 * cost + 3) { rig.sinks(after: mark).entries.contains { $0.sink == launch.sink } }
            let launched = rig.sinks(after: mark).entries.filter { $0.sink == launch.sink }.map(\.text)
            let sent = Egress.check([prompt], to: .handOff, settings: RedactionSettings(enabled: true, customWords: words))
                .sent([prompt])?.first ?? ""
            #expect(sent.contains("[ITEM_1]") && !sent.contains(word), "the word isn't hidden in the prompt (the case is wrong)")
            #expect(launched == [launch.expected(sent)], "\(launch): not what went before: \(launched.map { $0.prefix(120) })")
        }
    }
}
