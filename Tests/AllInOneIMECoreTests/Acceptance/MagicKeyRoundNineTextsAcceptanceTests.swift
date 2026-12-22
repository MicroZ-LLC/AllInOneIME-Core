import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicKeyRoundNineTextsAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let chineseApp = MagicChordTaker(kind: .app(bundleID: "x"), name: "聚焦")
    static let spotlight = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let chineseHotkey = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "聚焦")
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static func serve() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys.union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
    }

    @Test func theCardTextsInChineseSayTypeAtLineStart() {
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "zh-Hans") == "也可在行首输入 ~")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "@", language: "zh-Hans") == "也可在行首输入 @")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "zh-Hans") == "仍可在行首输入 ~。")
        #expect(MagicKeyText.cardTakenNext(trigger: "#", language: "zh-Hans") == "仍可在行首输入 #。")
        let taken = MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "zh-Hans")
        let next = MagicKeyText.cardTakenNext(trigger: "~", language: "zh-Hans")
        #expect(MagicKeyText.sentences([taken, next], language: "zh-Hans") == "Raycast 占用了 ⌥␣。仍可在行首输入 ~。")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "en") == "~ at line start works too")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "en") == "At line start, ~ still works.")
    }

    @Test func theTraditionalChineseCardTextsFollowSimplified() {
        Self.serve()
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "zh-Hant") == "也可在行首輸入 ~")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "zh-Hant") == "仍可在行首輸入 ~。")
    }

    @Test func traditionalChineseSpacesANameLikeSimplifiedChineseDoes() {
        Self.serve()
        let cases: [(String, String)] = [
            (MagicKeyText.takenBy(Self.chineseHotkey, chord: Self.commandSpace, language: "zh-Hant"), "聚焦佔用了 ⌘␣。"),
            (MagicKeyText.takenBy(Self.raycast, chord: Self.optionSpace, language: "zh-Hant"), "Raycast 佔用了 ⌥␣。"),
            (Self.chineseHotkey.reason(Self.commandSpace, language: "zh-Hant"), "聚焦佔用了 ⌘␣。選「仍然使用」會關閉該快速鍵。"),
            (Self.spotlight.reason(Self.commandSpace, language: "zh-Hant"), "Spotlight 佔用了 ⌘␣。選「仍然使用」會關閉該快速鍵。"),
            (Self.raycast.reason(Self.optionSpace, language: "zh-Hant"), MagicKeyRoundEightCatalogData.hint("Raycast ", language: "zh-Hant")),
            (Self.chineseApp.reason(Self.optionSpace, language: "zh-Hant"), MagicKeyRoundEightCatalogData.hint("聚焦", language: "zh-Hant")),
            (MagicKeyText.cardTakenOff(chord: Self.commandSpace, takers: [Self.chineseHotkey], language: "zh-Hant"),
             "聚焦佔用了 ⌘␣，魔法鍵現在不能用。請點「更換」。"),
            (MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "zh-Hant"),
             "Raycast 佔用了 ⌥␣，魔法鍵現在不能用。請點「更換」。"),
            (MagicKeyText.takenReason(chord: Self.commandSpace, takers: [Self.chineseHotkey], language: "zh-Hant"),
             "聚焦佔用了 ⌘␣。選「仍然使用」會關閉該快速鍵。"),
        ]
        for (found, wanted) in cases { #expect(found == wanted, "found \"\(found)\", wanted \"\(wanted)\"") }
    }

    @Test func simplifiedChineseSpacingIsUnchanged() {
        #expect(Self.chineseHotkey.reason(Self.commandSpace, language: "zh-Hans") == "聚焦占用了 ⌘␣。选「仍然使用」会关闭该快捷键。")
        #expect(Self.raycast.reason(Self.optionSpace, language: "zh-Hans") == "Raycast 可能占用了 ⌥␣。")
        #expect(Self.chineseApp.reason(Self.optionSpace, language: "zh-Hans") == "聚焦可能占用了 ⌥␣。")
    }

    @Test func takenReasonNeedsNoModifier() {
        let text = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [Self.raycast], language: "en")
        #expect(text == "Raycast may use ⌥␣.", "\(text)")
        let reason = Self.raycast.reason(Self.optionSpace, language: "en")
        #expect(reason == text, "\(reason)")
    }

    static let oldHintWords = ["Try ", "试试", "試試", "Probier", "Prueba", "Essayez", "を試して", "써 보세요", "Experimente"]

    @Test(arguments: MagicKeyRoundNineTextsAcceptanceTests.languages)
    func noProblemMessageCarriesAHint(_ language: String) {
        Self.serve()
        for entry in MagicChordReasonHintAcceptanceTests.cases {
            let text = entry.problem.message(entry.chord, language: language)
            for word in Self.oldHintWords { #expect(!text.contains(word), "\(language) \(entry.problem) \(entry.chord.name): \"\(text)\" has \"\(word)\"") }
        }
    }

    @Test func aProblemMessageIsTheReasonAlone() {
        for entry in MagicChordReasonHintAcceptanceTests.cases {
            #expect(entry.problem.message(entry.chord, language: "en") == entry.en, "\(entry.problem) en")
            #expect(entry.problem.message(entry.chord, language: "zh-Hans") == entry.zh, "\(entry.problem) zh")
        }
    }

    @Test func noRoundNineTextHasThreeDotsAndAChineseOneHasNoCurlyQuotes() {
        Self.serve()
        for language in Self.languages {
            let texts = [MagicKeyText.nothingArrived(language: language),
                         MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: language),
                         MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "聚焦", language: language)]
            for text in texts {
                #expect(!text.contains("..."), "\(language): \(text)")
                if language.hasPrefix("zh") { #expect(!text.contains("“") && !text.contains("”"), "\(language): \(text)") }
                if language == "de" { #expect(!text.contains("„ ") && !text.contains(" “"), "\(language): \(text)") }
            }
        }
    }
}
