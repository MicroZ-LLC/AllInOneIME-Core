import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicChordClosingKeyAcceptanceTests {
    typealias Chord = MagicChordAcceptanceTests

    static let closing = [" ", ".", ",", "/", "!"]

    static func key(_ symbol: String) -> KeyEvent {
        switch symbol {
        case " ": FakeHost.space
        case "!": TriggerPunctuationAcceptanceTests.key("!")
        default: KeyEvent(keyCode: 0, characters: symbol)
        }
    }

    static func host(chord: KeyShortcut?, input: Language, terminal: Bool) -> FakeHost {
        let host = Chord.host(chord: chord, input: input)
        if terminal {
            host.terminal = true
            host.focus()
        }
        return host
    }

    static func closed(_ host: FakeHost) -> Bool {
        host.composer.draft.isEmpty && !host.composer.isComposing && (host.panel?.rows ?? []).isEmpty
    }

    static func state(_ host: FakeHost) -> String {
        "document \(host.document.debugDescription), draft \(host.composer.draft.debugDescription), "
            + "rows \((host.panel?.rows ?? []).map(\.text))"
    }

    @Test(arguments: closing)
    func theClosingKeyGivesWhatTheCharacterGivesMinusTheTrigger(symbol: String) async {
        await Chord.inEnglish {
            for input in [Language.english, Language.chinese] {
                for terminal in [false, true] {
                    let character = Self.host(chord: nil, input: input, terminal: terminal)
                    character.press(Chord.tilde())
                    #expect(character.composer.draft == "~", "the premise: \(Self.state(character))")
                    character.press(Self.key(symbol))
                    let wanted = character.document.hasPrefix("~") ? String(character.document.dropFirst()) : character.document

                    let chord = Self.host(chord: Chord.chord, input: input, terminal: terminal)
                    chord.press(Chord.chordKey)
                    #expect(chord.composer.draft == "~", "the premise: \(Self.state(chord))")
                    chord.press(Self.key(symbol))
                    #expect(chord.document == wanted,
                            "\(input), terminal \(terminal): chord then \(symbol.debugDescription): \(Self.state(chord)); the character gives \(character.document.debugDescription)")
                    #expect(Self.closed(chord), "\(input), terminal \(terminal): chord then \(symbol.debugDescription): \(Self.state(chord))")
                }
            }
        }
    }

    @Test(arguments: closing)
    func inEnglishTheClosingKeyIsTypedAsItIs(symbol: String) async {
        await Chord.inEnglish {
            let host = Self.host(chord: Chord.chord, input: .english, terminal: false)
            host.press(Chord.chordKey)
            host.press(Self.key(symbol))
            #expect(host.document == symbol, "chord then \(symbol.debugDescription): \(Self.state(host))")
            #expect(Self.closed(host), "\(Self.state(host))")
        }
    }

    @Test(arguments: closing)
    func afterTextTheClosingKeyIsTypedAsItIs(symbol: String) async {
        await Chord.inEnglish {
            let host = Self.host(chord: Chord.chord, input: .english, terminal: false)
            host.type("ab")
            host.press(Chord.chordKey)
            host.press(Self.key(symbol))
            #expect(host.document == "ab" + symbol, "ab, chord, \(symbol.debugDescription): \(Self.state(host))")
            #expect(Self.closed(host), "\(Self.state(host))")
        }
    }

    static let ways: [(name: String, typed: String, close: KeyEvent)] = [
        ("Esc", "", FakeHost.escape), ("Esc after typing", "tr", FakeHost.escape), ("→", "", FakeHost.right),
        ("→ after typing", "tr", FakeHost.right), ("Return after typing", "tr", FakeHost.enter),
    ]

    @Test(arguments: ways.map(\.name))
    func aPanelClosedByTheUserLeavesNoMarkOnALaterDraftOfTheCharacter(way: String) async throws {
        let (_, typed, close) = try #require(Self.ways.first { $0.name == way })
        try await Chord.inEnglish {
            let character = Self.host(chord: nil, input: .english, terminal: false)
            character.press(Chord.tilde())
            character.type(typed)
            character.press(close)
            if !character.composer.draft.isEmpty { character.press(FakeHost.escape) }
            _ = character.composer.restoreDraft(.improve, text: "hi")
            character.press(FakeHost.escape)

            let chord = Self.host(chord: Chord.chord, input: .english, terminal: false)
            chord.press(Chord.chordKey)
            chord.type(typed)
            chord.press(close)
            if !chord.composer.draft.isEmpty { chord.press(FakeHost.escape) }
            let restored = try #require(chord.composer.restoreDraft(.improve, text: "hi"), "a draft is restored: \(Self.state(chord))")
            #expect(!restored.isEmpty)
            chord.press(FakeHost.escape)
            #expect(chord.document.hasSuffix("~improve hi") == character.document.hasSuffix("~improve hi"),
                    "\(way): \(Self.state(chord)); the character gives \(character.document.debugDescription)")
        }
    }
}
