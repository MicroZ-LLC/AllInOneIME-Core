import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    typealias CaretLine = PinyinCaretDisplayAcceptanceTests

    static let shiftReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift)
    static let one = KeyEvent(keyCode: 0, characters: "1")
    static let two = KeyEvent(keyCode: 0, characters: "2")
    static let words = ["please", "check", "this", "now"]

    enum AsTyped: CaseIterable, Sendable {
        case escape, shiftReturn, gear

        func put(in host: FakeHost) {
            switch self {
            case .escape: host.press(FakeHost.escape)
            case .shiftReturn: host.press(LettersBeingTypedKeepTheirSpaceAcceptanceTests.shiftReturn)
            case .gear: host.send(.openSettings)
            }
        }
    }

    static func fakeEngine() -> FakeEngine {
        let engine = FakeEngine()
        for word in words { engine.dictionary[word] = [word, "体会"] }
        return engine
    }

    static func host(_ engine: PinyinEngine = fakeEngine(), scheme: PinyinScheme = .full) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.questionBackend = nil
        config.inputLanguages = [.chinese, .english]
        config.defaultInput = .chinese
        config.candidateLayout = .horizontal
        config.autocomplete = false
        config.pinyinScheme = scheme.setting
        let fixed = config
        let converter = Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: StubAppleModel(answer: ["OK"]))
        var services = SessionServices(converter: converter, loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        services.englishDictionary = { EnglishDictionary(words) }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    static func tapShift(_ host: FakeHost) {
        let shift = Key.modifier(.shift, .left)
        host.modifiers(ModifierChange(key: shift, modifiers: [.shift, .leftShift], timestamp: 100))
        host.modifiers(ModifierChange(key: shift, modifiers: [], timestamp: 100.1))
    }

    static func request(_ draft: String, _ engine: PinyinEngine = fakeEngine(), scheme: PinyinScheme = .full) throws -> FakeHost {
        let host = host(engine, scheme: scheme)
        host.composer.setInputMode(.english)
        host.type(draft)
        tapShift(host)
        try #require(host.composer.inputLanguage == .chinese && host.composer.draft == draft, "\(host.composer.draft)")
        return host
    }

    static func question(_ text: String, _ engine: PinyinEngine = fakeEngine(), scheme: PinyinScheme = .full) throws -> FakeHost {
        let host = host(engine, scheme: scheme)
        host.composer.setInputMode(.english)
        host.type("@question")
        host.press(FakeHost.tab)
        host.type(text)
        tapShift(host)
        try #require(host.composer.draft == "@question " + text && host.composer.inputLanguage == .chinese, "\(host.composer.draft)")
        return host
    }

    static func followUp() throws -> FakeHost {
        let host = try question("")
        tapShift(host)
        host.type("what is rust")
        host.press(FakeHost.enter)
        try #require(host.settle { host.composer.canRefine && host.composer.chatRounds.first?.answer == "OK" })
        tapShift(host)
        try #require(host.composer.inputLanguage == .chinese)
        return host
    }

    static func translating() throws -> FakeHost {
        let host = host()
        _ = host.session.apply(host.composer.setTranslateMode(TranslateMode.Session(target: .english)))
        host.type("please check ")
        try #require(host.composer.inModeComposition && host.composer.draft == "please check", "\(host.composer.draft)")
        return host
    }

    static func expectAdded(_ added: String, typing letters: String, in host: FakeHost, sourceLocation: SourceLocation = #_sourceLocation) {
        let (line, caret) = (host.composer.markedText, host.composer.markedCursor)
        let (before, after) = (line.prefix(caret), line.dropFirst(caret))
        host.type(letters)
        #expect(host.composer.engineState.isComposing, sourceLocation: sourceLocation)
        #expect(host.composer.markedText == before + added + after, sourceLocation: sourceLocation)
        #expect(host.composer.markedCursor == caret + added.count, sourceLocation: sourceLocation)
        #expect(host.panel?.input?.text == host.composer.markedText, sourceLocation: sourceLocation)
        #expect(host.panel?.input?.caret == host.composer.markedCursor, sourceLocation: sourceLocation)
    }
}

