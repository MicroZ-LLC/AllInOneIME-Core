import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct DigitMemoryPanelAcceptanceTests {
    typealias Rig = DigitMemoryRig

    static let left = Rig.arrow(VirtualKey.left), end = Rig.arrow(VirtualKey.end)

    enum Text: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case afterTheMagicKey = "@"
        case afterACommand = "@note "

        var testDescription: String { rawValue }

        func open(_ rig: Rig) throws {
            rig.type("@")
            if self == .afterACommand {
                rig.type("note")
                rig.press(FakeHost.tab)
            }
            try #require(rig.host.composer.draft == rawValue && !rig.engine.isComposing, "the premise: \(rig.host.composer.draft)")
        }
    }

    static func expect(_ rig: Rig, _ before: String, _ after: String, _ step: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let composer = rig.host.composer
        #expect(composer.draft == before + after && composer.beforeCursor == before,
                "\(step): \(composer.beforeCursor)|\(composer.draft.dropFirst(composer.beforeCursor.count))", sourceLocation: sourceLocation)
        #expect(!rig.engine.isComposing && !composer.engineState.isComposing, "\(step): \(rig.engine.rawInput) is left composing",
                sourceLocation: sourceLocation)
        #expect(rig.host.panel?.candidates == nil, "\(step): a line of candidates", sourceLocation: sourceLocation)
        #expect(rig.host.document.isEmpty, "\(step): in the field: \(rig.host.document)", sourceLocation: sourceLocation)
    }

    @Test(arguments: Text.allCases, [Rig.Field.readable, .unreadable])
    func theCaretMovedBehindAChineseWordEachMarkIsTheChineseOne(_ text: Text, _ field: Rig.Field) throws {
        for mark in Rig.marks {
            let rig = Rig(field)
            try text.open(rig)
            rig.type("nihao 5")
            Self.expect(rig, text.rawValue + "你好5", "", "你好5")
            try #require(rig.engine.remembersDigit, "the premise: the engine saw the digit go through")
            rig.press(Self.left)
            Self.expect(rig, text.rawValue + "你好", "5", "你好5 ←")
            rig.type(mark.typed)
            Self.expect(rig, text.rawValue + "你好" + mark.chinese, "5", "你好5 ← \(mark.typed)")
            rig.type("hao ")
            Self.expect(rig, text.rawValue + "你好" + mark.chinese + "好", "5", "你好5 ← \(mark.typed) hao")
        }
    }

    @Test(arguments: Text.allCases, Rig.marks.map(\.typed))
    func theDigitTakenBackTheMarkBehindTheWordIsTheChineseOne(_ text: Text, _ mark: String) throws {
        let chinese = try #require(Rig.marks.first { $0.typed == mark }?.chinese)
        let rig = Rig(.readable)
        try text.open(rig)
        rig.type("nihao 5")
        rig.press(backspaceKey)
        Self.expect(rig, text.rawValue + "你好", "", "你好5 ⌫")
        rig.type(mark)
        Self.expect(rig, text.rawValue + "你好" + chinese, "", "你好5 ⌫ \(mark)")
    }

    @Test(arguments: Text.allCases, Rig.marks.map(\.typed))
    func directlyBehindTheDigitTheEngineStillWaitsForWhatComesNext(_ text: Text, _ mark: String) throws {
        for moved in [false, true] {
            let rig = Rig(.readable)
            try text.open(rig)
            rig.type("nihao 5")
            if moved {
                rig.press(Self.left)
                rig.press(Self.end)
            }
            rig.type(mark)
            #expect(rig.engine.rawInput == mark && rig.engine.isComposing && rig.engine.askedWhileComposing.isEmpty,
                    "5\(mark), moved \(moved): the engine has \(rig.engine.rawInput), asked to forget \(rig.engine.askedWhileComposing.count) times")
            rig.type("1")
            Self.expect(rig, text.rawValue + "你好5\(mark)1", "", "5\(mark)1, moved \(moved)")
        }
    }

    @Test(arguments: Text.allCases, DigitMemoryAcceptanceTests.numbers)
    func aNumberComesOutAsTyped(_ text: Text, _ number: String) throws {
        let rig = Rig(.readable)
        try text.open(rig)
        rig.type("jintian " + number)
        Self.expect(rig, text.rawValue + "今天" + number, "", number)
        #expect(rig.engine.askedWhileComposing.isEmpty)
    }

    @Test(arguments: Text.allCases)
    func theEngineIsAskedToForgetOnlyAtAMarkKeyAndNeverWhileComposing(_ text: Text) throws {
        let rig = Rig(.readable)
        try text.open(rig)
        rig.type("nihao 5")
        for key in [Self.left, Rig.arrow(VirtualKey.right), Rig.arrow(VirtualKey.home), Self.end, Self.left, Self.left] { rig.press(key) }
        rig.press(backspaceKey)
        rig.type("hao ")
        #expect(rig.engine.askedWhileComposing.isEmpty, "asked with no mark typed, at \(rig.askedAt)")
        for mark in Rig.marks {
            rig.type("5")
            rig.press(Self.left)
            rig.type("\(mark.typed)nihao\(mark.typed)hao \(mark.typed)")
        }
        #expect(!rig.askedAt.isEmpty && Set(rig.askedAt).isSubset(of: DigitMemoryEngine.separators.map(String.init)), "asked at \(rig.askedAt)")
        #expect(rig.askedAt.count == rig.engine.askedWhileComposing.count, "asked while no key was handled")
        #expect(!rig.engine.askedWhileComposing.contains(true), "asked while something was being composed, at \(rig.askedAt)")
    }

    static func type(_ text: String, in composer: Composer) {
        for character in text { _ = composer.handleKeyDown(Rig.key(character)) }
    }

    static func chat(_ engine: DigitMemoryEngine) throws -> Composer {
        let composer = Composer(engine: engine, actionKey: .enter)
        composer.setInputMode(.english)
        composer.remembersQuestions = false
        type("@question", in: composer)
        _ = composer.handleKeyDown(FakeHost.tab)
        type("hi", in: composer)
        let id = composer.handleKeyDown(enterKey).effects.compactMap { effect -> Int? in
            if case let .startCommand(_, _, id) = effect { return id }
            return nil
        }.first
        _ = composer.receive(ConversionResult(versions: [CandidateLine("Hello.")]), isFinal: true, id: try #require(id))
        try #require(composer.isQuestionChat && composer.phase == .choosing, "the premise: an answer to go on from")
        composer.setInputMode(.chinese)
        return composer
    }

    @Test(arguments: Rig.marks.map(\.typed))
    func inTheLineUnderAnAnswerTheMarkFollowsTheTextBeforeTheCaretToo(_ mark: String) throws {
        let chinese = try #require(Rig.marks.first { $0.typed == mark }?.chinese)
        for (key, name, rest) in [(Self.left, "←", "5"), (backspaceKey, "⌫", "")] {
            let engine = DigitMemoryEngine(), composer = try Self.chat(engine)
            Self.type("nihao 5", in: composer)
            try #require(composer.refineText == "你好5" && engine.remembersDigit, "the premise: \(composer.refineText)")
            _ = composer.handleKeyDown(key)
            try #require(composer.refineText == "你好" + rest && composer.refineCaret == 2, "the premise: \(composer.refineText)")
            Self.type(mark, in: composer)
            #expect(composer.refineText == "你好" + chinese + rest && !engine.isComposing,
                    "你好5 \(name) \(mark): \(composer.refineText), the engine holds \(engine.rawInput)")
        }
    }

    @Test(arguments: DigitMemoryAcceptanceTests.numbers)
    func inTheLineUnderAnAnswerANumberComesOutAsTyped(_ number: String) throws {
        let engine = DigitMemoryEngine(), composer = try Self.chat(engine)
        Self.type("jintian " + number, in: composer)
        #expect(composer.refineText == "今天" + number && !engine.isComposing, "\(composer.refineText), the engine holds \(engine.rawInput)")
    }

    @Test func inTheLineUnderAnAnswerTheEngineIsAskedToForgetOnlyAtAMarkKeyAndNeverWhileComposing() throws {
        let engine = DigitMemoryEngine(), composer = try Self.chat(engine)
        var askedAt: [String] = []
        func press(_ key: KeyEvent) {
            let asked = engine.askedWhileComposing.count
            _ = composer.handleKeyDown(key)
            askedAt += Array(repeating: key.characters, count: engine.askedWhileComposing.count - asked)
        }
        func type(_ text: String) { for character in text { press(Rig.key(character)) } }
        type("nihao 5")
        for key in [Self.left, Rig.arrow(VirtualKey.right), Self.left, Self.left] { press(key) }
        press(backspaceKey)
        type("hao ")
        try #require(composer.refineText == "好好5" && composer.refineCaret == 1, "the premise: \(composer.refineText)")
        #expect(askedAt.isEmpty, "asked with no mark typed, at \(askedAt)")
        for mark in Rig.marks {
            type("5")
            press(Self.left)
            type("\(mark.typed)nihao\(mark.typed)hao \(mark.typed)")
        }
        #expect(!askedAt.isEmpty && Set(askedAt).isSubset(of: DigitMemoryEngine.separators.map(String.init)), "asked at \(askedAt)")
        #expect(!engine.askedWhileComposing.contains(true), "asked while something was being composed, at \(askedAt)")
    }
}
