import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordTermsTests {
    typealias Names = SettingsCombinationNamesTests

    static func texts(_ chord: KeyShortcut, _ terms: PlatformTerms) -> [String: String] {
        var config = Config.default
        config.magicChord = chord
        return [
            "name": MagicChord.name(chord, language: "en", terms: terms),
            "problem": MagicChordProblem.actionKey.message(chord, language: "en", terms: terms),
            "cardLine": MagicKeyText.cardLine(chord: chord, trigger: "@", language: "en", terms: terms),
            "symbolHelp": MagicKeyText.symbolHelp(chord: chord, language: "en", terms: terms),
            "customCommandsFooter": MagicKeyText.customCommandsFooter(chord: chord, language: "en", terms: terms),
            "aiCommandsHelp": MagicKeyText.aiCommandsHelp(chord: chord, language: "en", terms: terms),
            "UIText.triggered": UIText.triggered("Custom @ Commands", trigger: "@", chord: chord, terms: terms),
            "Config.triggered": config.triggered("Custom @ Commands", terms: terms),
            "showInCommandList": UIText.showInCommandList(trigger: "@", chord: chord, terms: terms),
            "showInCommandListHelp": UIText.showInCommandListHelp(trigger: "@", chord: chord, terms: terms),
            "actionKeyNote": UIText.actionKeyNote(.enter, terms: terms, chord: chord),
        ]
    }

    static func textsOfTheRunningSystem(_ chord: KeyShortcut) -> [String: String] {
        var config = Config.default
        config.magicChord = chord
        return [
            "name": MagicChord.name(chord, language: "en"),
            "problem": MagicChordProblem.actionKey.message(chord, language: "en"),
            "cardLine": MagicKeyText.cardLine(chord: chord, trigger: "@", language: "en"),
            "symbolHelp": MagicKeyText.symbolHelp(chord: chord, language: "en"),
            "customCommandsFooter": MagicKeyText.customCommandsFooter(chord: chord, language: "en"),
            "aiCommandsHelp": MagicKeyText.aiCommandsHelp(chord: chord, language: "en"),
            "UIText.triggered": UIText.triggered("Custom @ Commands", trigger: "@", chord: chord),
            "Config.triggered": config.triggered("Custom @ Commands"),
            "showInCommandList": UIText.showInCommandList(trigger: "@", chord: chord),
            "showInCommandListHelp": UIText.showInCommandListHelp(trigger: "@", chord: chord),
            "actionKeyNote": UIText.actionKeyNote(.enter, chord: chord),
        ]
    }

    @Test(arguments: Names.named, Names.systems)
    func everyTextNamesTheKeysOfTheTermsItIsGiven(named: Names.Named, system: PlatformTerms) {
        for (terms, name, other) in [(PlatformTerms.windows, named.windows, named.mac), (.mac, named.mac, named.windows)] {
            let texts = Names.running(system) { Self.texts(named.chord, terms) }
            for (function, text) in texts {
                #expect(text.contains(name) && !text.contains(other), "\(function): \(text)")
            }
        }
    }

    @Test(arguments: Names.named, Names.systems)
    func withoutTermsTheRunningSystemsAreMeant(named: Names.Named, system: PlatformTerms) {
        Names.running(system) {
            #expect(Self.textsOfTheRunningSystem(named.chord) == Self.texts(named.chord, system))
        }
    }

    @Test(arguments: Names.systems)
    func theKeysAndTheSpokenName(system: PlatformTerms) {
        Names.running(system) {
            let chord = MagicChord.recommended
            #expect(MagicChord.keys(chord, language: "en", terms: .windows).joined() == "Alt+Space")
            #expect(MagicChord.keys(chord, language: "en", terms: .mac) == ["⌥", "␣"])
            #expect(MagicChord.spokenName(chord, language: "en", terms: .windows) == "Alt+Space")
            #expect(MagicChord.spokenName(chord, language: "en", terms: .mac) == "⌥Space")
        }
    }
}
