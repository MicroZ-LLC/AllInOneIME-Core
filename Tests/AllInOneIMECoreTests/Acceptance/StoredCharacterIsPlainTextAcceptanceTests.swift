import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized, SuggestionsOneAtATime())
struct StoredCharacterIsPlainTextAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests
    typealias Base = TriggerPunctuationAcceptanceTests

    static let characters = ["~", "@", "#"]
    static let py = CustomCommand(name: "py", type: .run, summary: "Python", argv: ["python3", "-c", "{input}"])

    struct Rig {
        let host: FakeHost
        let model: OneAtKeyAloneTests.Model
        let ran: Locked<[String]>
        let trigger: String
        let byChord: Bool

        var composer: Composer { host.composer }

        init(_ trigger: String, byChord: Bool, history: QuestionHistory = QuestionHistory(), improveTranslates: Bool = false) {
            var config = Config.default
            config.uiLanguage = "en"
            config.provider = .apple
            config.claudeInBackground = false
            config.improveTranslates = improveTranslates
            config.commandTrigger = trigger
            config.magicChord = byChord ? Chord.chord : nil
            config.customCommands = [StoredCharacterIsPlainTextAcceptanceTests.py]
            config.setOrder([Language.english])
            config.setOrder([OutputLanguage.chinese, .english])
            let settled = config, model = OneAtKeyAloneTests.Model(), ran = Locked<[String]>(initialState: [])
            var services = SessionServices(converter: Converter(loadConfig: { settled }, loadJargon: { _ in [] }, appleModel: model),
                                           loadSettings: { settled })
            services.levelOne = { .engine(FakeEngine()) }
            services.programInstalled = { _ in true }
            services.loadQuestionHistory = { history }
            services.runProgram = { command, input in
                ran.withLock { $0.append("\(command.name) \(input)") }
                return OneAtKeyAloneTests.printing("4")
            }
            host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
            (self.model, self.ran, self.trigger, self.byChord) = (model, ran, trigger, byChord)
            host.press(byChord ? Chord.chordKey : Base.key(trigger))
        }

        func type(_ text: String) {
            for character in text {
                host.press(String(character) == trigger ? Base.key(trigger) : character == " " ? FakeHost.space : k(String(character)))
            }
        }

        func start(sourceLocation: SourceLocation = #_sourceLocation) -> AppleModelRequest? {
            host.press(FakeHost.enter)
            host.settle(timeout: 5) { !model.requests.isEmpty }
            host.settle(timeout: 0.1) { false }
            #expect(model.requests.count == 1, "\(model.requests.count) requests, draft \(composer.draft)", sourceLocation: sourceLocation)
            return model.requests.first
        }
    }

    static func sent(_ text: String, _ trigger: String, byChord: Bool) -> (request: AppleModelRequest?, ran: [String], active: Command?) {
        let rig = Rig(trigger, byChord: byChord)
        rig.type(text)
        let request = rig.start()
        return (request, rig.ran.withLock { $0 }, rig.composer.activeCommand)
    }

    @Test(arguments: characters)
    func inACommandsTextTheCharacterOpensNoListAndNamesNoSecondCommand(_ trigger: String) async {
        await Chord.inEnglish {
            let text = "a \(trigger)improve b"
            let rig = Rig(trigger, byChord: true)
            rig.type("translate ")
            for end in text.indices {
                rig.type(String(text[end]))
                let typed = String(text[...end])
                #expect(rig.composer.paletteQuery == nil && rig.composer.paletteMatches.isEmpty, "\(typed): \(rig.composer.paletteMatches.map(\.name))")
                #expect(rig.host.panel?.input == PanelModel.Input(text: "translate › " + typed, caret: 12 + typed.count),
                        "\(typed): \(String(describing: rig.host.panel?.input))")
            }
            #expect(rig.composer.draftCommand == .translate && rig.composer.sentText == text, "\(rig.composer.sentText)")
        }
    }

    @Test(arguments: characters)
    func onlyTheFirstCommandIsDoneAndTheTextIsSentAsItIs(_ trigger: String) async throws {
        try await Chord.inEnglish {
            for (first, second, active) in [("translate", "improve", Command.translate), ("improve", "translate", .improve)] {
                let text = "a \(trigger)\(second) b"
                let named = Self.sent("\(first) \(text)", trigger, byChord: true)
                let plain = Self.sent("\(first) a b", trigger, byChord: true)
                let request = try #require(named.request), alone = try #require(plain.request)
                #expect(request.prompt.contains(text), "\(first): \(request.prompt)")
                #expect(request.instructions == alone.instructions, "\(first) does more than \(first)")
                #expect(named.active == active && named.ran.isEmpty, "\(first)")
            }
        }
    }

    @Test(arguments: characters)
    func aCommandOfTheUsersInTheTextRunsNothing(_ trigger: String) async throws {
        try await Chord.inEnglish {
            let text = "a \(trigger)py b"
            let (request, ran, active) = Self.sent("improve " + text, trigger, byChord: true)
            #expect(ran.isEmpty && active == .improve, "\(ran)")
            let prompt = try #require(request).prompt
            #expect(prompt.contains(text), "\(prompt)")
        }
    }

    @Test(arguments: characters)
    func withoutACombinationTheCharacterOpensTheListAndNamesASecondCommand(_ trigger: String) async throws {
        try await Chord.inEnglish {
            let list = Rig(trigger, byChord: false)
            list.type("translate a \(trigger)imp")
            #expect(list.composer.paletteQuery == "imp" && list.composer.paletteMatches.contains { $0.name == "improve" }, "\(list.composer.draft)")

            let both = Self.sent("translate \(trigger)improve text", trigger, byChord: false)
            let plain = Self.sent("translate text", trigger, byChord: false)
            let request = try #require(both.request), alone = try #require(plain.request)
            #expect(request.instructions != alone.instructions && !request.prompt.contains("improve"), "\(request.prompt)")

            let run = Self.sent("question a \(trigger)py 2+2", trigger, byChord: false)
            #expect(run.ran.count == 1 && run.ran.first?.hasPrefix("py ") == true, "\(run.ran)")
        }
    }

    @Test(arguments: characters)
    func thePlanOfAComposerFollowsTheCombination(_ trigger: String) {
        for byChord in [true, false] {
            let composer = Composer(engine: FakeEngine(), actionKey: .enter)
            composer.commands = Command.catalog([Self.py])
            (composer.commandTrigger, composer.magicChord, composer.commandTriggerOn) = (trigger, byChord ? Chord.chord : nil, !byChord)
            let plan = composer.innerPlan("a \(trigger)py b").plan
            #expect(plan.inner.map(\.command.name) == (byChord ? [] : ["py"]), "\(plan)")
            #expect(!byChord || plan.input(outputs: []) == "a \(trigger)py b", "\(plan)")
        }
    }
}

