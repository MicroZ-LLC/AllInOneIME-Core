import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct MagicKeyTypingAcceptanceTests {
    typealias Rig = SelectionReadRig

    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let words = ["你好", "拟好", "泥好", "你号", "倪浩"]
    static let safari = SearchResult(name: "Safari", path: "/Applications/Safari.app")

    struct Field {
        let host: FakeHost
        let engine: FakeEngine
        let model: OneAtKeyAloneTests.Model
        let magicKey: Rig.MagicKey

        init(_ magicKey: Rig.MagicKey = .at, layout: CandidateArrangement = .horizontal, english: Bool = false) {
            var config = Config.default
            config.uiLanguage = "en"
            config.provider = .apple
            config.claudeInBackground = false
            config.candidateLayout = layout
            config.setOrder([Language.chinese, .english])
            if magicKey == .combination { config.magicChord = GearKeepsTextAcceptanceTests.chord } else { config.commandTrigger = magicKey.rawValue }
            let (fixed, model, engine) = (config, OneAtKeyAloneTests.Model(), FakeEngine())
            engine.dictionary["nihao"] = MagicKeyTypingAcceptanceTests.words
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
                                           loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            services.programInstalled = { _ in true }
            services.instantResults = { query, _ in query == "saf" ? [MagicKeyTypingAcceptanceTests.safari] : [] }
            host = FakeHost(services: services)
            (self.engine, self.model, self.magicKey) = (engine, model, magicKey)
            host.focus()
            host.composer.setInputMode(english ? .english : .chinese)
        }

        var composer: Composer { host.composer }
        var written: String { String(composer.draft.dropFirst(composer.commandTrigger.count)) }
        var shown: PanelModel { host.panel?.shown ?? PanelModel() }
        var rows: [String] { shown.rows.map(\.text) }
        var listOpen: Bool { shown.rows.count > 1 && rows == host.panel?.rows.map(\.text) }

        func command(_ text: String = "") {
            host.press(magicKey.event)
            host.type(text)
        }

        func press(_ keys: KeyEvent...) { for key in keys { host.press(key) } }

        func tapOption() {
            let option = Key.modifier(.option, .left)
            host.modifiers(ModifierChange(key: option, modifiers: [.option, .leftOption], timestamp: 100))
            host.modifiers(ModifierChange(key: option, modifiers: [], timestamp: 100.1))
        }

        func pause() { host.fireTimers(where: Self.isPause) }

        static func isPause(_ timer: TimerID) -> Bool { if case .oneAtPause = timer { true } else { false } }

        func expectOnly(_ text: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(!composer.engineState.isComposing && written == text, "\(note): \(composer.draft)", sourceLocation: sourceLocation)
            #expect(host.document.isEmpty && model.requests.isEmpty && !composer.isLevelTwo, "\(note): \(host.document)",
                    sourceLocation: sourceLocation)
        }

        func expectAsked(_ text: String, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
            host.settle(timeout: 5) { !model.requests.isEmpty }
            let sent = model.requests.map { YourNameAcceptanceTests.texts($0).joined(separator: "\n") }
            #expect(sent.count == 1 && sent.first?.contains(text) == true, "\(note): \(sent), draft \(composer.draft)",
                    sourceLocation: sourceLocation)
            #expect(host.document.isEmpty, "\(note): \(host.document)", sourceLocation: sourceLocation)
        }
    }

    enum Pick: CaseIterable, Sendable {
        case digit, optionDigit, click

        func pick(_ place: Int, in host: FakeHost) {
            switch self {
            case .digit: host.press(k(String(place)))
            case .optionDigit: host.press(AskRowsRig.optionDigit(place))
            case .click: host.send(.pick(place - 1))
            }
        }
    }

    @Test(arguments: CandidateArrangement.allCases, Rig.MagicKey.allCases)
    func thePanelAndItsKeysAreThoseOfNormalTyping(layout: CandidateArrangement, magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            let magic = Field(magicKey, layout: layout), plain = Field(magicKey, layout: layout)
            magic.command("nihao")
            plain.host.type("nihao")
            #expect(magic.rows == Self.words, "\(magic.rows)")
            let steps: [(key: KeyEvent?, name: String)] = [
                (nil, "typed"), (FakeHost.right, "→"), (Self.left, "←"), (Self.left, "← again"), (downKey, "↓"), (upKey, "↑"),
            ]
            for (key, name) in steps {
                if let key {
                    magic.press(key)
                    plain.press(key)
                }
                #expect(magic.shown.rows == plain.shown.rows && magic.shown.highlighted == plain.shown.highlighted, "\(name): \(magic.rows)")
                #expect(magic.shown.horizontal == (layout == .horizontal) && magic.shown.candidates == nil, "\(name)")
                #expect(magic.composer.engineState == plain.composer.engineState, "\(name): \(magic.composer.engineState)")
            }
            #expect(magic.written.isEmpty && magic.host.document.isEmpty && magic.model.requests.isEmpty, "\(magic.composer.draft)")
        }
    }

    @Test(arguments: Pick.allCases, CandidateArrangement.allCases)
    func everyCandidateOnScreenCanBePicked(pick: Pick, layout: CandidateArrangement) async {
        await withInterfaceLanguage("en") {
            for (index, word) in Self.words.enumerated() {
                let field = Field(layout: layout)
                field.command("nihao")
                pick.pick(index + 1, in: field.host)
                field.expectOnly(word, "candidate \(index + 1)")
            }
        }
    }

    @Test func aRightClickRemovesTheLastCandidateOnScreen() async {
        await withInterfaceLanguage("en") {
            let field = Field()
            field.command("nihao")
            field.host.send(.delete(Self.words.count - 1))
            #expect(field.engine.deleted == [Self.words.count - 1], "\(field.engine.deleted)")
        }
    }

    @Test(arguments: Rig.MagicKey.allCases)
    func returnInTheMiddleOfTheSentencePutsTheLettersThereAndTheNextOneRuns(magicKey: Rig.MagicKey) async {
        await withInterfaceLanguage("en") {
            let field = Field(magicKey)
            field.command("nihao wo ")
            field.press(Self.left)
            field.host.type("tina")
            #expect(field.shown.footer == "Space picks · ⏎ letters as typed", "\(field.shown.footer)")
            field.press(FakeHost.enter)
            field.expectOnly("你好tina我", "the first Return")
            field.host.type("jintian")
            field.press(FakeHost.enter)
            field.expectOnly("你好tinajintian我", "typing goes on where it was")
            field.press(FakeHost.enter)
            field.expectAsked("你好tinajintian我", "\(magicKey)")
        }
    }

    @Test func theOtherWaysToRunPickTheWordsAndRunAtOnce() async {
        await withInterfaceLanguage("en") {
            for command in ["", "question "] {
                let primary = Field(), space = Field(), tap = Field()
                for field in [primary, space, tap] { field.command(command + "nihao") }
                primary.press(Rig.commandReturn)
                primary.expectAsked("你好", "⌘Return, \(command)")
                space.composer.actionKey = .optionSpace
                space.press(optionSpace)
                space.expectAsked("你好", "⌥Space, \(command)")
                tap.composer.actionKey = .optionTap
                tap.tapOption()
                tap.expectAsked("你好", "a tap of ⌥, \(command)")
            }
        }
    }

    @Test func returnDoesWhatTheLettersNameWhenItIsFirst() async throws {
        try await withInterfaceLanguage("en") {
            let app = Field()
            app.command("saf")
            try #require(app.composer.engineState.isComposing && app.composer.oneAtRows.first == .open(Self.safari))
            #expect(app.shown.footer.contains("Safari"), "\(app.shown.footer)")
            app.press(FakeHost.enter)
            #expect(app.host.opened == [Self.safari.path] && app.host.document.isEmpty, "\(app.host.opened) \(app.host.document)")

            let date = Field()
            date.command("today")
            let day = try #require(date.host.panel?.rows.first?.text)
            #expect(date.shown.footer.contains(day), "\(date.shown.footer)")
            date.press(FakeHost.enter)
            #expect(date.host.document == day, "\(date.host.document)")

            let later = Field()
            later.command("nihao tr")
            later.press(FakeHost.enter)
            later.expectOnly("你好tr", "a name further on in the sentence is no command")
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, [("jintian", "今天"), ("mingtian", "明天")])
    func returnPutsInTheLettersOfADateUntilItsWordIsPicked(magicKey: Rig.MagicKey, date: (letters: String, word: String)) async {
        await withInterfaceLanguage("en") {
            let (letters, picked) = (Field(magicKey), Field(magicKey))
            for field in [letters, picked] {
                field.engine.dictionary[date.letters] = [date.word]
                field.command(date.letters)
                #expect(field.composer.engineState.isComposing && Self.isDate(field.composer.oneAtRows.first), "the premise: \(field.rows)")
                #expect(field.shown.footer == "Space picks · ⏎ letters as typed", "\(field.shown.footer)")
            }
            letters.press(FakeHost.enter)
            letters.expectOnly(date.letters, "the first Return")
            letters.press(FakeHost.enter)
            letters.expectAsked(date.letters, "the second Return")

            picked.press(FakeHost.space)
            picked.expectOnly(date.word, "picked")
            let day = picked.host.panel?.rows.first?.text
            #expect(Self.isDate(picked.composer.oneAtRows.first), "\(picked.rows)")
            picked.press(FakeHost.enter)
            #expect(day != nil && picked.host.document == day, "\(picked.host.document)")
            #expect(picked.model.requests.isEmpty)
        }
    }

    static func isDate(_ row: OneAt.Action?) -> Bool {
        if case let .insert(insert)? = row { insert.kind == .date } else { false }
    }

    @Test(arguments: [false, true])
    func onceNothingIsComposedOneRowIsShownUntilAPause(english: Bool) async {
        await withInterfaceLanguage("en") {
            let field = Field(english: english), typed = english ? "good morning" : "nihao "
            field.command(typed)
            #expect(field.shown.rows.count == 1 && field.shown.highlighted == 0, "\(field.rows)")
            #expect(field.rows.first == field.host.panel?.rows.first?.text, "\(field.rows)")
            #expect(field.host.timerDelays.filter { Field.isPause($0.key) }.values.max() == 0.5, "\(field.host.timerDelays)")
            field.pause()
            #expect(field.listOpen, "after the pause: \(field.rows)")
            field.host.type(english ? "s" : "wo ")
            #expect(field.shown.rows.count == 1, "typing on folds it: \(field.rows)")
            for (key, place) in [(FakeHost.down, 1), (FakeHost.up, 0)] {
                field.press(key)
                #expect(field.listOpen && field.shown.highlighted == place, "↓ then ↑ move in the list: \(field.rows)")
            }
            field.expectOnly(english ? "good mornings" : "你好我", "nothing runs")
        }
    }

    @Test func aPauseWhilePinyinIsComposedShowsNoCommands() async {
        await withInterfaceLanguage("en") {
            let field = Field()
            field.command("wo nihao")
            field.pause()
            #expect(field.rows == Self.words, "a pause that began with the word before: \(field.rows)")
            field.press(FakeHost.space)
            #expect(field.shown.rows.count == 1, "picked: \(field.rows)")
            field.press(FakeHost.down)
            field.host.type("nihao")
            #expect(field.rows == Self.words, "typing on after the list opened: \(field.rows)")
        }
    }

    @Test func deletedBackToTheMagicKeyTheCommandsAreListedAtOnce() async {
        await withInterfaceLanguage("en") {
            for (typed, deletes, english) in [("", 0, false), ("wo", 2, false), ("nihao ", 2, false), ("good", 4, true)] {
                let field = Field(english: english)
                field.command(typed)
                for _ in 0..<deletes { field.press(backspaceKey) }
                field.expectOnly("", typed)
                #expect(field.listOpen, "\(typed.debugDescription): \(field.rows)")
            }
        }
    }

    @Test(arguments: Rig.MagicKey.allCases, CandidateArrangement.allCases)
    func escPutsInWhatWasTypedAsTyped(magicKey: Rig.MagicKey, layout: CandidateArrangement) async {
        await withInterfaceLanguage("en") {
            let field = Field(magicKey, layout: layout)
            field.command("nihao jintian")
            field.press(FakeHost.escape)
            #expect(field.host.document == magicKey.rawValue + "你好jintian", "\(field.host.document)")
            #expect(!field.composer.isComposing && field.host.panel == nil && field.model.requests.isEmpty)
        }
    }

    @Test func returnOverASelectionKeepsItAndCommandReturnWaitsForItAndRuns() async {
        await withInterfaceLanguage("en") {
            let letters = Rig(chinese: true), words = Rig(chinese: true)
            for rig in [letters, words] { rig.type("gaiduanyidian") }
            letters.press(FakeHost.enter)
            letters.expectStillReading("Return")
            #expect(letters.composer.draft == "@gaiduanyidian", "\(letters.shown)")
            letters.host.answerFieldReads()
            letters.quiet()
            letters.expectNothingDone("the selection is there")
            letters.press(FakeHost.enter)
            letters.expectAskedOnce(aboutSelection: true, holding: ["gaiduanyidian"], "Return again")

            words.press(Rig.commandReturn)
            words.expectStillReading("⌘Return")
            words.host.answerFieldReads()
            words.expectAskedOnce(aboutSelection: true, holding: ["改短一点"], "⌘Return")
        }
    }

    @Test func inZhuyinReturnPutsInTheTextAsShown() async {
        await withInterfaceLanguage("en") {
            let engine = OneAtZhuyinFluencyTests.FluencyBopomofoEngine(), host = OneAtZhuyinFluencyTests().field(engine)
            host.type("@su3cl3")
            #expect(host.panel?.shown.rows.map(\.text) == ["你好", "妳好"] && host.panel?.shown.footer == "Space picks · ⏎ puts it in")
            host.press(FakeHost.enter)
            #expect(host.composer.draft == "@你好" && !host.composer.engineState.isComposing && !host.composer.isLevelTwo, "\(host.composer.draft)")
            #expect(host.document.isEmpty)
        }
    }
}