extension LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    @Test func theReportedSentenceShowsItsSpaceAndTheGearKeepsIt() async throws {
        try await withInterfaceLanguage("en") {
            let host = Self.host()
            host.type("@please check ")
            try #require(host.composer.draft == "@please check", "\(host.composer.draft)")
            Self.expectAdded(" this", typing: "this", in: host)
            host.send(.openSettings)
            #expect(host.document == "@please check this", "\(host.document)")
        }
    }

    @Test(arguments: ["@please check", "@room 5", "@5", "@你好check"])
    func afterAnEnglishWordOrADigitTheLineShowsOneSpace(_ draft: String) async throws {
        try await withInterfaceLanguage("en") { Self.expectAdded(" this", typing: "this", in: try Self.request(draft)) }
    }

    @Test(arguments: ["please check", "room 5"])
    func aCommandsDraftShowsTheSpace(_ text: String) async throws {
        try await withInterfaceLanguage("en") { Self.expectAdded(" this", typing: "this", in: try Self.question(text)) }
    }

    @Test func aTranslateModeDraftShowsTheSpace() async throws {
        try await withInterfaceLanguage("en") { Self.expectAdded(" this", typing: "this", in: try Self.translating()) }
    }

    @Test func theLineUnderAnAnswerShowsTheSpaceWithItsCaret() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.followUp()
            host.type("this")
            #expect(host.composer.refineLineShown.text == "this" && host.composer.refineLineShown.caret == 4)
            host.press(FakeHost.space)
            host.type("now")
            let shown = host.composer.refineLineShown
            #expect(shown.text == "this now" && shown.caret == "this now".count, "\(shown)")
            host.press(FakeHost.space)
            #expect(host.composer.refineLine == "this now", "\(host.composer.refineLine ?? "-")")
        }
    }

    @Test func theRowsReadTheEnglishWordWithItsSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check")
            host.type("this")
            #expect(host.composer.oneAt?.text == "please check this", "\(host.composer.oneAt?.text ?? "-")")
            #expect(host.panel?.rows.contains { ($0.text + $0.comment).contains("checkthis") } == false, "\(host.panel?.rows ?? [])")
        }
    }

    @Test(arguments: AsTyped.allCases, ["@please check", "@room number 5"])
    func theLettersGoInAsTypedWithTheirSpace(_ way: AsTyped, _ draft: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request(draft)
            host.type("this")
            way.put(in: host)
            #expect(host.document == draft + " this", "\(host.document)")
            #expect(!host.composer.isComposing && host.composer.draft.isEmpty)
        }
    }

    @Test func theTextAsTypedAndItsCommitHaveTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check")
            host.type("this")
            #expect(host.composer.textAsTyped == "@please check this", "\(host.composer.textAsTyped)")
            #expect(commits(host.composer.commitAsTyped()) == ["@please check this"])
        }
    }

    @Test func shiftInTheMiddleOfAWordKeepsTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            for (host, draft) in [(try Self.request("@please check"), "@please check this"),
                                  (try Self.question("please check"), "@question please check this"),
                                  (try Self.translating(), "please check this")] {
                host.type("this")
                Self.tapShift(host)
                #expect(host.composer.inputLanguage == .english && host.composer.draft == draft, "\(host.composer.draft)")
            }
            let host = try Self.followUp()
            host.type("this now")
            Self.tapShift(host)
            #expect(host.composer.refineLine == "this now", "\(host.composer.refineLine ?? "-")")
        }
    }

    @Test func aTranslateModeDraftGoesInWithTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.translating()
            host.type("this")
            host.press(Self.shiftReturn)
            #expect(host.document == "please check this", "\(host.document)")
            let ended = try Self.translating()
            ended.type("this")
            #expect(commits(ended.composer.setTranslateMode(nil)) == ["please check this"])
        }
    }

    @Test func theQuestionAskedHasTheSpaceOnce() async throws {
        try await withInterfaceLanguage("en") {
            for keys in [[FakeHost.enter, FakeHost.enter], [SelectionReadRig.commandReturn]] {
                let host = try Self.question("please check")
                host.type("this")
                keys.forEach { host.press($0) }
                #expect(host.settle { host.composer.chatRounds.first?.answer == "OK" }, "\(host.composer.draft)")
                #expect(host.composer.chatRounds.first?.question == "please check this", "\(host.composer.chatRounds)")
            }
        }
    }
}

