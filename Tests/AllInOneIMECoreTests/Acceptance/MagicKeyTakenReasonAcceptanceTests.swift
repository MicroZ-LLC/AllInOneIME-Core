import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicKeyTakenReasonAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let alfred = MagicChordTaker(kind: .app(bundleID: "com.runningwithcrayons.Alfred"), name: "Alfred")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let inputSources = MagicChordTaker(kind: .systemHotkey(ids: [60]), name: "Select the previous input source")
    static let system = MagicChordTaker(kind: .system, name: "")
    static let unknown = MagicChordTaker(kind: .unknownApp, name: "")

    static let mixed: [(chord: KeyShortcut, takers: [MagicChordTaker])] = [
        (commandSpace, [spotlight, raycast]), (commandSpace, [raycast, spotlight]), (commandSpace, [spotlight, system]),
        (commandSpace, [spotlight, unknown]), (optionSpace, [raycast, alfred]), (commandSpace, [spotlight, alfred, raycast]),
    ]

    static func serve() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys.union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
    }

    @Test func thePrimaryTakerIsTheFirstOneThatCannotBeTurnedOffElseTheFirst() {
        #expect(MagicChordTaker.primary([]) == nil)
        #expect(MagicChordTaker.primary([Self.spotlight]) == Self.spotlight)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.raycast]) == Self.raycast)
        #expect(MagicChordTaker.primary([Self.raycast, Self.spotlight]) == Self.raycast)
        #expect(MagicChordTaker.primary([Self.raycast, Self.alfred]) == Self.raycast)
        #expect(MagicChordTaker.primary([Self.alfred, Self.raycast]) == Self.alfred)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.inputSources]) == Self.spotlight)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.system]) == Self.system)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.unknown, Self.raycast]) == Self.unknown)
    }

    @Test func theTakenReasonOfAMixedListIsTheLineOfTheTakerWeCannotTurnOff() {
        let spotlightRaycast = MagicKeyText.takenReason(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], modifier: nil, language: "en")
        #expect(spotlightRaycast == "Raycast uses ⌘␣. Change it in Raycast, or pick another.", "\(spotlightRaycast)")
        let spotlightRaycastZh = MagicKeyText.takenReason(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], modifier: nil, language: "zh-Hans")
        #expect(spotlightRaycastZh == "Raycast 占用了 ⌘␣。请在 Raycast 里改掉，或换一个。", "\(spotlightRaycastZh)")
        let twoApps = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [Self.raycast, Self.alfred], modifier: nil, language: "en")
        #expect(twoApps == "Raycast uses ⌥␣. Change it in Raycast, or pick another.", "\(twoApps)")
        let twoAppsZh = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [Self.raycast, Self.alfred], modifier: nil, language: "zh-Hans")
        #expect(twoAppsZh == "Raycast 占用了 ⌥␣。请在 Raycast 里改掉，或换一个。", "\(twoAppsZh)")
    }

    @Test func theTakenReasonOfOneTakerOrNoneIsTheTakersOwnReason() {
        let alone = MagicKeyText.takenReason(chord: Self.commandSpace, takers: [Self.spotlight], modifier: nil, language: "en")
        #expect(alone == "Spotlight uses ⌘␣. “Use anyway” turns that shortcut off.", "\(alone)")
        let aloneZh = MagicKeyText.takenReason(chord: Self.commandSpace, takers: [Self.spotlight], modifier: nil, language: "zh-Hans")
        #expect(aloneZh == "Spotlight 占用了 ⌘␣。选「仍然使用」会关闭该快捷键。", "\(aloneZh)")
        #expect(MagicKeyText.takenReason(chord: Self.commandSpace, takers: [], modifier: nil, language: "en") == "")
        #expect(MagicKeyText.takenReason(chord: Self.commandSpace, takers: [], modifier: nil, language: "zh-Hans") == "")
        for taker in [Self.raycast, Self.system, Self.unknown] {
            let one = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [taker], modifier: nil, language: "en")
            #expect(one == taker.reason(Self.optionSpace, modifier: nil, language: "en"), "\(taker.name)")
        }
    }

    static let useAnyway = [
        "en": "Use anyway", "zh-Hans": "仍然使用", "zh-Hant": "仍然使用", "de": "Trotzdem verwenden", "es": "Usar igualmente",
        "fr": "Utiliser quand même", "ja": "このまま使う", "ko": "그래도 사용", "pt-BR": "Usar mesmo assim",
    ]

    @Test(arguments: ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"])
    func aMixedListNeverNamesAButtonThatIsNotThere(_ language: String) throws {
        Self.serve()
        let words = try #require(Self.useAnyway[language])
        for (chord, takers) in Self.mixed {
            let text = MagicKeyText.takenReason(chord: chord, takers: takers, modifier: nil, language: language)
            #expect(!text.isEmpty, "\(language) \(takers)")
            #expect(!text.contains(words), "\(language) \(takers.map(\.name)): \(text)")
            let primary = try #require(MagicChordTaker.primary(takers))
            #expect(text == primary.reason(chord, modifier: nil, language: language), "\(language): \(text)")
        }
    }

    @Test func theCardNamesOnlyThePrimaryTakerOfAMixedList() {
        let en = MagicKeyText.cardTaken(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], language: "en")
        #expect(en == "Raycast uses ⌘␣.", "\(en)")
        let zh = MagicKeyText.cardTaken(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], language: "zh-Hans")
        #expect(zh == "Raycast 占用了 ⌘␣。", "\(zh)")
        let apps = MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast, Self.alfred], language: "en")
        #expect(apps == "Raycast uses ⌥␣.", "\(apps)")
        let alone = MagicKeyText.cardTaken(chord: Self.commandSpace, takers: [Self.spotlight], language: "en")
        #expect(alone == "Spotlight uses ⌘␣.", "\(alone)")
    }

    @Test func theOffTextNamesThePrimaryTakerOfAMixedList() {
        let en = MagicKeyText.cardTakenOff(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], language: "en")
        #expect(en == "Raycast uses ⌘␣, so the magic key doesn't work. Click Change.", "\(en)")
        let zh = MagicKeyText.cardTakenOff(chord: Self.commandSpace, takers: [Self.spotlight, Self.raycast], language: "zh-Hans")
        #expect(zh == "Raycast 占用了 ⌘␣，魔法键现在不能用。请点「更换」。", "\(zh)")
        let alone = MagicKeyText.cardTakenOff(chord: Self.commandSpace, takers: [Self.spotlight], language: "en")
        #expect(alone == "Spotlight uses ⌘␣, so the magic key doesn't work. Click Change.", "\(alone)")
    }
}
