import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct TriggerPunctuationTests {
    @Test func whatIsTheStart() {
        #expect(Composer.opensList(after: nil))
        for c: Character in ["\n", "\r", "\r\n", "\u{2028}", "\u{2029}", " ", "\u{3000}", "\t"] {
            #expect(Composer.opensList(after: c), "\(String(reflecting: c))")
        }
        for c: Character in ["a", "Z", "3", ".", "_", "-", "!", "@", "好", "，", "…", "¥", "😀", "\u{00A0}"] {
            #expect(!Composer.opensList(after: c), "\(String(reflecting: c))")
        }
    }

    @Test(arguments: ["!", "$", "^", "@"])
    func afterAnIdeographicSpaceTheMagicKeyOpensTheList(_ trigger: String) {
        let composer = Composer(engine: FakeEngine(), actionKey: .enter)
        composer.commands = Command.builtins
        composer.commandTrigger = trigger
        composer.setInputMode(.chinese)
        composer.characterBeforeCaret = { "\u{3000}" }
        #expect(composer.magicKeyAtStart())
        #expect(composer.handleKeyDown(k(trigger)).handled && composer.draft == trigger, "\(trigger) after U+3000")
    }

    @Test(arguments: ["!", "$", "^", "@", "~"])
    func inEnglishInputTheSameRule(_ trigger: String) {
        for (before, opens) in [("好" as Character?, false), ("a", false), ("\n", true), (" ", true), (nil, true)] {
            let composer = Composer(engine: FakeEngine(), actionKey: .enter)
            composer.commands = Command.builtins
            composer.commandTrigger = trigger
            composer.characterBeforeCaret = { before }
            composer.setInputMode(.english)
            let response = composer.handleKeyDown(k(trigger))
            #expect(response.handled == opens && (composer.draft == trigger) == opens && composer.paletteMatches.isEmpty != opens,
                    "\(trigger) after \(String(reflecting: before)) in English input: \(composer.draft)")
        }
    }
}
