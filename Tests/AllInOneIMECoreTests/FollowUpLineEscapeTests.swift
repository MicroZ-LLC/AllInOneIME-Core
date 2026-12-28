import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(MacTerms())
struct FollowUpLineEscapeTests {
    private let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    private let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    private let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    private let selectAll = KeyEvent(keyCode: 0x00, characters: "a", charactersIgnoringModifiers: "a", modifiers: .command)

    private func type(_ text: String, _ composer: Composer) {
        for character in text { _ = composer.handleKeyDown(character == " " ? spaceKey : k(String(character))) }
    }

    private func footer(_ composer: Composer, _ language: String = "en") -> String {
        PanelPresenter(config: .default, language: language, terms: .mac).model(for: composer).footer
    }

    private func result(_ text: String) -> ConversionResult {
        ConversionResult(versions: [CandidateLine(text, isComplete: true)])
    }

    private func askQuestion(_ composer: Composer) {
        composer.setInputMode(.english)
        _ = composer.handleKeyDown(at)
        type("question", composer)
        _ = composer.handleKeyDown(tab)
    }

    private func live(engine: FakeEngine = FakeEngine()) -> Composer {
        let composer = Composer(engine: engine, actionKey: .enter)
        askQuestion(composer)
        type("what is rust", composer)
        _ = composer.handleKeyDown(enterKey)
        _ = composer.receive(result("A language."), isFinal: true, id: 1)
        return composer
    }

    private func saved(engine: FakeEngine = FakeEngine()) -> Composer {
        let composer = Composer(engine: engine, actionKey: .enter)
        var history = QuestionHistory()
        history.record(QuestionHistory.Entry(question: "what is rust", answer: "A language.", date: Date(timeIntervalSince1970: 1)))
        composer.questionHistory = history
        askQuestion(composer)
        _ = composer.handleKeyDown(k("1"))
        return composer
    }

    private func conversation(saved isSaved: Bool, engine: FakeEngine = FakeEngine()) throws -> Composer {
        let composer = isSaved ? saved(engine: engine) : live(engine: engine)
        try #require(composer.isQuestionChat && composer.phase == .choosing && composer.showsSavedAnswer == isSaved)
        return composer
    }

    private func askNext(_ composer: Composer) throws -> Int {
        type("why", composer)
        let effects = composer.handleKeyDown(enterKey).effects
        return try #require(effects.lazy.compactMap { if case let .startRefine(_, id) = $0 { id } else { nil } }.first)
    }

