import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicChordAppTakerAcceptanceTests {
    static let key = MagicKeyRoundEightCatalogData.hintKey
    static let oldKey = "%@ uses %@. Change it there, or pick another."
    static let chinese = "%@可能占用了 %@。"
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let alfred = MagicChordTaker(kind: .app(bundleID: "com.runningwithcrayons.Alfred"), name: "Alfred")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let system = MagicChordTaker(kind: .system, name: "")
    static let unknown = MagicChordTaker(kind: .unknownApp, name: "")

    @Test func onlyAppsAndUnknownAppsAreApps() {
        #expect(Self.raycast.isApp)
        #expect(Self.unknown.isApp)
        #expect(!Self.spotlight.isApp)
        #expect(!Self.system.isApp)
    }

    @Test func thePrimaryTakerIsTheSystemThenAnAppThenTheFirst() {
        #expect(MagicChordTaker.primary([Self.spotlight, Self.raycast, Self.system]) == Self.system)
        #expect(MagicChordTaker.primary([Self.unknown, Self.system]) == Self.system)
        #expect(MagicChordTaker.primary([Self.raycast, Self.system]) == Self.system)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.raycast, Self.unknown]) == Self.raycast)
        #expect(MagicChordTaker.primary([Self.spotlight, Self.unknown, Self.alfred]) == Self.unknown)
        #expect(MagicChordTaker.primary([Self.spotlight]) == Self.spotlight)
        #expect(MagicChordTaker.primary([]) == nil)
    }

    @Test func theReasonOfAnAppIsOnlyAHint() {
        let cases: [(MagicChordTaker, String, String)] = [
            (Self.raycast, "Raycast may use ⌥␣.", "Raycast 可能占用了 ⌥␣。"),
            (MagicChordTaker(kind: .app(bundleID: "x"), name: "企业微信"), "企业微信 may use ⌥␣.", "企业微信可能占用了 ⌥␣。"),
            (Self.unknown, "Another app may use ⌥␣.", "别的 App 可能占用了 ⌥␣。"),
        ]
        for (taker, english, chinese) in cases {
            #expect(taker.reason(Self.optionSpace, language: "en") == english, "en \(taker.name)")
            #expect(taker.reason(Self.optionSpace, language: "zh-Hans") == chinese, "zh \(taker.name)")
        }
    }

    @Test func theCatalogHoldsTheHintWithBothArgumentsInEveryLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let entry = try #require(Cleanup079FalseTextAcceptanceTests.entry(Self.key, in: strings), "no live catalog entry \"\(Self.key)\"")
        #expect(entry["comment"] as? String == Self.chinese, "\(entry["comment"] as? String ?? "none")")
        let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
        let states = MagicKeyRoundSevenCatalogAcceptanceTests.states(entry)
        for language in Cleanup079FalseTextAcceptanceTests.others {
            let text = translated[language] ?? ""
            #expect(text.contains("%1$@") && text.contains("%2$@"), "\(language): \"\(text)\"")
            #expect(MagicKeyRoundTenCatalogData.filled(text, "%@", "%@") != Self.key, "\(language): \"\(text)\" is English")
            #expect(states[language] == "translated", "\(language): state \(states[language] ?? "none")")
        }
    }

    @Test func theOldSentenceIsGoneFromTheCatalog() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        let old = Cleanup079FalseTextAcceptanceTests.plain(Self.oldKey)
        #expect(!strings.keys.contains { Cleanup079FalseTextAcceptanceTests.plain($0) == old })
    }
}
