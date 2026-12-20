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
}