extension LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    @Test(arguments: ["@你好", "@please check ", "@please check，", "@(", "@你好 "])
    func nothingIsAddedAfterAnythingElse(_ draft: String) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request(draft)
            Self.expectAdded("this", typing: "this", in: host)
            #expect(host.composer.textAsTyped == draft + "this", "\(host.composer.textAsTyped)")
            host.press(FakeHost.escape)
            #expect(host.document == draft + "this", "\(host.document)")
        }
    }

    @Test func nothingIsAddedAtTheStartOfADraft() async throws {
        try await withInterfaceLanguage("en") {
            let first = try Self.request("@")
            first.type("this")
            #expect(first.composer.markedText.dropFirst() == "this" && first.composer.textAsTyped == "@this", "\(first.composer.markedText)")
            Self.expectAdded("this", typing: "this", in: try Self.question(""))
            let host = try Self.request("@please")
            "please".forEach { _ in host.press(CaretLine.left) }
            Self.expectAdded("this", typing: "this", in: host)
        }
    }

    @Test func chineseThatGoesInHasNoSpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check")
            Self.expectAdded(" nihao", typing: "nihao", in: host)
            #expect(host.composer.oneAt?.text == "please check你好", "\(host.composer.oneAt?.text ?? "-")")
            host.press(FakeHost.space)
            #expect(host.composer.draft == "@please check你好", "\(host.composer.draft)")
        }
    }

    @Test func pinyinWithAPartPickedAlreadyIsShownWithoutASpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check", KeepsPicksEngine())
            Self.expectAdded(" nihao", typing: "nihao", in: host)
            host.press(Self.two)
            #expect(host.composer.engineState.preedit == "你hao")
            #expect(host.composer.markedText.hasSuffix("please check你hao"), "\(host.composer.markedText)")
            #expect(host.composer.oneAt?.text == "please check你好", "\(host.composer.oneAt?.text ?? "-")")
            host.press(FakeHost.space)
            #expect(host.composer.draft == "@please check你好", "\(host.composer.draft)")
        }
    }

    @Test(arguments: AsTyped.allCases)
    func pinyinWithAPartPickedAlreadyGoesInWithASpace(_ way: AsTyped) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check", KeepsPicksEngine())
            host.type("nihao")
            host.press(Self.two)
            try #require(host.composer.engineState.preedit == "你hao")
            #expect(host.composer.textAsTyped == "@please check nihao", "\(host.composer.textAsTyped)")
            way.put(in: host)
            #expect(host.document == "@please check nihao", "\(host.document)")
        }
    }

    @Test(arguments: PinyinScheme.allCases.filter { $0 != .full })
    func anotherSchemeAddsNoSpace(_ scheme: PinyinScheme) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.request("@please check", KeepsPicksEngine(), scheme: scheme)
            try #require(host.composer.pinyinScheme == scheme)
            Self.expectAdded("this", typing: "this", in: host)
            #expect(host.composer.textAsTyped == "@please checkthis", "\(host.composer.textAsTyped)")
            host.press(FakeHost.escape)
            #expect(host.document == "@please checkthis", "\(host.document)")
        }
    }

    @Test(arguments: [FakeHost.space, one])
    func aWordPickedAfterItWasShownWithASpaceHasExactlyOne(_ pick: KeyEvent) async throws {
        try await withInterfaceLanguage("en") {
            for (host, draft) in [(try Self.request("@please check"), "@please check this"),
                                  (try Self.question("please check"), "@question please check this"),
                                  (try Self.translating(), "please check this")] {
                host.type("this")
                host.press(pick)
                #expect(host.composer.draft == draft, "\(host.composer.draft)")
            }
        }
    }
}

extension LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    private static func plainField(typing letters: String = "this") throws -> FakeHost {
        let host = host()
        host.type("check ")
        try #require(host.document == "check" && !host.composer.isComposing, "\(host.document)")
        expectAdded(letters, typing: letters, in: host)
        return host
    }

    @Test func lettersTypedStraightIntoAFieldStayAsTyped() async throws {
        try await withInterfaceLanguage("en") {
            let returned = try Self.plainField()
            #expect(returned.composer.textAsTyped == "this")
            returned.press(FakeHost.enter)
            #expect(returned.document == "checkthis", "\(returned.document)")
            let switched = try Self.plainField()
            Self.tapShift(switched)
            #expect(switched.document == "checkthis", "\(switched.document)")
        }
    }

    @Test(arguments: [SessionEvent.blur, .commit])
    func leavingAFieldWithNoRequestAddsNoSpaceToItsLetters(_ event: SessionEvent) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.plainField()
            host.send(event)
            #expect(["check", "checkthis"].contains(host.document), "\(host.document)")
        }
    }

    @Test func aPasswordFieldThatTakesOverGetsTheLettersWithoutASpace() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.plainField()
            host.secure = true
            host.press(KeyEvent(keyCode: 0, characters: "x"))
            #expect(host.document == "checkthis", "\(host.document)")
            #expect(commits(try Self.plainField().composer.passwordFieldTakesOver()) == ["this"])
        }
    }

    @Test func theFirstWordOfATranslateModeDraftGetsNoSpaceFromTheField() async throws {
        try await withInterfaceLanguage("en") {
            let host = Self.host()
            host.type("check ")
            _ = host.session.apply(host.composer.setTranslateMode(TranslateMode.Session(target: .english)))
            Self.expectAdded("this", typing: "this", in: host)
            #expect(host.composer.textAsTyped == "this", "\(host.composer.textAsTyped)")
        }
    }
}