extension StoredCharacterIsPlainTextAcceptanceTests {
    static func config(_ trigger: String, chord: KeyShortcut?) -> Config {
        var config = Config.default
        config.provider = .apple
        (config.commandTrigger, config.magicChord) = (trigger, chord)
        config.setOrder([OutputLanguage.english])
        return config
    }

    static func converted(_ command: Command, _ text: String, _ config: Config) async throws -> AppleModelRequest {
        let model = StubAppleModel(answer: ["EN: Hello."])
        let converter = Converter(loadConfig: { config }, loadJargon: { _ in [] }, appleModel: model)
        for try await _ in converter.generate(command, input: text) {}
        return try #require(model.requests.first)
    }

    @Test(arguments: characters)
    func theConverterReadsNoSecondCommandWithACombination(_ trigger: String) async throws {
        for (command, second) in [(Command.translate, "improve"), (.improve, "translate")] {
            let text = "\(trigger)\(second) 你好"
            for (chord, isText) in [(Chord.chord, true), (nil, false)] as [(KeyShortcut?, Bool)] {
                let config = Self.config(trigger, chord: chord)
                let named = try await Self.converted(command, text, config), plain = try await Self.converted(command, "你好", config)
                #expect(named.prompt.contains(trigger + second) == isText, "\(command.name), \(isText): \(named.prompt)")
                #expect((named.instructions == plain.instructions) == isText, "\(command.name), \(isText)")
            }
        }
    }

    @Test(arguments: characters)
    func theTextsSayWhatTheActionKeyWillDo(_ trigger: String) async {
        await Chord.inEnglish {
            for (command, second) in [("translate", "improve"), ("improve", "translate")] {
                func hint(_ text: String, byChord: Bool) -> String {
                    let rig = Rig(trigger, byChord: byChord)
                    var config = Self.config(trigger, chord: byChord ? Chord.chord : nil)
                    config.setOrder([OutputLanguage.english, OutputLanguage("fr")])
                    rig.type("\(command) \(text)")
                    return SessionText.draftHint(rig.composer, config: config, language: "en")
                }
                let plain = hint("hello", byChord: true)
                #expect(!plain.isEmpty && hint("\(trigger)\(second) hello", byChord: true) == plain, "\(command): \(plain)")
                #expect(hint("hello", byChord: false) == plain, "\(command): \(plain)")
                guard command == "improve" else { continue }
                #expect(hint("\(trigger)\(second) hello", byChord: false) != plain, "without a combination it says both: \(plain)")
            }
        }
    }

    @Test(arguments: characters)
    func theCharacterTypedFirstGoesIntoTheLineUnderAnAnswer(_ trigger: String) async {
        await Chord.inEnglish {
            for byChord in [true, false] {
                let rig = Rig(trigger, byChord: byChord)
                rig.type("question what is rust")
                rig.host.press(FakeHost.enter)
                #expect(rig.host.settle(timeout: 30) { rig.composer.phase == .choosing && rig.composer.isQuestionChat }, "the premise: \(rig.composer.phase)")
                rig.host.press(k("$"))
                #expect(rig.composer.refineText == "$", "the premise: another symbol goes in: \(rig.composer.refineText)")
                rig.host.press(backspaceKey)
                #expect(rig.composer.refineText.isEmpty && rig.composer.isQuestionChat, "the premise: the line is empty")
                rig.host.press(Base.key(trigger))
                #expect(rig.composer.refineText == (byChord ? trigger : ""), "by combination \(byChord): \(rig.composer.refineText)")
                guard byChord else { continue }
                rig.type("hi")
                #expect(rig.composer.refineText == trigger + "hi" && rig.composer.isQuestionChat && rig.host.document.isEmpty, "\(rig.composer.refineText)")
            }
        }
    }
}
