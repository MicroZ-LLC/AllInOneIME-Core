import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct MagicChordNamesAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Line = MagicChordInputLineAcceptanceTests

    static let own = [
        CustomCommand(name: "brief", type: .prompt, summary: "Shorter; not the same as @translate, ask me@example.com", prompt: "Make it brief."),
        CustomCommand(name: "py", type: .run, summary: "Python, like @open", argv: ["python3"]),
    ]

    static func texts(_ value: Any?) -> [String] {
        guard let value else { return [] }
        if let text = value as? String { return [text] }
        return Mirror(reflecting: value).children.filter { !["icon", "action"].contains($0.label ?? "") }.flatMap { texts($0.value) }
    }

    static func leaks(_ texts: [String], _ trigger: String, except allowed: [String] = []) -> [String] {
        texts.filter { text in
            let rest = allowed.reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
            return rest.contains(trigger) || rest.contains(Line.wide(trigger))
        }
    }

    static func withKey<T>(_ trigger: String, _ chord: KeyShortcut?, language: String = "en", _ body: () throws -> T) rethrows -> T {
        let interface = UIText.ScopedInterface(choice: language, commandTrigger: trigger)
        interface.magicChord = chord
        return try UIText.$scopedInterface.withValue(interface, operation: body)
    }

    static func opened(_ trigger: String, byChord: Bool, typing text: String) -> FakeHost {
        let host = Chord.host(trigger: trigger, chord: byChord ? Chord.chord : nil) { $0.customCommands = own }
        host.press(byChord ? Chord.chordKey : TriggerPunctuationAcceptanceTests.key(trigger))
        host.type(text)
        return host
    }

    static func comments(_ host: FakeHost) -> [String] { host.panel?.rows.map(\.comment) ?? [] }

    @Test(arguments: Line.characters, ["", "tr", "bri", "py", "summarize this", "remind me tomorrow at 5pm to call", "3*7+2"])
    func theRowsNameCommandsWithoutTheCharacter(trigger: String, text: String) async throws {
        try await Chord.inEnglish {
            let chord = Self.opened(trigger, byChord: true, typing: text)
            let character = Self.opened(trigger, byChord: false, typing: text)
            let (shown, before) = (Self.comments(chord), Self.comments(character))
            #expect(!shown.isEmpty, "the premise: rows for \(text.debugDescription)")
            let address = "me@example.com", kept = "\u{0}", secondCommand = "; with \(trigger)improve, both"
            let titles = chord.panel?.rows.map(\.text) ?? []
            try #require(titles.count == before.count, "\(titles)\n\(before)")
            let expected = zip(titles, before).map { title, comment in
                let name = comment.replacingOccurrences(of: secondCommand, with: "").replacingOccurrences(of: address, with: kept)
                    .replacingOccurrences(of: trigger, with: "").replacingOccurrences(of: kept, with: address)
                return name.lowercased() == title.lowercased() ? "" : name
            }
            #expect(shown == expected, "\(shown)\n\(before)")
            let leaks = Self.leaks(Self.texts(chord.panel), trigger, except: [address])
            #expect(leaks.isEmpty, "\(leaks)")
        }
    }

    @Test func aSentencesRowsAreNamedByTheCommandAlone() async {
        await Chord.inEnglish {
            for trigger in Line.characters {
                let host = Self.opened(trigger, byChord: true, typing: "summarize this"), chord = Self.comments(host)
                let character = Self.comments(Self.opened(trigger, byChord: false, typing: "summarize this"))
                let named = (host.panel?.rows ?? []).map { "\($0.text) \($0.comment)".lowercased().components(separatedBy: "improve").count - 1 }
                #expect(named.filter { $0 > 0 } == [1] && chord.contains { $0.hasSuffix("question") }, "\(named): \(host.panel?.rows ?? [])")
                #expect(character.contains("\(trigger)improve") && character.contains { $0.hasSuffix("\(trigger)question") }, "\(character)")
            }
        }
    }

    @Test func aCommentKeepsAnAddressAndDropsTheCharacterBeforeAName() async {
        await Chord.inEnglish {
            let chord = Self.comments(Self.opened("~", byChord: true, typing: "bri"))
            #expect(chord.contains("Shorter; not the same as translate, ask me@example.com"), "\(chord)")
            let character = Self.comments(Self.opened("~", byChord: false, typing: "bri"))
            #expect(character.contains("Shorter; not the same as ~translate, ask me@example.com"), "\(character)")
        }
    }

    @Test(arguments: Line.characters)
    func theRowsOfRecentQuestionsNameNoCharacter(trigger: String) async {
        await Chord.inEnglish {
            let host = MagicChordInputLineReturnsAcceptanceTests.historyHost(trigger)
            host.press(Chord.chordKey)
            for text in ["question ", "how"] {
                host.type(text)
                let leaks = Self.leaks(Self.texts(host.panel), trigger)
                #expect(host.panel?.rows.isEmpty == false && leaks.isEmpty, "\(leaks)")
            }
        }
    }

    static func conversationTitle(_ trigger: String, chord: KeyShortcut?) -> String? {
        var config = Config.default
        config.setOrder([OutputLanguage("ja")])
        (config.commandTrigger, config.magicChord) = (trigger, chord)
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.setInputMode(.english)
        (composer.commandTrigger, composer.magicChord, composer.commandTriggerOn) = (trigger, chord, chord == nil)
        _ = composer.openCommandList(byChord: chord != nil)
        for letter in "improve hello" { _ = composer.handleKeyDown(k(String(letter))) }
        _ = composer.handleKeyDown(enterKey)
        #expect(composer.isAIChat, "the premise: the conversation is open: \(composer.phase)")
        return PanelPresenter(config: config, language: "en", terms: .mac).model(for: composer).chat?.title
    }

    @Test(arguments: Line.characters)
    func theConversationsTitleIsTheCommandsName(trigger: String) async throws {
        try await Chord.inEnglish {
            let chord = try #require(Self.conversationTitle(trigger, chord: Chord.chord))
            let character = try #require(Self.conversationTitle(trigger, chord: nil))
            #expect(chord.hasPrefix("improve · ") && character == trigger + chord, "\(chord), \(character)")
        }
    }

    @Test(arguments: Line.characters)
    func errorsNameCommandsWithoutTheCharacter(trigger: String) {
        func errors() -> [String] {
            [UIText.describe(CommandPipelineError.inner("py", "timed out")), CommandPipelineError.inner("py", "timed out").errorDescription ?? "",
             UIText.describe(ScriptCommand.Problem.nameTaken("improve", by: .builtIn), file: URL(fileURLWithPath: "/x")),
             UIText.describe(ScriptCommand.Problem.nameTaken("py", by: .custom), file: URL(fileURLWithPath: "/x"))]
        }
        #expect(Self.withKey(trigger, Chord.chord, errors)
            == ["py: timed out", "py: timed out", "improve is a built-in command", "py is one of your custom commands"])
        #expect(Self.withKey(trigger, nil, errors)
            == ["\(trigger)py: timed out", "\(trigger)py: timed out", "\(trigger)improve is a built-in command",
                "\(trigger)py is one of your custom commands"])
    }

    @Test(arguments: Line.characters)
    func theSummariesNameCommandsWithoutTheCharacter(trigger: String) {
        func summaries() -> [String] {
            [UIText.summary(.translate), SessionText.shortName(.atAgent, picked: .custom, custom: ["/opt/tools/team@agent"], language: "en")]
        }
        #expect(Self.withKey(trigger, Chord.chord, summaries)
            == ["Translate into your languages", "The agent command's agent (team@agent)"], "no second command can be named in the text")
        #expect(Self.withKey(trigger, nil, summaries)
            == ["Translate into your languages; with \(trigger)improve, both", "\(trigger)agent's agent (team@agent)"])
        let chinese = [Chord.chord, nil].map { chord in Self.withKey(trigger, chord, language: "zh-Hans") { UIText.summary(.translate) } }
        #expect(chinese == ["翻译成你加的语言", "翻译成你加的语言；和 \(trigger)improve 一起写就翻译加润色"])
    }

    @Test(arguments: Line.characters)
    func theNoteAboutTheSelectionNamesTheCommandAlone(trigger: String) async {
        await Chord.inEnglish {
            for byChord in [true, false] {
                let host = Chord.host(trigger: trigger, chord: byChord ? Chord.chord : nil)
                host.readsWhatIsWanted = true
                host.document = "hello world"
                host.selection = 6..<11
                host.press(byChord ? Chord.chordKey : TriggerPunctuationAcceptanceTests.key(trigger))
                host.type("open a")
                let name = byChord ? "open" : "\(trigger)open"
                #expect(host.panel?.header.contains("\(name) doesn't use the selection; it stays as it is") == true, "\(host.panel?.header ?? [])")
            }
        }
    }

    @Test(arguments: Line.characters, ["en", "zh-Hans", "zh-Hant"])
    func theDoctorNamesTheCombinationAndTheCommandsAlone(trigger: String, language: String) {
        for facts in [DAX.denied, Doc.broken, Doc.healthy] {
            var facts = facts
            facts.config?.commandTrigger = trigger
            facts.config?.magicChord = Chord.chord
            facts.skippedExtensions = []
            let texts = Self.withKey(trigger, Chord.chord, language: language) {
                Doctor.findings(facts, language: language).map { $0.text(chinese: language != "en") }
            }
            let leaks = Self.leaks(texts, trigger)
            #expect(!texts.isEmpty && leaks.isEmpty, "\(leaks)")
        }
    }

    @Test func theDoctorsLinesInEnglish() throws {
        var facts = DAX.denied
        facts.config?.commandTrigger = "~"
        let character = try #require(try DAX.finding(facts, chinese: false).detail)
        #expect(character.contains("~ commands may not read the selection") && character.contains("~agent and ~reply can't take"), "\(character)")
        facts.config?.magicChord = Chord.chord
        let chord = try #require(try DAX.finding(facts, chinese: false).detail)
        let name = MagicChord.name(Chord.chord, language: "en")
        #expect(chord.contains("\(name) commands may not read the selection") && chord.contains("agent and reply can't take"), "\(chord)")
    }

    @Test(arguments: Line.characters, WeekStatsWords.languages)
    func theWeekPageNamesNoCharacter(trigger: String, language: String) {
        for own in [true, false] {
            let snapshot = WeekStatsTriggerTests.snapshot(own: own)
            let texts = Self.withKey(trigger, Chord.chord, language: language) {
                let text = WeekStatsText(snapshot, language: language)
                return [text.hideNamesNote, text.commandHint ?? "", text.spoken(), text.spoken(forShare: true), text.menuBarRow, text.sourceSummary,
                        text.privacyNote, text.keptNote, text.headline, text.clipboardFooter]
                    + snapshot.shareCommands(hideOwnCommandNames: false, language: language).map(\.displayName)
            }
            #expect(texts.contains("question") && texts.contains("reply") && texts.contains("sig") == own, "\(texts)")
            let leaks = Self.leaks(texts, trigger)
            #expect(leaks.isEmpty, "\(language): \(leaks)")
        }
        let note = Self.withKey(trigger, Chord.chord) { WeekStatsText(WeekStatsTriggerTests.snapshot(), language: "en").hideNamesNote }
        let before = Self.withKey(trigger, nil) { WeekStatsText(WeekStatsTriggerTests.snapshot(), language: "en").hideNamesNote }
        #expect(note == "sig shows as “My command 1”" && before == trigger + note, "\(note), \(before)")
    }

    @Test(arguments: Line.characters)
    func theNoticesOfTheSessionNameNoCharacter(trigger: String) async {
        await Chord.inEnglish {
            let host = Chord.host(trigger: trigger)
            host.press(Chord.chordKey)
            let messages = host.composer.messages
            let texts = [messages.startedInBackground, messages.codeNotRun]
            #expect(Self.leaks(texts, trigger).isEmpty, "\(texts)")
            let character = Chord.host(trigger: trigger, chord: nil).composer.messages
            #expect(character.startedInBackground.contains("\(trigger)tasks") && character.codeNotRun.contains("\(trigger)py"), "as before")
        }
    }

    @Test func theNoticeOfARenamedCommandNamesNoCharacter() async {
        await Chord.inEnglish {
            let host = Chord.host(trigger: "@")
            let text = host.composer.messages.reply.renamed(old: "reply", new: "myreply")
            #expect(!text.contains("@") && text.contains("myreply"), "\(text)")
        }
    }
}
