import AllInOneIMETestSupport
import Testing
@testable import AllInOneIMECore

struct WordBeingCorrectedAcceptanceTests {
    typealias Letters = LettersBeingTypedKeepTheirSpaceAcceptanceTests
    typealias Line = RequestSpacesAcceptanceTests.Line

    static let backspace = KeyEvent(keyCode: VirtualKey.delete, characters: "\u{7F}")
    static let forwardDelete = EnglishModeWordsTests.forwardDelete
    static let left = PinyinCaretDisplayAcceptanceTests.left

    struct Correction: Sendable, CustomTestStringConvertible {
        var text = "please check"
        var lefts = 0, backspaces = 0, forwardDeletes = 0
        let typed: String
        let wanted: String

        var testDescription: String { "\(text), ← \(lefts), ⌫ \(backspaces), ⌦ \(forwardDeletes), \(typed)" }
    }

    static let corrections = [
        Correction(backspaces: 1, typed: "k", wanted: "please check"),
        Correction(backspaces: 2, typed: "ck", wanted: "please check"),
        Correction(lefts: 2, typed: "de", wanted: "please chedeck"),
        Correction(text: "please chexk", lefts: 1, backspaces: 1, typed: "c", wanted: "please check"),
    ]
    static let forwardCorrection = Correction(text: "please chekx", lefts: 1, forwardDeletes: 1, typed: "s", wanted: "please cheks")
    static let notJoined = [
        Correction(text: "please check ", backspaces: 1, typed: "this", wanted: "please check this"),
        Correction(text: "please check你", backspaces: 1, typed: "this", wanted: "please check this"),
        Correction(text: "please check，", backspaces: 1, typed: "this", wanted: "please check this"),
        Correction(text: "please check now", lefts: 4, typed: "this", wanted: "please check this now"),
        Correction(text: "please 你好", typed: "this", wanted: "please 你好this"),
        Correction(text: "please 你好", backspaces: 1, typed: "this", wanted: "please 你this"),
    ]

    struct Typing {
        let line: Line
        let host: FakeHost
        let head: String

        init(_ line: Line, _ correction: Correction) throws {
            (self.line, host) = (line, try line.open(correction.text))
            let shown = Self.shown(line, host)
            try #require(shown.hasSuffix(correction.text), "\(shown)")
            head = String(shown.dropLast(correction.text.count))
            for _ in 0..<correction.lefts { host.press(WordBeingCorrectedAcceptanceTests.left) }
            for _ in 0..<correction.backspaces { host.press(WordBeingCorrectedAcceptanceTests.backspace) }
            for _ in 0..<correction.forwardDeletes { host.press(WordBeingCorrectedAcceptanceTests.forwardDelete) }
        }

        static func shown(_ line: Line, _ host: FakeHost) -> String {
            line == .followUp ? host.composer.refineLineShown.text : host.composer.markedText
        }

        var text: String { line.text(host) }

        func type(_ letters: String) throws {
            host.type(letters)
            try #require(host.composer.engineState.isComposing)
        }

        func expectShown(_ wanted: String, sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(Self.shown(line, host) == head + wanted, "\(line)", sourceLocation: sourceLocation)
            #expect(host.panel?.input?.text == head + wanted, "\(line)", sourceLocation: sourceLocation)
        }

        func questionAsked(_ key: KeyEvent) -> String? {
            let asked = host.composer.chatRounds.count
            host.press(key)
            return host.settle { host.composer.chatRounds.count > asked && host.composer.chatRounds.last?.answer == "OK" }
                ? host.composer.chatRounds.last?.question : nil
        }
    }
}

