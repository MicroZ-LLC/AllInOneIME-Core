import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct StableReturnsTests {
    static let signature = "Best,\nWei"
    static let keypadReturn = KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")

    static let atOnce: [(typed: String, inserted: String)] = [("sig", signature)]
    static let returns = [FakeHost.enter, keypadReturn]

    enum ReadEnd: CaseIterable {
        case answered, gaveUp

        func apply(to host: FakeHost) {
            switch self {
            case .answered: host.answerFieldReads()
            case .gaveUp: host.selectionReadsGiveUp()
            }
        }
    }

    static let readings = ReadEnd.allCases.flatMap { end in [(end, true), (end, false)] }

    func host(history: QuestionHistory = QuestionHistory(), engine: FakeEngine = FakeEngine()) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.english])
        config.provider = .apple
        config.claudeInBackground = false
        config.customCommands = [CustomCommand(name: "sig", type: .snippet, summary: "Signature", text: Self.signature)]
        let fixed = config
        let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] },
                                  appleModel: StubAppleModel(answer: ["A language."]))
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.loadQuestionHistory = { history }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    func state(_ host: FakeHost) -> String {
        "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription), "
            + "line \(host.composer.refineText.debugDescription), phase \(host.composer.phase)"
    }

    func reading(_ typed: String, english: Bool = true) -> FakeHost {
        let host = host()
        host.composer.setInputMode(english ? .english : .chinese)
        host.selectionReadsWait = true
        var told = host.context
        told.selectionFollows = true
        host.press(FakeHost.at, with: told)
        #expect(host.composer.selectionPending, "the read is awaited: \(state(host))")
        if Arithmetic.value(of: typed) != nil { host.composer.draft += typed } else { host.type(typed) }
        #expect(host.composer.selectionPending, "still awaited after the name: \(state(host))")
        return host
    }

    func listed(_ typed: String) -> FakeHost {
        let host = host()
        host.press(FakeHost.at)
        host.type(typed)
        return host
    }

    func primary(_ key: KeyEvent, on host: FakeHost) -> KeyEvent {
        var event = key
        event.modifiers = Modifiers.kind(host.composer.modifierRoles.primary)
        return event
    }

    struct Outcome: Equatable, CustomStringConvertible {
        var taken: Bool
        var document: String
        var draft: String
        var command: String?
        var levelTwo: Bool
        var composing: Bool
        var settings: [SettingsPlace?]
        var platform: [PlatformAction]
        var opened: [String]

        var description: String {
            "taken \(taken), document \(document.debugDescription), draft \(draft.debugDescription), "
                + "command \(command ?? "none"), level two \(levelTwo), composing \(composing), "
                + "settings opened \(settings.count), platform \(platform), opened \(opened)"
        }
    }

    func outcome(_ host: FakeHost, taken: Bool) -> Outcome {
        Outcome(taken: taken, document: host.document, draft: host.composer.draft, command: host.composer.draftCommand?.name,
                levelTwo: host.composer.isLevelTwo, composing: host.composer.isComposing, settings: host.settingsOpened,
                platform: host.platformActions, opened: host.opened)
    }

    func expectAsPlainReturn(_ make: () -> FakeHost, key: KeyEvent = FakeHost.enter,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        let plain = make(), modified = make()
        let wanted = outcome(plain, taken: plain.press(key))
        let got = outcome(modified, taken: modified.press(primary(key, on: modified)))
        #expect(wanted.taken, "plain Return is taken on the list: \(wanted)", sourceLocation: sourceLocation)
        #expect(got == wanted, "primary+Return: \(got)\nplain Return: \(wanted)", sourceLocation: sourceLocation)
    }

    @Test(arguments: atOnce.indices, returns)
    func aSecondReturnWhileTheSelectionIsReadIsTaken(row: Int, key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            let (typed, inserted) = Self.atOnce[row]
            for (end, english) in Self.readings {
                let host = reading(typed, english: english)
                #expect(host.press(key), "\(end), English \(english): the first Return is taken: \(state(host))")
                #expect(host.press(key), "\(end), English \(english): the second Return never reaches the app: \(state(host))")
                end.apply(to: host)
                #expect(host.document == inserted, "\(end), English \(english): the row goes in exactly once: \(state(host))")
                #expect(!host.composer.isComposing, "\(end), English \(english): no draft left: \(state(host))")
            }
        }
    }

    @Test(arguments: atOnce.indices, returns)
    func aThirdReturnWhileTheSelectionIsReadIsTaken(row: Int, key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            let (typed, inserted) = Self.atOnce[row]
            for (end, english) in Self.readings {
                let host = reading(typed, english: english)
                let taken = [host.press(key), host.press(key), host.press(key)]
                #expect(taken == [true, true, true], "\(end), English \(english): none reaches the app: \(taken), \(state(host))")
                end.apply(to: host)
                #expect(host.document == inserted, "\(end), English \(english): the row goes in exactly once: \(state(host))")
                #expect(!host.composer.isComposing, "\(end), English \(english): no draft left: \(state(host))")
            }
        }
    }

    @Test func aSumTypedKeyByKeyIsNeverParkedSoTheNextReturnIsTheApps() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.selectionReadsWait = true
            var told = host.context
            told.selectionFollows = true
            host.press(FakeHost.at, with: told)
            host.type("3*7")
            #expect(host.composer.selectionPending, "the read goes on: \(state(host))")
            #expect(host.press(FakeHost.enter), "\(state(host))")
            #expect(host.document == "21" && !host.composer.isComposing, "\(state(host))")
            #expect(!host.press(FakeHost.enter), "the app's: \(state(host))")
            #expect(host.document == "21", "\(state(host))")
        }
    }

    @Test(arguments: returns)
    func theResultOfASumGoesInAtOnceWhileTheSelectionIsRead(key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            for (end, english) in Self.readings {
                let host = reading("3*7", english: english)
                #expect(host.press(key), "\(end), English \(english): taken: \(state(host))")
                #expect(host.document == "21" && !host.composer.isComposing, "\(end), English \(english): at once: \(state(host))")
                #expect(!host.press(key) && !host.press(key), "\(end), English \(english): the next ones are the app's: \(state(host))")
                end.apply(to: host)
                #expect(host.document == "21" && !host.composer.isComposing, "\(end), English \(english): exactly once: \(state(host))")
            }
            let host = listed("3*7")
            #expect(host.press(primary(key, on: host)), "with the primary key: \(state(host))")
            #expect(host.document == "21" && !host.composer.isComposing, "with the primary key: \(state(host))")
        }
    }

    @Test func aLetterAfterAParkedReturnGoesToTheAppAfterTheRow() async {
        await withInterfaceLanguage("en") {
            let host = reading("3*7")
            host.appTypesKeys = true
            #expect(host.press(FakeHost.enter), "\(state(host))")
            #expect(!host.press(k("x")), "the letter is the app's: \(state(host))")
            host.answerFieldReads()
            #expect(host.document == "21x", "the row, then the letter: \(state(host))")
        }
    }

    @Test func aReturnAfterTheParkedOneIsDoneIsTheApps() async {
        await withInterfaceLanguage("en") {
            for end in ReadEnd.allCases {
                let host = reading("sig")
                #expect(host.press(FakeHost.enter), "\(state(host))")
                end.apply(to: host)
                #expect(host.document == Self.signature && !host.composer.isComposing, "\(end): \(state(host))")
                #expect(!host.press(FakeHost.enter), "\(end): the app's: \(state(host))")
                #expect(host.document == Self.signature, "\(end): nothing else typed: \(state(host))")
            }
        }
    }

    @Test(arguments: atOnce.indices, returns)
    func primaryReturnPutsInWhatIsTypedByName(row: Int, key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            let (typed, inserted) = Self.atOnce[row]
            let host = listed(typed)
            let taken = host.press(primary(key, on: host))
            #expect(taken, "taken, never the app's: \(state(host))")
            #expect(host.document == inserted, "the row goes in: \(state(host))")
            #expect(!host.composer.isComposing, "\(state(host))")
        }
    }

    @Test func primaryReturnOpensACommandThatWaitsForText() async {
        await withInterfaceLanguage("en") {
            expectAsPlainReturn { listed("question") }
            let host = listed("question")
            let taken = host.press(primary(FakeHost.enter, on: host))
            #expect(taken && host.document.isEmpty, "nothing in the field: taken \(taken), \(state(host))")
            #expect(host.composer.draftCommand == .question, "the command is open: \(state(host))")
        }
    }

    @Test func primaryReturnDoesTheRowMovedTo() async {
        await withInterfaceLanguage("en") {
            func moved() -> FakeHost {
                let host = listed("")
                host.press(FakeHost.down)
                #expect(host.composer.oneAtHighlighted == 1, "\(state(host))")
                return host
            }
            expectAsPlainReturn(moved)
        }
    }

    @Test func primaryReturnOnTheBareTriggerDoesTheDefaultRow() async {
        await withInterfaceLanguage("en") {
            expectAsPlainReturn { listed("") }
        }
    }

    @Test func primaryReturnOnTheBareTriggerOpensTheHighlightedSettingsRow() async {
        await withInterfaceLanguage("en") {
            func onSettings() -> FakeHost {
                let host = listed("")
                let rows = host.composer.oneAtRows
                let index = rows.firstIndex(where: \.isSystemSettings)
                #expect(index != nil, "settings is listed: \(rows.map(\.id))")
                for _ in 0..<(index ?? 0) { host.press(FakeHost.down) }
                #expect(host.composer.oneAtHighlighted == index, "\(state(host))")
                return host
            }
            expectAsPlainReturn(onSettings)
        }
    }

    @Test func primaryReturnOnANameNoCommandHasDoesWhatReturnDoes() async {
        await withInterfaceLanguage("en") {
            expectAsPlainReturn { listed("zzqxv") }
        }
    }

    @Test(arguments: returns)
    func primaryReturnWhileTheSelectionIsReadIsParkedAndTaken(key: KeyEvent) async {
        await withInterfaceLanguage("en") {
            for end in ReadEnd.allCases {
                let host = reading("sig")
                let taken = host.press(primary(key, on: host))
                #expect(taken, "\(end): taken: \(state(host))")
                #expect(host.composer.selectionPending && host.document.isEmpty,
                        "\(end): parked, nothing typed yet: \(state(host))")
                end.apply(to: host)
                #expect(host.document == Self.signature, "\(end): the row goes in: \(state(host))")
                #expect(!host.composer.isComposing, "\(end): \(state(host))")
            }
        }
    }

    @Test func primaryReturnWithNoListAndNoDraftIsTheApps() async {
        await withInterfaceLanguage("en") {
            let host = host()
            let taken = host.press(primary(FakeHost.enter, on: host))
            #expect(!taken, "\(state(host))")
            #expect(host.document.isEmpty && !host.composer.isComposing, "\(state(host))")
        }
    }

    enum Line: String, CaseIterable {
        case bracket = "(abc"
        case question = "? ni"
        case chinese = "你好"
        case pinyin = ""
        case pinyinAfterBracket = "(ab"

        var composes: Bool { self == .pinyin || self == .pinyinAfterBracket }
    }

    func conversation(saved: Bool, engine: FakeEngine) -> FakeHost {
        var history = QuestionHistory()
        if saved {
            history.record(QuestionHistory.Entry(question: "what is rust", answer: "A language.",
                                                 date: Date(timeIntervalSince1970: 1)))
        }
        let host = host(history: history, engine: engine)
        host.press(FakeHost.at)
        host.type("question")
        host.press(FakeHost.tab)
        if saved {
            host.press(k("1"))
        } else {
            host.type("what is rust")
            host.press(FakeHost.enter)
        }
        let shown = host.settle(timeout: 30) { host.composer.phase == .choosing && host.composer.isQuestionChat }
        #expect(shown && host.composer.showsSavedAnswer == saved, "the answer is shown: \(state(host))")
        return host
    }

    func write(_ line: Line, on host: FakeHost) {
        switch line {
        case .bracket, .question:
            host.type(line.rawValue)
        case .chinese:
            host.composer.setInputMode(.chinese)
            host.type("nihao")
            host.press(FakeHost.space)
        case .pinyin, .pinyinAfterBracket:
            host.type(line.rawValue)
            host.composer.setInputMode(.chinese)
            host.type("nihao")
        }
    }

    @Test(arguments: [false, true], Line.allCases)
    func escapeInTheFollowUpLineLosesOnlyTheLineFirst(saved: Bool, line: Line) async {
        await withInterfaceLanguage("en") {
            let engine = FakeEngine()
            let host = conversation(saved: saved, engine: engine)
            write(line, on: host)
            let rounds = host.composer.chatRounds
            if line.composes {
                #expect(engine.input == "nihao", "pinyin is composed: \(engine.input), \(state(host))")
            } else {
                #expect(host.composer.refineText == line.rawValue, "the line is typed: \(state(host))")
            }
            var escapes = 0
            while host.composer.refineLine != nil && escapes < 2 {
                let taken = host.press(FakeHost.escape)
                escapes += 1
                #expect(taken && host.composer.isQuestionChat && host.composer.phase == .choosing
                            && host.composer.showsSavedAnswer == saved && host.composer.chatRounds == rounds && host.panel != nil,
                        "Escape \(escapes) keeps the conversation: \(state(host))")
            }
            #expect(host.composer.refineText.isEmpty && engine.input.isEmpty,
                    "the line is empty after \(escapes): pinyin \(engine.input), \(state(host))")
            let taken = host.press(FakeHost.escape)
            #expect(taken && !host.composer.isQuestionChat, "Escape on the empty line leaves: \(state(host))")
            if saved {
                #expect(host.composer.draft == "@question ", "back to the recent questions: \(state(host))")
            } else {
                #expect(host.composer.phase == .idle && host.composer.draft.isEmpty, "closed: \(state(host))")
            }
            #expect(host.document.isEmpty, "nothing typed into the field: \(state(host))")
        }
    }
}