    private func expectOnlyTheLineCleared(_ composer: Composer, engine: FakeEngine,
                                          sourceLocation: SourceLocation = #_sourceLocation) {
        let rounds = composer.chatRounds, phase = composer.phase, savedAnswer = composer.showsSavedAnswer
        let history = composer.questionHistory
        let response = composer.handleKeyDown(escKey)
        #expect(response.handled, sourceLocation: sourceLocation)
        #expect(composer.isQuestionChat && composer.phase == phase && composer.showsSavedAnswer == savedAnswer,
                "the conversation stays: \(composer.phase)", sourceLocation: sourceLocation)
        #expect(composer.chatRounds == rounds, sourceLocation: sourceLocation)
        #expect(composer.refineText.isEmpty && composer.refineLine == nil && engine.input.isEmpty,
                "the line: \(composer.refineText), pinyin: \(engine.input)", sourceLocation: sourceLocation)
        #expect(composer.questionHistory == history && commits(response).isEmpty, sourceLocation: sourceLocation)
        let unwanted = response.effects.filter { effect in
            switch effect {
            case .rememberQuestion, .hidePanel, .cancelConversion, .startRefine: true
            default: false
            }
        }
        #expect(unwanted.isEmpty, "\(unwanted)", sourceLocation: sourceLocation)
    }

    private func expectLeft(_ composer: Composer, saved isSaved: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
        let response = composer.handleKeyDown(escKey)
        #expect(response.handled && commits(response).isEmpty, sourceLocation: sourceLocation)
        #expect(!composer.isQuestionChat, sourceLocation: sourceLocation)
        if isSaved {
            #expect(composer.phase == .drafting && composer.draft == "@question ", "\(composer.phase) \(composer.draft)",
                    sourceLocation: sourceLocation)
        } else {
            #expect(composer.phase == .idle && composer.draft.isEmpty && response.effects.contains(.hidePanel),
                    "\(composer.phase) \(composer.draft)", sourceLocation: sourceLocation)
        }
    }

    @Test(arguments: [false, true])
    func escapeClearsTheTypedLineThenLeaves(isSaved: Bool) throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: isSaved, engine: engine)
        type("and then", composer)
        expectOnlyTheLineCleared(composer, engine: engine)
        expectLeft(composer, saved: isSaved)
    }

    @Test(arguments: [false, true], ["", "ab"])
    func oneEscapeClearsTheTextAndThePinyin(isSaved: Bool, text: String) throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: isSaved, engine: engine)
        type(text, composer)
        composer.setInputMode(.chinese)
        type("nihao", composer)
        try #require(composer.refineIsComposing && engine.input == "nihao")
        expectOnlyTheLineCleared(composer, engine: engine)
        expectLeft(composer, saved: isSaved)
    }

    @Test(arguments: [false, true])
    func escapeWhileAnAnswerIsWrittenClearsTheNextQuestionAndTheAnswerGoesOn(composing: Bool) throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: false, engine: engine)
        let id = try askNext(composer)
        if composing { composer.setInputMode(.chinese) }
        type(composing ? "nihao" : "next", composer)
        try #require(composer.isQuestionChat && composer.refineLine != nil)
        expectOnlyTheLineCleared(composer, engine: engine)
        _ = composer.receive(result("Because."), isFinal: true, id: id)
        #expect(composer.phase == .choosing && composer.chatRounds.map(\.answer) == ["A language.", "Because."])
    }

    @Test func escapeInTheHandoffChoicesClearsTheTypedLineThenCloses() throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: false, engine: engine)
        type("more", composer)
        _ = composer.handleKeyDown(commandReturn)
        try #require(composer.showsHandoff && composer.refineText == "more")
        expectOnlyTheLineCleared(composer, engine: engine)
        #expect(composer.showsHandoff)
        expectLeft(composer, saved: false)
    }

    @Test(arguments: [false, true])
    func aSelectionInTheLineIsDeselectedBeforeTheLineIsCleared(isSaved: Bool) throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: isSaved, engine: engine)
        type("and then", composer)
        _ = composer.handleKeyDown(selectAll)
        try #require(composer.refineSelection == 0..<8)
        #expect(footer(composer).hasSuffix(" · Esc deselect"), "\(footer(composer))")
        _ = composer.handleKeyDown(escKey)
        #expect(composer.isQuestionChat && composer.refineSelection == nil && composer.refineText == "and then")
        #expect(footer(composer).hasSuffix(" · Esc clear"), "\(footer(composer))")
        expectOnlyTheLineCleared(composer, engine: engine)
        expectLeft(composer, saved: isSaved)
    }

    @Test(arguments: [false, true])
    func aHighlightedPickIsUnhighlightedBeforeTheLineIsCleared(isSaved: Bool) throws {
        let engine = FakeEngine()
        let composer = try conversation(saved: isSaved, engine: engine)
        type("and then", composer)
        _ = composer.handleKeyDown(upKey)
        try #require(composer.chatHighlight != nil)
        #expect(footer(composer).hasSuffix(" · Esc deselect"), "\(footer(composer))")
        #expect(footer(composer, "zh-Hans").hasSuffix(" · Esc 取消选中"), "\(footer(composer, "zh-Hans"))")
        _ = composer.handleKeyDown(escKey)
        #expect(composer.isQuestionChat && composer.chatHighlight == nil && composer.refineText == "and then")
        expectOnlyTheLineCleared(composer, engine: engine)
        expectLeft(composer, saved: isSaved)
    }

    @Test func theLiveFooterSaysWhatEscapeWillDo() throws {
        let composer = try conversation(saved: false)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · 1 pick · Esc close")
        #expect(footer(composer, "zh-Hans") == "⏎ 追问 · ⇧⏎ 上屏 · 1 选 · Esc 关闭")
        _ = composer.handleKeyDown(upKey)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · 1 pick · Esc deselect")
        #expect(footer(composer, "zh-Hans") == "⏎ 追问 · ⇧⏎ 上屏 · 1 选 · Esc 取消选中")
        _ = composer.handleKeyDown(escKey)
        type("and", composer)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · 1 pick · Esc clear")
        #expect(footer(composer, "zh-Hans") == "⏎ 追问 · ⇧⏎ 上屏 · 1 选 · Esc 清除")
    }

    @Test func theSavedFooterSaysWhatEscapeWillDo() throws {
        let composer = try conversation(saved: true)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · ⌘R re-ask · ⌘C copy · Esc back")
        _ = composer.handleKeyDown(upKey)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · ⌘R re-ask · ⌘C copy · Esc deselect")
        _ = composer.handleKeyDown(escKey)
        type("and", composer)
        #expect(footer(composer) == "⏎ ask · ⇧⏎ insert · 1 pick · ⌘C copy · Esc clear")
        #expect(footer(composer, "zh-Hans").hasSuffix(" · Esc 清除"), "\(footer(composer, "zh-Hans"))")
    }

    @Test(arguments: [false, true])
    func theComposingFooterSaysEscapeClears(isSaved: Bool) throws {
        let composer = try conversation(saved: isSaved)
        composer.setInputMode(.chinese)
        type("nihao", composer)
        let insert = isSaved ? "insert the answer" : "insert"
        #expect(footer(composer) == "Space picks · ⏎ letters as typed · ⇧⏎ \(insert) · Esc clear")
        #expect(footer(composer, "zh-Hans").hasSuffix(" · Esc 清除"), "\(footer(composer, "zh-Hans"))")
    }

    @Test func theAnsweringFooterSaysWhatEscapeWillDo() throws {
        let composer = try conversation(saved: false)
        _ = try askNext(composer)
        #expect(footer(composer) == "Answering… · type the next question meanwhile · Esc close")
        type("next", composer)
        #expect(footer(composer) == "Answering… · type the next question meanwhile · Esc clear")
        #expect(footer(composer, "zh-Hans").hasSuffix(" · Esc 清除"), "\(footer(composer, "zh-Hans"))")
    }

    @Test func theHandoffFooterSaysWhatEscapeWillDo() throws {
        let composer = try conversation(saved: false)
        _ = composer.handleKeyDown(commandReturn)
        try #require(composer.showsHandoff)
        #expect(footer(composer) == "⌥+number continue · ⇧⏎ insert · 1 pick · ⌘C copy · Esc close")
        type("and", composer)
        #expect(footer(composer) == "⌥+number continue, with what you typed · ⇧⏎ insert · 1 pick · ⌘C copy · Esc clear")
        #expect(footer(composer, "zh-Hans").hasSuffix(" · Esc 清除"), "\(footer(composer, "zh-Hans"))")
    }
}
