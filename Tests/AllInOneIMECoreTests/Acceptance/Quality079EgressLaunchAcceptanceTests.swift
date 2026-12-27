import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Quality079EgressLaunchAcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    typealias Review2 = Quality079EgressReview2AcceptanceTests
    typealias Pending = Quality079EgressReview2AcceptanceTests.Pending

    struct LaunchCase: Sendable, CustomTestStringConvertible {
        let pending: Pending
        let pageFirst: Bool
        let focusMoves: Bool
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

    static func went(_ rig: ESRig, _ sink: String, _ control: String) -> [String] {
        rig.sinks().entries.filter { $0.sink.hasPrefix(sink) && ESScan.holds($0.text, control) }.map { "\($0.sink): \($0.text.prefix(160))" }
    }

    @Test(arguments: launchCases)
    func aLaunchWaitingForThePageWaitsForItsFieldsPasswordCheckToo(_ test: LaunchCase) async {
        await withInterfaceLanguage("en") {
            Features.$frontContextInTests.withValue(test.pending.frontContext) {
                let page = Review2.page()
                let rig = Review2.rig(test.pending, page: page)
                rig.host.passwordField = test.passwordField
                rig.host.fieldReadsWait = true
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
                    let read = rig.host.waitForAnswer { event in
                        if case let .task(_, update) = event, case .page = update { return true }
                        return false
                    }
                    #expect(read, "\(test): the page wasn't read (the case is wrong)")
                    rig.wait(0.3)
                    let early = Self.went(rig, sink, control)
                    #expect(early.isEmpty, "\(test): went before its field's password check was in: \(early)")
                    rig.host.answerFieldReads()
                } else {
                    rig.host.answerFieldReads()
                    page.release()
                }
                rig.host.settle { !rig.host.session.waitsForPage }
                if test.passwordField { rig.wait(0.3) } else { rig.host.settle { !Self.went(rig, sink, control).isEmpty } }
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

    enum Launch: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agentInTerminal, agentInBackground, terminalCommand
        var testDescription: String { rawValue }

        var sink: String { self == .agentInBackground ? "background agent" : "terminal" }
        var command: String { self == .terminalCommand ? "deploy" : "agent" }

        static let deploy = CustomCommand(name: "deploy", type: .terminal, argv: ["deploy", "--note", "{input}"])

        func rig(words: [String]) -> ESRig {
            let rig = ESRig(words: words, app: ESRig.editor)
            rig.edit {
                $0.claudeInBackground = self == .agentInBackground
                if self == .terminalCommand { $0.customCommands.append(Self.deploy) }
            }
            return rig
        }

        func expected(_ sent: String) -> String {
            switch self {
            case .agentInTerminal: return ((AgentKind.claude.terminalArguments() ?? []) + [sent]).joined(separator: "\n")
            case .agentInBackground: return sent
            case .terminalCommand: return ["deploy", "--note", sent].joined(separator: "\n")
            }
        }

        func notice(_ messages: Composer.Messages) -> String? {
            switch self {
            case .agentInTerminal: return Egress.told(messages.openedTerminal, hidden: 1, language: messages.language)
            case .terminalCommand: return Egress.told(messages.ranInTerminal, hidden: 1, language: messages.language)
            case .agentInBackground: return nil
            }
        }
    }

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
            rig.host.settle { rig.sinks(after: mark).any(launch.sink, holds: control) }
            let launched = rig.sinks(after: mark).entries.filter { $0.sink == launch.sink }.map(\.text)
            #expect(launched == [launch.expected("\(control) [ITEM_1] ok")], "\(launch): not what went before: \(launched)")
            #expect(rig.host.session.notice == launch.notice(rig.composer.messages),
                    "\(launch): the notice: \(rig.host.session.notice ?? "none")")
        }
    }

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

    @Test(arguments: Launch.allCases)
    func aSlowCheckDoesNotHoldTheKey(_ launch: Launch) async throws {
        try await withInterfaceLanguage("en") {
            let (word, control) = ("Zorquil" + ESSentinel.letters(6), Review.control())
            let (words, prompt, cost) = Self.slowCheck(word: word, control: control)
            #expect(cost >= 0.15 && prompt.count <= Composer.maxPasteLength,
                    "the check isn't slow enough to tell (the case is wrong): \(cost)s, \(words.count) words, \(prompt.count) characters")
            let rig = launch.rig(words: words)
            rig.pick(launch.command)
            rig.host.clipboard = .text(prompt)
            rig.host.press(FakeHost.controlV)
            rig.host.settle { rig.composer.draft.hasSuffix(prompt) }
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
            let behind = try launch == .agentInBackground ? "\n\n" + AgentReturnsSessionAcceptanceTests.paragraphElsewhere() : ""
            #expect(launched == [launch.expected(sent) + behind], "\(launch): not what went before: \(launched.map { $0.prefix(120) })")
        }
    }
}
