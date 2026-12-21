import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicChordAvailabilityAcceptanceTests {
    static func shortcut(_ keyCode: UInt16, _ modifiers: Modifiers, _ name: String, usage: UInt16? = nil) -> KeyShortcut {
        KeyShortcut(keyCode: keyCode, usage: usage, modifiers: modifiers, name: name)
    }

    static let commandJ = shortcut(0x26, .command, "⌘J")
    static let optionF5 = shortcut(0x60, .option, "⌥F5")
    static let recordedOptionSpace = shortcut(0x00, .option, "⌥空格", usage: 0x2C)
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let system = MagicChordTaker(kind: .system, name: "")
    static let unknown = MagicChordTaker(kind: .unknownApp, name: "")

    @Test func optionSpaceIsRecommendedWhenEverythingIsFree() {
        let suggestion = MagicChord.suggestion(actionKey: .enter, takers: [], current: Self.optionF5, shown: Self.commandJ)
        #expect(suggestion == MagicChord.recommended, "\(String(describing: suggestion))")
        #expect(MagicChord.suggestion(actionKey: nil, takers: [], current: nil, shown: nil) == MagicChord.recommended)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: nil, shown: Self.commandJ) == MagicChord.recommended)
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: Self.optionF5, shown: nil) == MagicChord.recommended)
    }

    @Test func noSuggestionWhenTheFieldShowsOptionSpace() {
        for shown in [MagicChord.recommended, Self.recordedOptionSpace] {
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: Self.optionF5, shown: shown) == nil, "\(shown.name)")
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: nil, shown: shown) == nil, "\(shown.name)")
        }
    }

    @Test func noSuggestionWhenOptionSpaceIsAlreadyTheSavedCombination() {
        for current in [MagicChord.recommended, Self.recordedOptionSpace] {
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: current, shown: Self.commandJ) == nil, "\(current.name)")
            #expect(MagicChord.suggestion(actionKey: .enter, takers: [], current: current, shown: nil) == nil, "\(current.name)")
        }
    }

    @Test func noSuggestionWhenOptionSpaceIsTheActionKey() {
        #expect(MagicChord.suggestion(actionKey: .optionSpace, takers: [], current: Self.optionF5, shown: Self.commandJ) == nil)
        let action = ActionKey.shortcut(Self.recordedOptionSpace)
        #expect(MagicChord.suggestion(actionKey: action, takers: [], current: Self.optionF5, shown: Self.commandJ) == nil)
    }

    @Test(arguments: [0, 1, 2, 3])
    func noSuggestionWhenAnyKindOfTakerHoldsOptionSpace(_ index: Int) {
        let taker = [Self.raycast, Self.spotlight, Self.system, Self.unknown][index]
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [taker], current: Self.optionF5, shown: Self.commandJ) == nil, "\(taker)")
        #expect(MagicChord.suggestion(actionKey: .enter, takers: [taker], current: nil, shown: nil) == nil, "\(taker)")
    }

    @Test func noSuggestionWhenSeveralTakersHoldIt() {
        let takers = [Self.raycast, Self.spotlight]
        #expect(MagicChord.suggestion(actionKey: .enter, takers: takers, current: Self.optionF5, shown: Self.commandJ) == nil)
    }

    @Test func theSuggestionAgreesWithTheCheckOfOptionSpace() {
        let cases: [(ActionKey?, [MagicChordTaker], KeyShortcut?, KeyShortcut?)] = [
            (.enter, [], nil, nil), (.optionSpace, [], nil, nil), (.enter, [Self.raycast], nil, nil), (.enter, [], Self.optionF5, Self.commandJ),
        ]
        for (action, takers, current, shown) in cases {
            let free = MagicChord.check(MagicChord.recommended, actionKey: action, takers: takers) == .free
            let suggestion = MagicChord.suggestion(actionKey: action, takers: takers, current: current, shown: shown)
            #expect((suggestion != nil) == free, "\(String(describing: action)) \(takers)")
        }
    }
}
