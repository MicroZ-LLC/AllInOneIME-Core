import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(MacTerms())
struct FollowUpPinyinTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let en = PanelPresenter(config: .default, language: "en")
    let zh = PanelPresenter(config: .default, language: "zh-Hans")

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func toChinese(_ c: Composer, at time: TimeInterval = 1) {
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: time)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: time + 0.1)
        #expect(c.inputLanguage == .chinese)
    }

    func started(_ effects: [Composer.Effect]) -> (Refinement, Int)? {
        effects.lazy.compactMap { if case let .startRefine(r, id) = $0 { return (r, id) } else { return nil } }.first
    }

    func answer(_ text: String) -> ConversionResult { ConversionResult(versions: [CandidateLine(text)]) }

    func conversation(horizontal: Bool = false, engine: FakeEngine = FakeEngine()) throws -> Composer {
        let c = Composer(engine: engine, actionKey: .enter)
        c.remembersQuestions = false
        c.horizontalCandidates = horizontal
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("what is rust", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(answer("A language."), isFinal: true, id: 1)
        type("who made it", c)
        let run = try #require(started(c.handleKeyDown(enterKey).effects))
        _ = c.receive(answer("Graydon Hoare."), isFinal: true, id: run.1)
        try #require(c.chatRounds.count == 2 && c.canRefine)
        toChinese(c)
        return c
    }

    func improved() throws -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("i", c)
        _ = c.handleKeyDown(tab)
        type("hello", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("```drafts\nHi.\n---\nHowdy.\n---\nHey.\n```")]), isFinal: true, id: 1)
        try #require(c.isAIChat && c.choices.count == 4, "\(c.choices.map(\.text))")
        toChinese(c)
        return c
    }

    @Test func returnPutsInTheLettersWithCapsLockOnToo() throws {
        let engine = FakeEngine(), c = try conversation(engine: engine)
        type("nihao", c)
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .capsLock))
        #expect(engine.keys.last?.keycode == RimeKey.returnKey && engine.keys.last?.mask == 0, "\(String(describing: engine.keys.last))")
        #expect(c.refineLine == "nihao" && !c.refineIsComposing, "\(c.refineLine ?? "-")")
    }

    @Test func theConversationStaysWithThePinyinOnALineOfItsOwn() throws {
        let c = try conversation()
        let shown = (en: en.model(for: c), zh: zh.model(for: c))
        type("nihao", c)
        try #require(c.refineIsComposing)
        for (presenter, shown) in [(en, shown.en), (zh, shown.zh)] {
            let model = presenter.model(for: c)
            #expect(model.transcript && !model.horizontal && model.rows == shown.rows && model.highlighted == nil)
            #expect(model.candidates == "1 你好   2 拟好" && model.status == .none && model.handoff == nil)
        }
        let before = shown.en
        let model = en.model(for: c)
        #expect(model.input == PanelModel.Input(text: "nihao", caret: 5) && model.chat?.title.hasSuffix(" · Round 2") == true)
        #expect(model.candidatesHint == PanelModel.Hint("Space", "picks a word"))
        #expect(model.footer == "Space picks · ⏎ letters as typed · ⇧⏎ insert · Esc clear")
        #expect(model.footerHints.hints == [PanelModel.Hint("⏎", "letters as typed"), PanelModel.Hint("⇧⏎", "insert")])
        #expect(zh.model(for: c).footerHints.hints == [PanelModel.Hint("⏎", "字母原样"), PanelModel.Hint("⇧⏎", "上屏")])
        _ = c.handleKeyDown(k("2"))
        #expect(c.refineText == "拟好" && !c.refineIsComposing && c.isLevelTwo)
        let picked = en.model(for: c)
        #expect(picked.rows == before.rows && picked.candidates == nil && picked.candidatesHint == nil)
        #expect(picked.footer == "⏎ ask · ⇧⏎ insert · 1–2 pick · Esc clear")
    }

    @Test func noConversationYetTheCandidatesAreTheRows() {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        toChinese(c)
        type("nihao", c)
        #expect(!c.isQuestionChat && !c.refineIsComposing && c.engineState.isComposing)
        let model = en.model(for: c)
        #expect(model.rows.map(\.text) == ["你好", "拟好"] && model.candidates == nil && model.candidatesHint == nil && !model.transcript)
    }

    @Test func shiftReturnWhileComposingInsertsTheAnswerSelectedAndDropsThePinyin() throws {
        let c = try conversation()
        type("nihao", c)
        _ = c.handleKeyDown(upKey)
        _ = c.handleKeyDown(upKey)
        #expect(c.refineIsComposing && c.refineLine == "nihao" && en.model(for: c).highlighted == 1)
        let effects = c.handleKeyDown(shiftEnterKey).effects
        #expect(commits(effects) == ["A language."] && started(effects) == nil)
        #expect(!c.engineState.isComposing && c.phase == .idle)
    }

    @Test func returnWhileComposingPutsInTheLettersThenAsks() throws {
        let c = try conversation()
        type("wo", c)
        _ = c.handleKeyDown(spaceKey)
        type("nihao", c)
        #expect(started(c.handleKeyDown(enterKey).effects) == nil && c.refineLine == "我nihao" && !c.engineState.isComposing)
        let run = try #require(started(c.handleKeyDown(enterKey).effects))
        #expect(run.0.turns.last?.instruction == "我nihao" && !c.engineState.isComposing)
        let answering = en.model(for: c)
        #expect(answering.transcript && answering.status == .loading("Answering…") && answering.candidates == nil)
        type("wo", c)
        let meanwhile = en.model(for: c)
        #expect(c.refineIsComposing && meanwhile.transcript && meanwhile.rows == answering.rows && meanwhile.status == answering.status)
        #expect(meanwhile.candidates == "1 我   2 窝" && meanwhile.input?.text == "wo")
    }

    @Test func escWhileComposingClearsThenCloses() throws {
        let c = try conversation()
        type("wo", c)
        _ = c.handleKeyDown(spaceKey)
        type("nihao", c)
        _ = c.handleKeyDown(escKey)
        #expect(c.isQuestionChat && !c.engineState.isComposing && c.refineText.isEmpty)
        let effects = c.handleKeyDown(escKey).effects
        #expect(effects.contains(.hidePanel) && !c.isLevelTwo && !c.engineState.isComposing && c.refineText.isEmpty)
        #expect(!effects.contains { if case .commit = $0 { return true } else { return false } })
    }

    @Test(arguments: [false, true])
    func theCandidatesAreALineInEitherLayout(horizontal: Bool) throws {
        let c = try conversation(horizontal: horizontal)
        let before = en.model(for: c)
        type("nihao", c)
        let model = en.model(for: c)
        #expect(!model.horizontal && model.rows == before.rows && model.candidates == "1 你好   2 拟好")
        _ = c.handleKeyDown(upKey)
        #expect(c.highlighted == 1 && en.model(for: c).highlighted == 3 && c.refineLine == "nihao")
        _ = c.handleKeyDown(upKey)
        #expect(c.highlighted == 0 && en.model(for: c).highlighted == 1 && c.refineLine == "nihao")
        _ = c.handleKeyDown(downKey)
        #expect(c.highlighted == 1 && en.model(for: c).highlighted == 3 && c.refineLine == "nihao")
        _ = c.handleKeyDown(spaceKey)
        #expect(c.refineText == "你好" && !c.refineIsComposing)
    }

    @Test func aClickedRowIsAnAnswerNotACandidate() throws {
        let c = try conversation()
        type("nihao", c)
        #expect(c.deleteClicked(1).isEmpty && c.removedCandidates.isEmpty && c.engineState.candidates.map(\.text) == ["你好", "拟好"])
        let effects = c.pickClicked(0)
        #expect(commits(effects) == ["A language."] && !c.engineState.isComposing && c.phase == .idle)
    }

    @Test func withTheHandoffShownItStaysWithThePinyin() throws {
        let c = try conversation()
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command))
        try #require(c.showsHandoff)
        type("nihao", c)
        let model = en.model(for: c)
        #expect(model.handoff != nil && model.input == PanelModel.Input(text: "nihao", caret: 5))
        #expect(model.candidates == "1 你好   2 拟好" && model.footer.contains("continue, with what you typed"))
        #expect(!model.footer.contains("ask"))
    }

    @Test func anAICommandsRowsStayWhileItsPinyinIsComposed() throws {
        let c = try improved()
        let before = en.model(for: c)
        type("nihao", c)
        let model = en.model(for: c)
        #expect(model.rows == before.rows && model.highlighted == nil && !model.horizontal)
        #expect(model.input == PanelModel.Input(text: "nihao", caret: 5) && model.candidates == "1 你好   2 拟好")
        #expect(model.footer == "Space picks · ⏎ letters as typed · ⇧⏎ insert · Esc clear")
        #expect(model.footerHints.hints == [PanelModel.Hint("⏎", "letters as typed"), PanelModel.Hint("⇧⏎", "insert")])
        _ = c.handleKeyDown(downKey)
        _ = c.handleKeyDown(downKey)
        #expect(en.model(for: c).highlighted == 2 && c.refineLine == "nihao")
        #expect(commits(c.handleKeyDown(shiftEnterKey).effects) == ["Howdy."] && !c.engineState.isComposing)
    }

    @Test func pinyinTypedWhileTheNextRoundRunsKeepsItsRows() throws {
        let c = try improved()
        type("wo", c)
        _ = c.handleKeyDown(spaceKey)
        let run = try #require(started(c.handleKeyDown(enterKey).effects))
        _ = c.receive(ConversionResult(versions: [CandidateLine("```drafts\nHi!", isComplete: false)]), isFinal: false, id: run.1)
        let running = en.model(for: c)
        type("nihao", c)
        try #require(c.isRefining && c.refineIsComposing)
        let model = en.model(for: c)
        #expect(model.rows == running.rows && model.status == running.status && model.candidates == "1 你好   2 拟好")
        #expect(model.footerHints.hints == [PanelModel.Hint("⏎", "letters as typed"), PanelModel.Hint("⇧⏎", "insert")])
    }

    private final class CannedModel: AppleModelBackend, @unchecked Sendable {
        let availability = AppleModelAvailability.available
        let contextSize = 4096
        let supportedLanguages: Set<String> = ["en", "zh"]

        func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
            AsyncThrowingStream { continuation in
                continuation.yield(AppleModelSnapshot(text: "OK"))
                continuation.finish()
            }
        }
    }

    @Test func aClickInTheFieldsPanelPicksTheAnswer() async throws {
        try await withInterfaceLanguage("en") {
            var config = Config.default
            config.uiLanguage = "en"
            config.provider = .apple
            config.setOrder([Language.chinese, .english])
            let fixed = config
            let engine = FakeEngine()
            var services = SessionServices(converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: CannedModel()),
                                           loadSettings: { fixed })
            services.levelOne = { .engine(engine) }
            let host = FakeHost(services: services)
            host.focus()
            host.composer.setInputMode(.english)
            host.type("@q")
            host.press(FakeHost.tab)
            host.type("what is rust")
            host.press(FakeHost.enter)
            try #require(host.settle { host.composer.canRefine && host.composer.chatRounds.first?.answer == "OK" })
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
            host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
            host.type("nihao")
            try #require(host.composer.refineIsComposing && host.panel?.candidates != nil,
                         "\(host.composer.inputLanguage) \(host.composer.refineLine ?? "-")")
            host.send(.delete(1))
            #expect(host.composer.refineIsComposing && host.composer.removedCandidates.isEmpty)
            host.send(.pick(1))
            #expect(host.document == "OK" && !host.composer.isComposing && host.panel == nil)
        }
    }
}
