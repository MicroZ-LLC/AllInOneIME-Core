import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(MacTerms())
struct FollowUpZhuyinTests {
    final class ZhuyinKeysEngine: PinyinEngine {
        let base = FakeEngine()

        func processKey(_ keycode: Int32, mask: Int32) -> Bool {
            if !base.ascii, let scalar = Unicode.Scalar(UInt32(keycode)) {
                let c = Character(scalar)
                if "125890,./;-".contains(c) || !base.input.isEmpty && "3467".contains(c) {
                    base.keys.append((keycode, mask))
                    base.input.append(c)
                    return true
                }
            }
            return base.processKey(keycode, mask: mask)
        }

        func takeCommit() -> String? { base.takeCommit() }
        func snapshot() -> EngineSnapshot { base.snapshot() }
        func selectCandidate(onPage index: Int) -> Bool { base.selectCandidate(onPage: index) }
        func commitComposition() -> String? { base.commitComposition() }
        var rawInput: String { base.rawInput }
        func clearComposition() { base.clearComposition() }
        func setAsciiMode(_ on: Bool) { base.setAsciiMode(on) }
    }

    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func conversation(_ scheme: PinyinScheme = .zhuyin) throws -> (Composer, ZhuyinKeysEngine) {
        let engine = ZhuyinKeysEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.remembersQuestions = false
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type("what is rust", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("A language.")]), isFinal: true, id: 1)
        try #require(c.isQuestionChat && c.canRefine && c.choices.contains { $0.label == "1" })
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        try #require(c.inputLanguage == .chinese)
        c.pinyinScheme = scheme
        return (c, engine)
    }

    @Test func aDigitOrMarkThatStartsASyllableStartsTheNextQuestion() throws {
        for key in ["1", "-", "5", ",", ";"] {
            let (c, engine) = try conversation()
            let response = c.handleKeyDown(k(key))
            #expect(response.handled && commits(response).isEmpty, "\(key)")
            #expect(c.isQuestionChat && c.refineIsComposing && engine.rawInput == key, "\(key)")
            _ = c.handleKeyDown(k("3"))
            #expect(engine.rawInput == key + "3" && c.isQuestionChat, "\(key)")
            #expect(PanelPresenter(config: .default, language: "en").model(for: c).footer.hasPrefix("Space picks · ⏎ puts it in · "))
            _ = c.handleKeyDown(enterKey)
            #expect(c.refineLine == key + "3" && !c.refineIsComposing, "\(c.refineLine ?? "-")")
            let asked = c.handleKeyDown(enterKey).effects.contains { if case .startRefine = $0 { true } else { false } }
            #expect(asked && c.refinements.last?.instruction == key + "3", "\(key)")
        }
    }

    @Test func aToneWithNothingTypedAndFullPinyinsDigitsAreAsBefore() throws {
        let (tone, engine) = try conversation()
        _ = tone.handleKeyDown(k("3"))
        #expect(engine.rawInput.isEmpty && !tone.refineIsComposing && tone.isQuestionChat && tone.refineText.isEmpty)
        let (full, _) = try conversation(.full)
        #expect(commits(full.handleKeyDown(k("1"))) == ["A language."])
        let (mark, markEngine) = try conversation(.full)
        _ = mark.handleKeyDown(k("-"))
        #expect(mark.isQuestionChat && (mark.refineIsComposing || !markEngine.rawInput.isEmpty), "composing=\(mark.refineIsComposing) raw=\(markEngine.rawInput) text=\(mark.refineText)")
    }

    @Test func aRefineLineStartsTheSameWay() throws {
        let engine = ZhuyinKeysEngine()
        let c = Composer(engine: engine, actionKey: .enter)
        c.setInputMode(.english)
        _ = c.handleKeyDown(at)
        type("i", c)
        _ = c.handleKeyDown(tab)
        type("hello", c)
        _ = c.handleKeyDown(enterKey)
        _ = c.receive(ConversionResult(versions: [CandidateLine("Hi."), CandidateLine("Howdy.")]), isFinal: true, id: 1)
        try #require(c.canRefine)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: .shift, timestamp: 1)
        _ = c.handleFlagsChanged(keyCode: VirtualKey.leftShift, modifiers: [], timestamp: 1.1)
        c.pinyinScheme = .zhuyin
        let response = c.handleKeyDown(k("2"))
        #expect(commits(response).isEmpty && c.refineIsComposing && engine.rawInput == "2" && c.canRefine)
    }
}