extension LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    static let letters = ZheshiEngine.word.count

    private static func pinyinAfterAWord() throws -> (host: FakeHost, engine: ZheshiEngine, before: String) {
        let engine = ZheshiEngine()
        let host = try question("please check", engine)
        let before = host.composer.markedText
        host.type(ZheshiEngine.word)
        try #require(engine.rawInput == ZheshiEngine.word && host.composer.hasPinyinCaret)
        expectCaret(after: letters, host, engine, before)
        return (host, engine, before)
    }

    private static func expectCaret(after letters: Int, _ host: FakeHost, _ engine: ZheshiEngine, _ before: String,
                                    sourceLocation: SourceLocation = #_sourceLocation) {
        let pinyin = CaretLine.line(ZheshiEngine.syllables, caretAfter: letters)
        let wanted = CaretLine.drawn(before + " " + pinyin.text, before.count + 1 + pinyin.caret)
        #expect(engine.lettersBeforeCaret == letters, sourceLocation: sourceLocation)
        #expect(CaretLine.drawn(host.composer.markedText, host.composer.markedCursor) == wanted, sourceLocation: sourceLocation)
        #expect(CaretLine.drawn(host.panel?.input?.text, host.panel?.input?.caret) == wanted, sourceLocation: sourceLocation)
    }

    @Test func theArrowsDrawTheCaretInsideThePinyinAfterTheSpace() async throws {
        try await withInterfaceLanguage("en") {
            let (host, engine, before) = try Self.pinyinAfterAWord()
            for letters in [15, 12, 8, 6, 3, 0] {
                host.press(CaretLine.left)
                Self.expectCaret(after: letters, host, engine, before)
            }
            for letters in 1...Self.letters {
                host.press(CaretLine.right)
                Self.expectCaret(after: letters, host, engine, before)
            }
        }
    }

    @Test func aClickHitsTheLetterItPointsAtWithTheSpaceInTheLine() async throws {
        try await withInterfaceLanguage("en") {
            let (host, engine, before) = try Self.pinyinAfterAWord()
            for letters in [9, 3, 11, 1, 16, 0, 12, 18] {
                host.send(.placeCaret(host.composer.markedText.count))
                Self.expectCaret(after: Self.letters, host, engine, before)
                let whole = Array(host.composer.markedText.dropFirst(before.count + 1))
                let index = (0...whole.count).first { whole.prefix($0).filter { $0 != " " }.count == letters } ?? 0
                host.send(.placeCaret(before.count + 1 + index))
                Self.expectCaret(after: letters, host, engine, before)
            }
            host.send(.placeCaret(before.count))
            Self.expectCaret(after: 0, host, engine, before)
        }
    }
}

extension LettersBeingTypedKeepTheirSpaceAcceptanceTests {
    private static func beforeNow(_ draft: String) throws -> FakeHost {
        let host = try request(draft + " now")
        for _ in 0..<" now".count { host.press(CaretLine.left) }
        return host
    }

    @Test(arguments: AsTyped.allCases)
    func aWordTypedInTheMiddleGetsItsSpaceBeforeItOnly(_ way: AsTyped) async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.beforeNow("@please check")
            Self.expectAdded(" this", typing: "this", in: host)
            #expect(host.composer.markedText.hasSuffix("please check this now"), "\(host.composer.markedText)")
            #expect(host.composer.oneAt?.text == "please check this now", "\(host.composer.oneAt?.text ?? "-")")
            #expect(host.composer.textAsTyped == "@please check this now", "\(host.composer.textAsTyped)")
            way.put(in: host)
            #expect(host.document == "@please check this now", "\(host.document)")
        }
    }

    @Test func inTheMiddleOnlyTheTextBeforeTheCaretCounts() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.beforeNow("@你好")
            Self.expectAdded("this", typing: "this", in: host)
            host.press(FakeHost.escape)
            #expect(host.document == "@你好this now", "\(host.document)")
        }
    }

    @Test func shiftOnAWordInTheMiddleKeepsTheSpaceAndTheRest() async throws {
        try await withInterfaceLanguage("en") {
            let host = try Self.beforeNow("@please check")
            host.type("this")
            Self.tapShift(host)
            #expect(host.composer.draft == "@please check this now", "\(host.composer.draft)")
        }
    }
}
