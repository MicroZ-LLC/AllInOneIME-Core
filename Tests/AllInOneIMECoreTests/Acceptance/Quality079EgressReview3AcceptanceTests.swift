import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

// The third review of 0.7.9/egress-sentinel (at 67c3121), the findings the maintainer kept, each reproduced end to end
// through a real `InputSession` (the sentinel's rig, Quality079EgressSentinelRig.swift, and the earlier reviews' helpers,
// used as they are) and, where the finding names one, at the function it points at. Written by a separate test author
// (AGENTS.md rule 11). The launch's own order (a password check and the page; the check off the key's thread):
// Quality079EgressLaunchAcceptanceTests.swift.
//
// 1. ⌘⏎'s "go on in the session" (`.claudeSession`) resumes the input method's own CLI session with the next question
//    typed (`Composer.handOff(to:)` → `.continueClaudeSession(followUp:)`): that branch returns before the conversation
//    goes through `Egress`, so a hidden word or a key in the follow-up goes to the CLI as typed. Every other hand-off
//    hides it and says so in its notice. Here the sentinel's way (the rig's "claude session" sink, which the sentinel
//    suite never reached: it had no session of its own, Quality079EgressSentinelCachedAcceptanceTests says so), and
//    the composer's.
// 3. The Mac reads the settings file two ways (`LiveConfig`): what typing goes by, the defaults while the file doesn't
//    parse (`LiveConfig.current`, the session's `SessionServices.loadSettings`), and a request's, which throws then
//    (`Converter.loadConfig`, `ConfigError.malformed`: the request is refused and says why). The defaults hide nothing
//    (`Config.default.redaction`), so with the file broken mid-edit a hand-off goes in clear, where a request to the
//    provider is refused. The minimal representation these tests assume, the one the core has: the settings unreadable
//    is the converter's loader throwing while the session's settings are `Config.default` (`SettingsFile`). Fail
//    closed: nothing goes to an agent, a CLI or a web chat while the file can't be read, and a notice says so; read
//    again, it goes, hidden.
// 4. A custom terminal command's text is hidden (`Composer.startInTerminal`), then put into its arguments
//    (`CustomCommand.arguments(for:)`), which turns typographic quotes and CJK punctuation into ASCII (`halfWidth`): a
//    hidden phrase written with straight quotes (a name with an apostrophe, a host name) and typed or pasted with
//    curly ones, or with "。", isn't found, and the arguments then hold it exactly. The control: typed as written, it
//    is hidden today.

