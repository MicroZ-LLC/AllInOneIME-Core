import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordSpaceGlyphAcceptanceTests {
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static let spoken: [String: String] = [
        "en": "Space", "zh-Hans": "空格", "de": "Leertaste", "ja": "スペース", "zh-Hant": "空白鍵",
        "fr": "Espace", "es": "Espacio", "pt-BR": "Espaço", "ko": "Space",
    ]

    static func serveSpaceWords() {
        CatalogLookupForTests.serve(["Space"], in: Set(languages))
    }

    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, modifiers: modifiers, name: name)
    }

    static let spaceChords: [(KeyShortcut, String)] = [
        (shortcut(0x31, .option, "⌥Space"), "⌥"), (shortcut(0x31, .command, "⌘Space"), "⌘"),
        (shortcut(0x31, .control, "⌃Space"), "⌃"), (shortcut(0x31, .shift, "⇧Space"), "⇧"),
        (shortcut(0x31, .option, "⌥空格"), "⌥"), (MagicChord.recommended, "⌥"),
    ]

    @Test(arguments: MagicChordSpaceGlyphAcceptanceTests.languages)
    func theSpaceKeyIsDrawnAsTheOpenBoxInEveryLanguage(_ language: String) {
        Self.serveSpaceWords()
        for (chord, modifier) in Self.spaceChords {
            #expect(MagicChord.keys(chord, language: language) == [modifier, "␣"], "\(chord.name) in \(language)")
            #expect(MagicChord.name(chord, language: language) == modifier + "␣", "\(chord.name) in \(language)")
        }
    }

    @Test(arguments: MagicChordSpaceGlyphAcceptanceTests.languages)
    func theSpokenNameKeepsTheLocalizedWord(_ language: String) throws {
        Self.serveSpaceWords()
        let word = try #require(Self.spoken[language])
        let option = Self.shortcut(0x31, .option, "⌥Space")
        #expect(MagicChord.spokenName(option, language: language) == "⌥" + word, "\(language)")
        let command = Self.shortcut(0x31, .command, "⌘Space")
        #expect(MagicChord.spokenName(command, language: language) == "⌘" + word, "\(language)")
    }

    @Test(arguments: MagicChordSpaceGlyphAcceptanceTests.languages)
    func otherKeysAreUnchangedAndSpokenAsTheirName(_ language: String) {
        Self.serveSpaceWords()
        let others: [(KeyShortcut, String)] = [
            (Self.shortcut(0x26, .command, "⌘J"), "⌘J"), (Self.shortcut(0x60, .option, "⌥F5"), "⌥F5"),
            (Self.shortcut(0x24, .control, "⌃⏎"), "⌃⏎"), (Self.shortcut(0x7B, .option, "⌥←"), "⌥←"),
            (Self.shortcut(0x30, .command, "⌘⇥"), "⌘⇥"), (Self.shortcut(0x32, .control, "⌃`"), "⌃`"),
        ]
        for (chord, expected) in others {
            #expect(MagicChord.name(chord, language: language) == expected, "\(expected) in \(language)")
            #expect(MagicChord.spokenName(chord, language: language) == expected, "\(expected) spoken in \(language)")
        }
    }

    @Test func aRecordedOptionSpaceKeepsItsStoredName() {
        let recorded = MagicChord.recorded(keyCode: 0x31, usage: 0x2C, modifiers: .option, characters: " ")
        #expect(recorded.name == "⌥Space")
        #expect(recorded.usage == 0x2C && recorded.keyCode == 0x31 && recorded.modifiers == .option)
        #expect(MagicChord.name(recorded, language: "en") == "⌥␣")
        #expect(MagicChord.recommended.name == "⌥Space")
    }

    @Test func theStoredNameStillRoundTripsThroughTheConfig() throws {
        var config = Config.default
        config.magicChord = MagicChord.recommended
        let data = try JSONEncoder().encode(config)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let chord = try #require(json["magicChord"] as? [String: Any])
        #expect(chord["name"] as? String == "⌥Space")
    }

    static let recommendedLookalikes: [KeyShortcut] = [
        MagicChord.recommended,
        KeyShortcut(keyCode: 0x00, usage: 0x2C, modifiers: .option, name: "anything"),
        KeyShortcut(keyCode: 0x31, usage: 0x2C, modifiers: .option, name: "⌥空格"),
        KeyShortcut(keyCode: 0x31, usage: 0x2C, modifiers: .option, name: ""),
    ]

    @Test func theRecommendedChordIsRecognisedWhateverItsNameOrKeyCode() {
        for chord in Self.recommendedLookalikes {
            #expect(MagicChord.isRecommended(chord), "\(chord.name) \(chord.keyCode)")
        }
    }

    @Test func otherChordsAndNothingAreNotRecommended() {
        let others: [KeyShortcut?] = [
            Self.shortcut(0x31, .command, "⌘Space"), Self.shortcut(0x60, .option, "⌥F5"), Self.shortcut(0x31, .control, "⌃Space"),
            Self.shortcut(0x31, .shift, "⇧Space"), Self.shortcut(0x31, [.option, .command], "⌥⌘Space"),
            Self.shortcut(0x31, [], "Space"), Self.shortcut(0x26, .option, "⌥J"), nil,
        ]
        for chord in others {
            #expect(!MagicChord.isRecommended(chord), "\(chord?.name ?? "nil")")
        }
    }

    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")

    @Test func optionSpaceIsSuggestedWhenNothingHoldsIt() {
        for action in [ActionKey.enter, .optionTap, .space, .shortcut(Self.shortcut(0x60, .option, "⌥F5"))] {
            #expect(MagicChord.suggestion(actionKey: action, takers: [], current: nil, shown: nil) == MagicChord.recommended, "\(action)")
        }
        #expect(MagicChord.suggestion(actionKey: nil, takers: [], current: nil, shown: nil) == MagicChord.recommended)
    }

    @Test func noSuggestionWhenOptionSpaceIsTheActionKey() {
        let recorded = KeyShortcut(keyCode: 0x31, usage: 0x2C, modifiers: .option, name: "⌥Space")
        #expect(MagicChord.suggestion(actionKey: .optionSpace, takers: [], current: nil, shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: .shortcut(recorded), takers: [], current: nil, shown: nil) == nil)
    }

    @Test func noSuggestionWhenSomethingTakesOptionSpace() {
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [Self.raycast], current: nil, shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [Self.spotlight], current: nil, shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: nil, takers: [Self.raycast, Self.spotlight], current: nil, shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [MagicChordTaker(kind: .unknownApp, name: "")], current: nil, shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [MagicChordTaker(kind: .system, name: "")], current: nil, shown: nil) == nil)
    }

    @Test func theCurrentChordIsNeverSuggestedBack() {
        let recorded = KeyShortcut(keyCode: 0x00, usage: 0x2C, modifiers: .option, name: "⌥空格")
        for current in [MagicChord.recommended, recorded] {
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: current, shown: nil) == nil, "\(current.name)")
            #expect(MagicChord.suggestion(actionKey: nil, takers: [], current: current, shown: nil) == nil, "\(current.name)")
        }
    }

    @Test func anotherCurrentChordOrNoneStillGetsTheSuggestion() {
        let others: [KeyShortcut?] = [nil, Self.shortcut(0x60, .option, "⌥F5"), Self.shortcut(0x26, .command, "⌘J"),
                                      Self.shortcut(0x31, .command, "⌘Space")]
        for current in others {
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: current, shown: nil) == MagicChord.recommended, "\(current?.name ?? "nil")")
        }
        #expect(MagicChord.suggestion(actionKey: .optionSpace, takers: [], current: Self.shortcut(0x60, .option, "⌥F5"), shown: nil) == nil)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [Self.raycast], current: Self.shortcut(0x60, .option, "⌥F5"), shown: nil) == nil)
    }
}
