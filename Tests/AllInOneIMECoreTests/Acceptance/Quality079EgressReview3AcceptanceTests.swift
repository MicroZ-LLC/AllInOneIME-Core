import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct Quality079EgressReview3AcceptanceTests {
    typealias Review = Quality079EgressReviewAcceptanceTests
    static let ownStores = Quality079EgressSentinelHiddenAcceptanceTests.ownStores
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)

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

        func askTheSession(_ question: String) -> Bool {
            let fake = fake
            rig.pick("question")
            guard rig.host.settle(until: { fake.last != nil }) else { return false }
            rig.host.type(question)
            rig.host.press(FakeHost.enter)
            rig.host.settle { fake.last?.messages.isEmpty == false }
            guard let process = fake.last else { return false }
            process.started()
            process.text("Fine.")
            process.done("Fine.")
            let (composer, session) = (rig.composer, rig.host.session!)
            return rig.host.settle { composer.phase == .choosing && session.lastAnswer?.by == .claudeSession }
        }
    }

    static let handOffSinks = ["terminal", "background agent", "hand-off", "opened", "pasteboard", "claude session"]

    static func went(_ sinks: ESSinks, _ control: String) -> [String] {
        sinks.entries.filter { entry in handOffSinks.contains { entry.sink.hasPrefix($0) } && ESScan.holds(entry.text, control) }
            .map { "\($0.sink): \($0.text.prefix(160))" }
    }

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
            s.rig.host.settle { s.rig.sinks(after: mark).any("claude session", holds: followed) }
            let sinks = s.rig.sinks(after: mark)
            #expect(sinks.any("claude session", holds: followed),
                    "\(source): the session wasn't resumed with the follow-up: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: sentinel.value, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "resume × \(source): the follow-up went to the CLI in clear: \(leaks)")
        }
    }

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

    enum Way: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case agent
        case handOff
        case resume
        var testDescription: String { rawValue }
    }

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
            file.unreadable.withLock { $0 = true }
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
            file.unreadable.withLock { $0 = false }
            rig.host.press(FakeHost.escape)
            rig.host.press(FakeHost.escape)
            let again = Review.control()
            let before = rig.mark()
            rig.pick("agent")
            rig.host.type("\(again) \(word) fix it")
            rig.host.press(FakeHost.enter)
            rig.host.settle { rig.sinks(after: before).any("terminal", holds: again) }
            let later = rig.sinks(after: before)
            #expect(later.any("terminal", holds: again), "the file read again, @agent didn't go: \(later.entries.map(\.sink))")
            #expect(later.leaks(of: word, ignoring: Self.ownStores).isEmpty, "the file read again, the word went in clear")
        }
    }

    enum Written: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case asHidden
        case curlyApostrophe
        case curlyQuotes
        case ideographicFullStop
        var testDescription: String { rawValue }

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
            rig.host.settle { rig.sinks().any("terminal", holds: control) }
            let sinks = rig.sinks()
            #expect(sinks.any("terminal", holds: control), "\(written): the command didn't run: \(sinks.entries.map(\.sink))")
            let leaks = sinks.leaks(of: hidden, ignoring: Self.ownStores)
            #expect(leaks.isEmpty, "\(written): the program's arguments hold the hidden phrase: \(leaks)")
        }
    }
}