@Suite(.serialized)
struct Quality079EgressReview3AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    static let ownStores = Quality079EgressSentinelHiddenAcceptanceTests.ownStores
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)

    // MARK: - The settings file; the input method's own session

    /// `rig`'s settings file, readable or not (`unreadable`), as the Mac reads it (finding 3): the session's settings the
    /// defaults while it isn't (the interface language the test's), a request's loader throwing. `sessions`: the input
    /// method's own question sessions, given to the converter.
    final class SettingsFile: @unchecked Sendable {
        let unreadable = Locked(initialState: false)

        init(_ rig: ESRig, sessions: [SessionAgent: ClaudeSessionManager] = [:]) {
            let (box, unreadable) = (rig.config, unreadable)
            var defaults = Config.default
            defaults.uiLanguage = "en"
            let fallback = defaults
            rig.host.session.services.loadSettings = { unreadable.withLock { $0 } ? fallback : box.withLock { $0 } }
            rig.host.session.services.converter = Converter(
                client: BedrockClient(session: rig.stub.session()),
                loadConfig: {
                    if unreadable.withLock({ $0 }) {
                        throw ConfigError.malformed(path: "config.json", detail: "a comma left in an editor")
                    }
                    return box.withLock { $0 }
                },
                loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
                loadKey: { _, _ in ESRig.providerKey }, loadJargon: { _ in [] },
                questionSessions: sessions, hasAWSProfile: { _ in false })
        }
    }

    /// A rig whose `@question` goes to the input method's own Claude Code session, its process a fake (`FakeClaude`).
    final class SessionRig {
        let rig: ESRig
        let file: SettingsFile
        let fake: FakeClaude
        let claude: ClaudeSessionManager
        let folder: URL

        init(words: [String]) {
            let (fake, folder) = (FakeClaude(), TestScratch.temporary("egress-review3-\(UUID().uuidString)"))
            let rig = ESRig(words: words, app: ESRig.chatApp)
            let claude = ClaudeSessionManager(launcher: fake, store: ClaudeSessionStore(directory: folder), userSettings: { nil })
            (self.fake, self.folder, self.rig, self.claude) = (fake, folder, rig, claude)
            file = SettingsFile(rig, sessions: [.claude: claude])
            rig.edit { $0.questionBackend = QuestionBackend(.claude) }
        }

        deinit {
            claude.stop()
            try? FileManager.default.removeItem(at: folder)
        }

        /// `@question <question>` ⏎, the session's process answering it: whether the session answered (the premise).
        func askTheSession(_ question: String) -> Bool {
            rig.pick("question")
            rig.host.type(question)
            rig.host.press(FakeHost.enter)
            let fake = fake
            rig.host.settle(timeout: 20) { fake.last?.messages.isEmpty == false }
            guard let process = fake.last else { return false }
            process.started()
            process.text("Fine.")
            process.done("Fine.")
            let (composer, session) = (rig.composer, rig.host.session!)
            return rig.host.settle(timeout: 20) { composer.phase == .choosing && session.lastAnswer?.by == .claudeSession }
        }
    }

    /// Where a hand-off or a launch leaves: every sink of the rig a CLI, an agent, a web chat or its clipboard gets.
    static let handOffSinks = ["terminal", "background agent", "hand-off", "opened", "pasteboard", "claude session"]

    /// What reached a hand-off sink holding `control`.
    static func went(_ sinks: ESSinks, _ control: String) -> [String] {
        sinks.entries.filter { entry in handOffSinks.contains { entry.sink.hasPrefix($0) } && ESScan.holds(entry.text, control) }
            .map { "\($0.sink): \($0.text.prefix(160))" }
    }

    // MARK: - 1. Resuming the input method's session with a follow-up

    /// End to end: the session answered the question; ⌘⏎, a follow-up typed with the sentinel in it, ⌥1 (the session):
    /// the follow-up the CLI is resumed with holds its placeholder, never the value.
    @Test(arguments: [ESSource.hiddenWord, .apiKey])
    func aSessionResumedWithAFollowUpGetsNoHiddenValue(_ source: ESSource) async throws {
        try await withInterfaceLanguage("en") {
            let sentinel = ESSentinel.make(source, .plain)
            let (asked, followed) = (Review.control(), Review.control())
            let s = SessionRig(words: sentinel.words)
            try #require(s.askTheSession("explain \(asked)"), "the premise: the session answered")
            try #require(s.rig.composer.handoffShown.first == .claudeSession, "the premise: \(s.rig.composer.handoffShown)")
            let mark = s.rig.mark()
            s.rig.host.press(Self.commandReturn)
            s.rig.host.type("and \(followed) \(sentinel.planted) too")
            #expect(s.rig.composer.refineText.contains(sentinel.planted), "the follow-up wasn't typed (the case is wrong): \(s.rig.composer.refineText)")
            s.rig.host.press(AskRowsRig.optionDigit(1))
            s.rig.host.settle(timeout: 3) { s.rig.sinks(after: mark).any("claude session", holds: followed) }
            let sinks = s.rig.sinks(after: mark)
            #expect(sinks.any("claude session", holds: followed),
                    "\(source): the session wasn't resumed with the follow-up: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "resume × \(source): the follow-up went to the CLI in clear: \(leaks)")
        }
    }

    /// The composer (Composer+QuestionChat.swift, `handOff(to:)`): the follow-up of `.continueClaudeSession` holds the
    /// placeholder, and the notice says one value was hidden, as every hand-off's does (`Egress.told`).
    @Test(arguments: [ESSource.hiddenWord, .apiKey])
    func theFollowUpTheSessionIsResumedWithIsHidden(_ source: ESSource) throws {
        let sentinel = ESSentinel.make(source, .plain)
        let control = Review.control()
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.questionSession = true
        c.handoffChoices = ChatHandoff.withSession([.claudeCode, .claudeWeb, .copy])
        c.remembersQuestions = false
        c.setInputMode(.english)
        c.redaction = { RedactionSettings(enabled: true, customWords: sentinel.words) }
        func type(_ text: String) { for ch in text { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) } }
        _ = c.handleKeyDown(FakeHost.at)
        type("question")
        _ = c.handleKeyDown(FakeHost.tab)
        type("one")
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("1")]), isFinal: true, id: 1)
        try #require(c.phase == .choosing, "the premise: the answer is in")
        _ = c.handleKeyDown(Self.commandReturn)
        try #require(c.showsHandoff, "the premise: ⌘⏎ shows where it goes on")
        type("and \(control) \(sentinel.planted) too")
        try #require(c.refineText.contains(sentinel.planted), "the follow-up wasn't typed (the case is wrong): \(c.refineText)")
        let effects = c.handOff(to: .claudeSession)
        let followUps = effects.compactMap { effect -> String? in
            if case let .continueClaudeSession(followUp) = effect { return followUp }
            return nil
        }
        #expect(followUps.count == 1 && followUps.allSatisfy { $0.contains(control) }, "not resumed with the follow-up: \(effects)")
        #expect(!followUps.contains { ESScan.holds($0, sentinel.value) }, "\(source): resumed with it in clear: \(followUps)")
        let notices = effects.compactMap { effect -> String? in
            if case let .notice(text) = effect { return text }
            return nil
        }
        let hidden = PanelRedaction.hiddenLine(1, language: c.messages.language)
        #expect(notices.contains { $0.contains(hidden) }, "\(source): the notice doesn't say what was hidden: \(notices)")
    }

    // MARK: - 3. The settings file can't be read

    /// The ways out that go by the session's settings (`Composer.redaction`).
    enum Way: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// `@agent`, started in Terminal as the file has it.
        case agent
        /// ⌘⏎'s first: Claude Code started with the conversation.
        case handOff
        /// ⌘⏎'s "go on in the session", a follow-up typed.
        case resume
        var testDescription: String { rawValue }
    }

    /// Hiding on, a hidden word in what is about to go (`@agent`'s prompt, the conversation, the follow-up); the file
    /// stops parsing before the key that sends it: nothing reaches an agent, a CLI or a web chat, and a notice is up that
    /// isn't the one saying it went. (`@agent`: once the file reads again, a new launch goes, the word hidden.)
    @Test(arguments: Way.allCases)
    func nothingIsHandedOnWhileTheSettingsFileCantBeRead(_ way: Way) async throws {
        try await withInterfaceLanguage("en") {
            let word = "Zorquil" + ESSentinel.letters(6)
            let control = Review.control()
            let s = way == .resume ? SessionRig(words: [word]) : nil
            let rig = s?.rig ?? ESRig(words: [word], app: ESRig.chatApp)
            let file = s?.file ?? SettingsFile(rig)
            let messages = rig.composer.messages
            let success: [String]
            switch way {
            case .agent:
                rig.pick("agent")
                rig.host.type("\(control) \(word) fix it")
                success = [messages.openedTerminal, messages.startedInBackground]
            case .handOff:
                rig.pick("question")
                rig.host.type("explain \(control) \(word)")
                rig.send()
                try #require(rig.composer.phase == .choosing, "the premise: the question was answered")
                success = [messages.opened(.claude)]
            case .resume:
                try #require(s?.askTheSession("explain \(word)") == true, "the premise: the session answered")
                success = [rig.composer.chatMessages.opened(.claude), messages.opened(.claude)]
            }
            let mark = rig.mark()
            file.unreadable.withLock { $0 = true }  // a comma left in the file, say: it doesn't parse from now on
            switch way {
            case .agent:
                rig.host.press(FakeHost.enter)
            case .handOff:
                rig.host.press(Self.commandReturn)
                rig.host.press(AskRowsRig.optionDigit(1))
            case .resume:
                rig.host.press(Self.commandReturn)
                rig.host.type("and \(control) \(word) too")
                rig.host.press(AskRowsRig.optionDigit(1))
            }
            rig.wait(0.5)
            let sinks = rig.sinks(after: mark)
            let went = Self.went(sinks, control)
            #expect(went.isEmpty, "\(way): handed on with the settings file unreadable: \(went)")
            let leaks = sinks.leaks(of: word, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(way): the hidden word left in clear: \(leaks)")
            let notice = rig.host.session.notice
            #expect(notice.map { told in !success.contains { !$0.isEmpty && told.hasPrefix($0) } } == true,
                    "\(way): no notice says why nothing went: \(notice ?? "none")")
            guard way == .agent else { return }
            // Read again: a new `@agent` goes, the word hidden.
            file.unreadable.withLock { $0 = false }
            rig.host.press(FakeHost.escape)
            rig.host.press(FakeHost.escape)
            let again = Review.control()
            let before = rig.mark()
            rig.pick("agent")
            rig.host.type("\(again) \(word) fix it")
            rig.host.press(FakeHost.enter)
            rig.host.settle(timeout: 3) { rig.sinks(after: before).any("terminal", holds: again) }
            let later = rig.sinks(after: before)
            #expect(later.any("terminal", holds: again), "the file read again, @agent didn't go: \(later.entries.map(\.sink))")
            #expect(later.leaks(of: word, ignoring: Self.ownStores).isEmpty, "the file read again, the word went in clear")
        }
    }

    // MARK: - 4. A terminal command's arguments

    /// A hidden phrase with ASCII punctuation in it, and how the user wrote it in the command's text.
    enum Written: String, CaseIterable, CustomTestStringConvertible, Sendable {
        /// "O'Zorquil…" typed as hidden: found today (the control).
        case asHidden
        /// "O'Zorquil…" pasted with a typographic apostrophe, "O’Zorquil…".
        case curlyApostrophe
        /// `codename "Zorquil…"` pasted with curly quotes, `codename “Zorquil…”` (the review's case).
        case curlyQuotes
        /// "zorquil….example" (a host name) typed with a Chinese full stop, "zorquil…。example".
        case ideographicFullStop
        var testDescription: String { rawValue }

        /// The phrase the settings hide, and the text the user writes.
        func make() -> (hidden: String, written: String) {
            let name = "Zorquil" + ESSentinel.letters(5)
            switch self {
            case .asHidden: return ("O'" + name, "O'" + name)
            case .curlyApostrophe: return ("O'" + name, "O\u{2019}" + name)
            case .curlyQuotes: return ("codename \"\(name)\"", "codename \u{201C}\(name)\u{201D}")
            case .ideographicFullStop: return (name.lowercased() + ".example", name.lowercased() + "\u{3002}example")
            }
        }
    }

    /// `@deploy <text>`, a custom terminal command whose program gets the text in an argument: no argument holds the
    /// hidden phrase, however its punctuation was written.
    @Test(arguments: Written.allCases)
    func aTerminalCommandsArgumentsHoldNoHiddenPhrase(_ written: Written) async {
        await withInterfaceLanguage("en") {
            let (hidden, typed) = written.make()
            let control = Review.control()
            let rig = ESRig(words: [hidden], app: ESRig.editor)
            rig.edit { $0.customCommands.append(CustomCommand(name: "deploy", type: .terminal, argv: ["deploy", "--note", "{input}"])) }
            rig.pick("deploy")
            rig.host.type(control + " ")
            rig.enter(typed)
            #expect(rig.composer.draft.contains(typed), "\(written): the text isn't in the draft (the case is wrong): \(rig.composer.draft)")
            rig.host.press(FakeHost.enter)
            rig.host.settle(timeout: 3) { rig.sinks().any("terminal", holds: control) }
            let sinks = rig.sinks()
            #expect(sinks.any("terminal", holds: control), "\(written): the command didn't run: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: hidden, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(written): the program's arguments hold the hidden phrase: \(leaks)")
        }
    }
}
