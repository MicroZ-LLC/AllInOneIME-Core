import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct OneAtTypingTests {
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    static let two = KeyEvent(keyCode: 0x13, characters: "2")

    final class Model: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["en", "zh"]
        private let asked = Locked<[AppleModelRequest]>(initialState: [])

        var requests: [AppleModelRequest] { asked.withLock { $0 } }

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            asked.withLock { $0.append(request) }
            return AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: "OK"))
                continuation.finish()
            }
        }
    }

    func field(
        english: Bool = false, vertical: Bool = false, selected: String? = nil, words: [String: [String]] = [:],
        commands: [CustomCommand] = [], apps: [String: SearchResult] = [:]
    ) -> (host: FakeHost, model: Model) {
        var config = Config.default
        config.uiLanguage = "en"
        config.commandTrigger = "@"
        config.provider = .apple
        config.claudeInBackground = false
        config.customCommands = commands
        if vertical { config.candidateLayout = .vertical }
        let fixed = config, model = Model()
        var services = SessionServices(
            converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model), loadSettings: { fixed })
        services.levelOne = {
            let engine = FakeEngine()
            engine.dictionary.merge(words) { _, new in new }
            return .engine(engine)
        }
        services.programInstalled = { _ in true }
        services.instantResults = { query, _ in apps[query].map { [$0] } ?? [] }
        let host = FakeHost(services: services)
        if let selected {
            host.document = selected
            host.selection = 0..<(selected as NSString).length
        }
        host.focus()
        host.composer.setInputMode(english ? .english : .chinese)
        return (host, model)
    }

    func pause(_ host: FakeHost) { host.fireTimers { if case .oneAtPause = $0 { true } else { false } } }

    @Test func pinyinIsComposedInThePanelNormalTypingShows() async throws {
        try await withInterfaceLanguage("en") {
            for vertical in [false, true] {
                let (magic, _) = field(vertical: vertical), (plain, _) = field(vertical: vertical)
                magic.type("@nihao")
                plain.type("nihao")
                let shown = try #require(magic.panel?.shown), usual = try #require(plain.panel?.shown)
                #expect(shown.rows == usual.rows && shown.highlighted == usual.highlighted && shown.horizontal == usual.horizontal)
                #expect(shown.candidates == nil && shown.detail == usual.detail && !shown.showsSettings)
                #expect(shown.footer == "Space picks · ⏎ letters as typed", "\(shown.footer)")
                #expect(magic.panel?.rows.isEmpty == false && magic.panel?.folded != nil)
            }
        }
    }

    @Test func returnPutsInTheLettersThenRuns() async {
        await withInterfaceLanguage("en") {
            let (host, model) = field()
            host.type("@nihao ")
            host.type("tina")
            #expect(host.press(FakeHost.enter))
            #expect(!host.composer.engineState.isComposing && host.composer.draft.hasSuffix("tina"), "\(host.composer.draft)")
            #expect(host.composer.draft.contains("你好") && host.document.isEmpty && model.requests.isEmpty)
            host.press(FakeHost.enter)
            #expect(host.settle { !model.requests.isEmpty })
        }
    }

    @Test func returnPutsInTheLettersOfANamedCommandToo() async {
        await withInterfaceLanguage("en") {
            let (host, model) = field()
            host.type("@question")
            host.press(FakeHost.tab)
            host.type("nihao")
            #expect(host.panel?.footer == "Space picks · ⏎ letters as typed", "\(host.panel?.footer ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.composer.draft == "@question nihao" && model.requests.isEmpty, "\(host.composer.draft)")
            host.press(FakeHost.enter)
            #expect(host.settle { !model.requests.isEmpty })
        }
    }

    @Test func commandReturnPicksTheWordsAndRuns() async {
        await withInterfaceLanguage("en") {
            for typed in ["@nihao", "@question "] {
                let (host, model) = field()
                host.type(typed)
                if typed.hasSuffix(" ") { host.type("nihao") }
                host.press(Self.commandReturn)
                #expect(host.settle { !model.requests.isEmpty }, "\(typed): \(host.composer.draft)")
            }
        }
    }

    @Test func returnPicksTheCommandTheLettersName() async throws {
        try await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@tr")
            let shown = try #require(host.panel?.shown)
            #expect(shown.footer == "Space picks · ⏎ to @translate" && shown.detail == "↓ more", "\(shown.footer) \(shown.detail ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.composer.draftCommand == .translate, "\(host.composer.draft)")
        }
    }

    @Test func spaceTakesTheCommandTheLettersSpellOutAndSaysSo() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@translate")
            #expect(host.panel?.shown.footer == "Space / ⏎ to @translate", "\(host.panel?.shown.footer ?? "-")")
            host.type(" ")
            #expect(host.composer.draftCommand == .translate, "\(host.composer.draft)")
        }
    }

    @Test func downOpensTheListOfTheCommandsTheLettersName() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@re")
            #expect(host.panel?.folded != nil)
            host.press(FakeHost.down)
            #expect(host.panel?.folded == nil && host.panel?.highlighted == 1)
            let second = host.composer.oneAtRows[1]
            host.press(FakeHost.enter)
            #expect(host.composer.draftCommand == second.command, "\(host.composer.draft)")
        }
    }

    @Test func theWheelTurnsTheCandidatesNotTheCommandsTheLettersName() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@re")
            host.send(.scroll(1))
            #expect(host.panel?.folded != nil && host.composer.oneAtTypesWords && host.composer.oneAtHighlighted == 0)
        }
    }

    @Test func inEnglishTheLettersOfACommandFoldTheListToo() async throws {
        try await withInterfaceLanguage("en") {
            let (host, _) = field(english: true)
            host.type("@re")
            try #require(host.composer.oneAtNamed != nil && host.composer.oneAtRows.count > 1)
            #expect(host.panel?.shown.rows.count == 1, "\(host.panel?.shown.rows.map(\.text) ?? [])")
            pause(host)
            #expect(host.panel?.folded == nil && (host.panel?.rows.count ?? 0) > 1)
            host.press(FakeHost.enter)
            #expect(host.composer.draftCommand == .reply, "\(host.composer.draft)")
        }
    }

    @Test func aNumberPicksOnlyWhatIsOnScreen() async {
        await withInterfaceLanguage("en") {
            let optionTwo = KeyEvent(keyCode: 0x13, characters: "2", modifiers: .option)
            let (host, model) = field(english: true)
            host.type("@hello there")
            let rows = host.composer.oneAtRows
            host.press(optionTwo)
            #expect(host.panel?.folded == nil && host.composer.draft == "@hello there" && !host.composer.isLevelTwo, "the first lists them")
            #expect(host.composer.oneAtRows == rows && host.composer.oneAtHighlighted == 0 && model.requests.isEmpty)
            host.press(optionTwo)
            #expect(rows[1].command != nil && host.composer.draftCommand == rows[1].command, "\(host.composer.draft)")
        }
    }

    @Test func theCommandsAreListedAfterAPause() async throws {
        try await withInterfaceLanguage("en") {
            for english in [false, true] {
                let (host, _) = field(english: english)
                host.type("@")
                #expect(host.panel?.folded == nil, "the magic key alone lists the commands")
                host.type(english ? "hello there" : "nihao ")
                let one = try #require(host.panel?.shown)
                #expect(one.rows.count == 1 && one.highlighted == 0 && one.rows.first == host.panel?.rows.first, "\(one.rows.map(\.text))")
                #expect(one.detail == "↓ more")
                pause(host)
                #expect(host.panel?.folded == nil && (host.panel?.rows.count ?? 0) > 1)
                host.type(english ? "x" : "wo")
                #expect(host.panel?.folded != nil, "typing on folds it")
            }
        }
    }

    @Test func aPauseWhilePinyinIsComposedListsNothing() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@nihao ")
            host.type("wo")
            pause(host)
            #expect(host.panel?.folded != nil && host.composer.oneAtTypesWords)
        }
    }

    @Test func downListsThemAtOnce() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@nihao ")
            host.press(FakeHost.down)
            #expect(host.panel?.folded == nil && host.panel?.highlighted == 1)
        }
    }

    @Test func escapePutsInTheLettersAndLeaves() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@nihao ")
            host.type("wo")
            host.press(FakeHost.escape)
            #expect(host.document == "@你好wo" && !host.composer.isComposing, "\(host.document)")
        }
    }

    @Test func returnDoesWhatTheLettersNameBesidesCommands() async throws {
        try await withInterfaceLanguage("en") {
            NamedGlyphs.load()
            let (host, _) = field()
            host.type("@party")
            try #require(host.composer.engineState.isComposing)
            #expect(host.panel?.shown.footer == "Space picks · ⏎ to insert 🎉", "\(host.panel?.shown.footer ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.document == "🎉", "\(host.document)")
        }
    }

    @Test(arguments: [("jintian", "今天"), ("paidui", "派对"), ("yuan", "88元")])
    func returnPutsInTheLettersWhenOnlyTheirCandidateNamesARow(letters: String, candidate: String) async throws {
        try await withInterfaceLanguage("en") {
            NamedGlyphs.load()
            let (host, _) = field(words: [letters: [candidate]])
            host.type("@" + letters)
            guard case let .insert(insert)? = host.composer.oneAtRows.first, insert.strong else {
                Issue.record("the premise: \(host.composer.oneAtRows.map(\.id))")
                return
            }
            #expect(host.panel?.shown.footer == "Space picks · ⏎ letters as typed", "\(host.panel?.shown.footer ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.composer.draft == "@" + letters && host.document.isEmpty, "\(host.composer.draft) \(host.document)")
        }
    }

    @Test(arguments: [("days", "算日子", false), ("days", "suanrizi 算日子", true)])
    func returnRunsACommandFoundByItsTextOnlyWhenTheLettersFindIt(name: String, summary: String, runs: Bool) async {
        await withInterfaceLanguage("en") {
            let days = CustomCommand(name: name, type: .prompt, summary: summary, prompt: "Count the days.")
            let (host, _) = field(words: ["suanrizi": ["算日子"]], commands: [days])
            host.type("@suanrizi")
            #expect(host.composer.oneAtRows.first?.command?.name == name, "the premise: \(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            #expect((host.composer.draftCommand?.name == name) == runs, "\(host.composer.draft)")
            #expect(runs || host.composer.draft == "@suanrizi" && host.document.isEmpty, "\(host.composer.draft)")
        }
    }

    @Test(arguments: ["音乐", "yinyue"])
    func returnOpensAnAppOnlyWhenTheLettersFindIt(found: String) async {
        await withInterfaceLanguage("en") {
            let app = SearchResult(name: "网易云音乐", path: "/Applications/NeteaseMusic.app")
            let (host, _) = field(words: ["yinyue": ["音乐"]], apps: [found: app])
            host.type("@yinyue")
            #expect(host.composer.oneAtRows.first == .open(app), "the premise: \(host.composer.oneAtRows.map(\.id))")
            host.press(FakeHost.enter)
            #expect(host.opened == (found == "yinyue" ? [app.path] : []), "\(host.opened)")
            #expect(found == "yinyue" || host.composer.draft == "@yinyue", "\(host.composer.draft)")
        }
    }

    @Test(arguments: [SessionEvent.pointerDown, .commit])
    func leavingWithNothingPickedLeavesNoMagicKeyBehind(leaving: SessionEvent) async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@nihao")
            host.send(leaving)
            #expect(host.document.isEmpty && host.panel == nil && !host.composer.isComposing, "\(host.document)")
        }
    }

    @Test func onlyThePanelOfWordsToPickSaysSo() async {
        await withInterfaceLanguage("en") {
            let (host, _) = field()
            host.type("@")
            #expect(host.panel?.shown.picksWords == false)
            host.type("nihao")
            #expect(host.panel?.shown.picksWords == true)
            host.type(" ")
            #expect(host.panel?.shown.picksWords == false)
        }
    }

    @Test func returnPutsInTheLettersOfAFollowUpToo() async throws {
        try await withInterfaceLanguage("en") {
            let (host, model) = field()
            host.type("@question")
            host.press(FakeHost.tab)
            host.type("nihao ")
            host.press(FakeHost.enter)
            try #require(host.settle { host.composer.canRefine })
            host.type("wo ")
            host.type("tina")
            #expect(host.panel?.footer == "Space picks · ⏎ letters as typed · ⇧⏎ insert · Esc clear", "\(host.panel?.footer ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.composer.refineLine == "我tina" && !host.composer.engineState.isComposing && model.requests.count == 1,
                    "\(host.composer.refineLine ?? "-")")
            host.press(FakeHost.enter)
            #expect(host.settle { model.requests.count == 2 })
        }
    }

    @Test func commandReturnPicksTheWordsOfAFollowUpAndAsks() async throws {
        try await withInterfaceLanguage("en") {
            let (host, model) = field()
            host.type("@question")
            host.press(FakeHost.tab)
            host.type("nihao ")
            host.press(FakeHost.enter)
            try #require(host.settle { host.composer.canRefine })
            host.type("wo")
            #expect(host.composer.followUpWordsToPick)
            host.press(Self.commandReturn)
            #expect(host.settle { model.requests.count == 2 } && !host.composer.showsHandoff, "\(host.composer.refineLine ?? "-")")
            #expect(host.composer.refinements.last?.instruction == "我")
            try #require(host.settle { host.composer.canRefine })
            host.press(Self.commandReturn)
            let continues = host.composer.handoffRequested || host.composer.handoffShown.isEmpty
            #expect(continues, "with nothing composed it still continues elsewhere")
            #expect(model.requests.count == 2)
        }
    }

    @Test func aClickAndADigitPickTheCandidate() async {
        await withInterfaceLanguage("en") {
            let (clicked, _) = field(), (typed, _) = field()
            for host in [clicked, typed] { host.type("@nihao") }
            _ = clicked.composer.pickClicked(1)
            typed.press(Self.two)
            #expect(clicked.composer.draft == "@拟好" && typed.composer.draft == "@拟好", "\(clicked.composer.draft) \(typed.composer.draft)")
        }
    }

    @Test func theWordsStayLettersWhileTheSelectionIsRead() async {
        await withInterfaceLanguage("en") {
            let (host, model) = field(selected: "hello there")
            host.selectionReadsWait = true
            var told = host.context
            told.selection = nil
            told.selectionFollows = true
            told.beforeCaret = .unknown
            host.press(FakeHost.at, with: told)
            host.type("nihao")
            host.press(Self.left)
            #expect(host.composer.selectionPending, "the caret moves in the pinyin, and the read goes on")
            host.press(FakeHost.enter)
            #expect(host.composer.parkedForSelection == nil && host.composer.draft == "@nihao", "\(host.composer.draft)")
            var quiet = Config.default
            quiet.keyHints = false
            let hintless = PanelPresenter(config: quiet, language: "en").model(for: host.composer).shown
            #expect(hintless.rows.count == 1 && hintless.detail == "Reading the selection…", "\(hintless.detail ?? "-")")
            host.answerFieldReads()
            #expect(host.composer.selection?.text == "hello there" && model.requests.isEmpty)
        }
    }
}
