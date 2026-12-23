import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct MagicChordReplacesCharacterTranslateModeAcceptanceTests {
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func composer(byCharacter: Bool) -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.commands = Command.builtins
        composer.inputLanguages = [.chinese, .english]
        composer.setInputMode(.chinese)
        composer.commandTrigger = "~"
        composer.magicChord = byCharacter ? nil : chord
        composer.commandTriggerOn = byCharacter
        composer.characterBeforeCaret = { nil }
        _ = composer.setTranslateMode(TranslateMode.Session(target: .english))
        return composer
    }

    static func type(_ text: String, _ composer: Composer) {
        for character in text { _ = composer.handleKeyDown(k(String(character))) }
    }

    @Test func theCharacterAtTheStartIsCollectedAsTextWithACombination() {
        let composer = Self.composer(byCharacter: false)
        let response = composer.handleKeyDown(k("~"))
        #expect(response.handled, "the mode collects it")
        #expect(composer.oneAt == nil && composer.paletteMatches.isEmpty, "no @ list: \(String(describing: composer.oneAt))")
        #expect(composer.draft.contains("~") || composer.draft.contains("～"), "collected: \(composer.draft.debugDescription)")
    }

    @Test func theCharacterAfterOtherCollectedTextIsCollectedAsTextWithACombination() {
        let composer = Self.composer(byCharacter: false)
        Self.type("nihao", composer)
        _ = composer.handleKeyDown(spaceKey)
        #expect(composer.draft == "你好", "\(composer.draft.debugDescription)")
        _ = composer.handleKeyDown(k("~"))
        #expect(composer.draft.hasPrefix("你好") && composer.draft.count == 3, "collected: \(composer.draft.debugDescription)")
        #expect(composer.oneAt == nil && composer.paletteMatches.isEmpty)
    }

    static func englishComposer(byCharacter: Bool) -> Composer {
        let composer = composer(byCharacter: byCharacter)
        _ = composer.setTranslateMode(TranslateMode.Session(target: .chinese))
        composer.setInputMode(.english)
        return composer
    }

    static func request(_ effects: [Composer.Effect]) -> String? {
        for effect in effects {
            if case let .startTranslateMode(input, _, _) = effect { return input }
        }
        return nil
    }

    @Test func aDraftStartingWithTheCharacterIsTranslateTextWithACombination() {
        let composer = Self.englishComposer(byCharacter: false)
        Self.type("~hi", composer)
        #expect(composer.draft == "~hi", "\(composer.draft.debugDescription)")
        #expect(composer.inModeComposition, "the draft is the mode's text, not a command draft")
        #expect(composer.oneAt == nil)
    }

    @Test func returnTranslatesTheDraftStartingWithTheCharacterWithACombination() {
        let composer = Self.englishComposer(byCharacter: false)
        Self.type("~hi", composer)
        let effects = composer.handleKeyDown(enterKey).effects
        #expect(Self.request(effects) == "~hi", "\(effects)")
        #expect(composer.modeTranslating)
    }

    @Test func plainTextStillTranslatesTheSameWay() {
        let composer = Self.englishComposer(byCharacter: false)
        Self.type("hi", composer)
        #expect(composer.inModeComposition && Self.request(composer.handleKeyDown(enterKey).effects) == "hi")
    }

    @Test func withoutACombinationTheKeyStillOpensTheListInEnglishInput() {
        let composer = Self.englishComposer(byCharacter: true)
        _ = composer.handleKeyDown(k("~"))
        #expect(composer.draft == "~" && composer.oneAt != nil && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }

    @Test func aTypedCommandNameIsTranslateTextWithACombination() {
        let composer = Self.englishComposer(byCharacter: false)
        Self.type("~improve", composer)
        _ = composer.handleKeyDown(spaceKey)
        Self.type("hello", composer)
        #expect(composer.draft == "~improve hello", "\(composer.draft.debugDescription)")
        #expect(composer.draftCommand == nil && !composer.isCommandDraft && composer.inModeComposition)
        let effects = composer.handleKeyDown(enterKey).effects
        #expect(Self.request(effects) == "~improve hello", "\(effects)")
    }

    @Test func aCommandOpenedWithTheChordIsStillACommandWithACombination() {
        let composer = Self.englishComposer(byCharacter: false)
        _ = composer.openCommandList(byChord: true)
        Self.type("improve", composer)
        _ = composer.handleKeyDown(spaceKey)
        #expect(composer.isCommandDraft && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }

    @Test func aRestoredCommandIsStillACommandWithACombination() throws {
        let composer = Self.englishComposer(byCharacter: false)
        let improve = try #require(Command.preset(.improve, in: composer.commands))
        #expect(composer.restoreDraft(improve, text: "hello") != nil)
        #expect(composer.draftCommand == improve && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }
}
