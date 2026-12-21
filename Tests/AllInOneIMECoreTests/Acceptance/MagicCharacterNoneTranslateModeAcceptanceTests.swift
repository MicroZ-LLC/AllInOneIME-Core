import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct MagicCharacterNoneTranslateModeAcceptanceTests {
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")

    static func composer(on: Bool) -> Composer {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.commands = Command.builtins
        composer.inputLanguages = [.chinese, .english]
        composer.setInputMode(.chinese)
        composer.commandTrigger = "~"
        composer.magicChord = chord
        composer.commandTriggerOn = on
        composer.characterBeforeCaret = { nil }
        _ = composer.setTranslateMode(TranslateMode.Session(target: .english))
        return composer
    }

    static func type(_ text: String, _ composer: Composer) {
        for character in text { _ = composer.handleKeyDown(k(String(character))) }
    }

    @Test func theCharacterAtTheStartIsCollectedAsTextWhenNone() {
        let composer = Self.composer(on: false)
        let response = composer.handleKeyDown(k("~"))
        #expect(response.handled, "the mode collects it")
        #expect(composer.oneAt == nil && composer.paletteMatches.isEmpty, "no @ list: \(String(describing: composer.oneAt))")
        #expect(composer.draft.contains("~") || composer.draft.contains("～"), "collected: \(composer.draft.debugDescription)")
    }

    @Test func theCharacterAfterOtherCollectedTextIsCollectedAsTextWhenNone() {
        let composer = Self.composer(on: false)
        Self.type("nihao", composer)
        _ = composer.handleKeyDown(spaceKey)
        #expect(composer.draft == "你好", "\(composer.draft.debugDescription)")
        _ = composer.handleKeyDown(k("~"))
        #expect(composer.draft.hasPrefix("你好") && composer.draft.count == 3, "collected: \(composer.draft.debugDescription)")
        #expect(composer.oneAt == nil && composer.paletteMatches.isEmpty)
    }

    static func englishComposer(on: Bool) -> Composer {
        let composer = composer(on: on)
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

    @Test func aDraftStartingWithTheCharacterIsTranslateTextWhenNone() {
        let composer = Self.englishComposer(on: false)
        Self.type("~hi", composer)
        #expect(composer.draft == "~hi", "\(composer.draft.debugDescription)")
        #expect(composer.inModeComposition, "the draft is the mode's text, not a command draft")
        #expect(composer.oneAt == nil)
    }

    @Test func returnTranslatesTheDraftStartingWithTheCharacterWhenNone() {
        let composer = Self.englishComposer(on: false)
        Self.type("~hi", composer)
        let effects = composer.handleKeyDown(enterKey).effects
        #expect(Self.request(effects) == "~hi", "\(effects)")
        #expect(composer.modeTranslating)
    }

    @Test func plainTextStillTranslatesTheSameWay() {
        let composer = Self.englishComposer(on: false)
        Self.type("hi", composer)
        #expect(composer.inModeComposition && Self.request(composer.handleKeyDown(enterKey).effects) == "hi")
    }

    @Test func withTheCharacterOnTheKeyStillOpensTheListInEnglishInput() {
        let composer = Self.englishComposer(on: true)
        _ = composer.handleKeyDown(k("~"))
        #expect(composer.draft == "~" && composer.oneAt != nil && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }

    @Test func aTypedCommandNameIsTranslateTextWhenNone() {
        let composer = Self.englishComposer(on: false)
        Self.type("~improve", composer)
        _ = composer.handleKeyDown(spaceKey)
        Self.type("hello", composer)
        #expect(composer.draft == "~improve hello", "\(composer.draft.debugDescription)")
        #expect(composer.draftCommand == nil && !composer.isCommandDraft && composer.inModeComposition)
        let effects = composer.handleKeyDown(enterKey).effects
        #expect(Self.request(effects) == "~improve hello", "\(effects)")
    }

    @Test func aCommandOpenedWithTheChordIsStillACommandWhenNone() {
        let composer = Self.englishComposer(on: false)
        _ = composer.openCommandList(byChord: true)
        Self.type("improve", composer)
        _ = composer.handleKeyDown(spaceKey)
        #expect(composer.isCommandDraft && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }

    @Test func aRestoredCommandIsStillACommandWhenNone() throws {
        let composer = Self.englishComposer(on: false)
        let improve = try #require(Command.preset(.improve, in: composer.commands))
        #expect(composer.restoreDraft(improve, text: "hello") != nil)
        #expect(composer.draftCommand == improve && !composer.inModeComposition, "\(composer.draft.debugDescription)")
    }
}