extension WordBeingCorrectedAcceptanceTests {
    @Test(arguments: Line.allCases, corrections + notJoined)
    func theLineShowsTheWordAsItWillBe(_ line: Line, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, correction)
            try typing.type(correction.typed)
            typing.expectShown(correction.wanted)
        }
    }

    @Test(arguments: Line.allCases, corrections + notJoined)
    func aTapOfShiftPutsItInAsShown(_ line: Line, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, correction)
            try typing.type(correction.typed)
            Letters.tapShift(typing.host)
            #expect(typing.text == correction.wanted, "\(line)")
        }
    }

    @Test(arguments: Line.allCases, corrections + notJoined)
    func spaceThatTakesTheEnglishWordPutsItInAsShown(_ line: Line, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, correction)
            try typing.type(correction.typed)
            typing.host.press(FakeHost.space)
            #expect(typing.text == correction.wanted, "\(line)")
        }
    }

    @Test(arguments: Letters.AsTyped.allCases, corrections + notJoined)
    func theSentenceGoesInAsShown(_ way: Letters.AsTyped, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.sentence, correction)
            try typing.type(correction.typed)
            way.put(in: typing.host)
            #expect(typing.host.document == "@" + correction.wanted, "\(typing.host.document)")
        }
    }

    @Test(arguments: [Line.question, .followUp], corrections + notJoined)
    func returnAsksTheQuestionAsShown(_ line: Line, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, correction)
            try typing.type(correction.typed)
            typing.host.press(FakeHost.enter)
            try #require(!typing.host.composer.engineState.isComposing && typing.text == correction.wanted, "\(line): \(typing.text)")
            #expect(typing.questionAsked(FakeHost.enter) == correction.wanted, "\(line)")
        }
    }

    @Test(arguments: corrections + notJoined)
    func commandReturnAsksTheQuestionAsShown(_ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.question, correction)
            try typing.type(correction.typed)
            #expect(typing.questionAsked(SelectionReadRig.commandReturn) == correction.wanted)
        }
    }

    @Test(arguments: corrections + notJoined)
    func shiftReturnInACommandsTextPutsItInAsShown(_ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.question, correction)
            try typing.type(correction.typed)
            typing.host.press(Letters.shiftReturn)
            let after = typing.host.composer.draft + typing.host.document
            #expect(after.contains(correction.wanted), "\(after)")
        }
    }

    @Test(arguments: Line.allCases)
    func forwardDeleteAtTheEndOfAWordCountsAsBackspaceDoes(_ line: Line) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, Self.forwardCorrection)
            try typing.type(Self.forwardCorrection.typed)
            typing.expectShown(Self.forwardCorrection.wanted)
            typing.host.press(FakeHost.space)
            #expect(typing.text == Self.forwardCorrection.wanted, "\(line)")
        }
    }

    @Test(arguments: Line.allCases, corrections.prefix(2))
    func theWordAfterTheCorrectedOneHasItsSpace(_ line: Line, _ correction: Correction) async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(line, correction)
            try typing.type(correction.typed)
            typing.host.press(FakeHost.space)
            try typing.type("this")
            typing.expectShown("please check this")
            typing.host.press(FakeHost.space)
            #expect(typing.text == "please check this", "\(line)")
        }
    }
}

extension WordBeingCorrectedAcceptanceTests {
    @Test func aClickInsideAWordUnderAnAnswerAddsNoSpace() async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.followUp, Correction(typed: "de", wanted: ""))
            typing.host.send(.placeCaret("please che".count))
            try #require(typing.host.composer.refineCaret == "please che".count)
            try typing.type("de")
            typing.expectShown("please chedeck")
            typing.host.press(FakeHost.space)
            #expect(typing.text == "please chedeck")
        }
    }

    @Test func aClickBackToTheEndOfAWordUnderAnAnswerGivesTheNewWordItsSpace() async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.followUp, Correction(typed: "this", wanted: ""))
            for place in ["please che".count, "please check".count] { typing.host.send(.placeCaret(place)) }
            try typing.type("this")
            typing.expectShown("please check this")
            typing.host.press(FakeHost.space)
            #expect(typing.text == "please check this")
        }
    }

    @Test func returnThatTakesTheEnglishWordInASentenceAddsNoSpace() async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.sentence, Self.corrections[0])
            try typing.type("k")
            typing.host.press(FakeHost.enter)
            let after = typing.host.composer.draft + "|" + typing.host.document
            #expect(after.contains("please check") && !after.contains("chec k"), "\(after)")
        }
    }

    @Test func theGearInACommandsTextNeverPutsASpaceInTheWord() async throws {
        try await withInterfaceLanguage("en") {
            let typing = try Typing(.question, Self.corrections[0])
            try typing.type("k")
            typing.host.send(.openSettings)
            let after = typing.host.composer.draft + "|" + typing.host.document
            #expect(!after.contains("chec k"), "\(after)")
        }
    }
}
