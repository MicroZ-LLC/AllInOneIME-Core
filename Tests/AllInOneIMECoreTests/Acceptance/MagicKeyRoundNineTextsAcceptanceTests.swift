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

    @Test func nothingArrivedSaysOnlyWhatWeKnowInEnglishAndChinese() {
        let english = MagicKeyText.nothingArrived(language: "en")
        #expect(english == "That key combination didn't arrive. Another app may be using it.", "\(english)")
        let chinese = MagicKeyText.nothingArrived(language: "zh-Hans")
        #expect(chinese == "没有收到这个组合键。可能被别的 App 占用了。", "\(chinese)")
    }

    @Test func nothingArrivedInEveryOtherLanguageIsTheCatalogsText() {
        Self.serve()
        for row in MagicKeyRoundNineCatalogData.rows.prefix(1) {
            for (language, text) in row.translations.sorted(by: { $0.key < $1.key }) {
                let found = MagicKeyText.nothingArrived(language: language)
                #expect(found == text, "\(language): found \"\(found)\", wanted \"\(text)\"")
            }
        }
    }

    @Test func turnOffFailedNamesTheRealTakersAndTheChord() {
        let english = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "en")
        #expect(english == "Saved. Turn off Spotlight's ⌘␣ in System Settings.", "\(english)")
        let chinese = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "聚焦", language: "zh-Hans")
        #expect(chinese == "已保存。请在系统设置里关掉聚焦的 ⌘␣。", "\(chinese)")
        let latin = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "zh-Hans")
        #expect(latin == "已保存。请在系统设置里关掉 Spotlight 的 ⌘␣。", "\(latin)")
        let other = MagicKeyText.turnOffFailed(chord: Self.optionSpace, names: "Alfred, Raycast", language: "en")
        #expect(other == "Saved. Turn off Alfred, Raycast's ⌥␣ in System Settings.", "\(other)")
    }

    @Test func turnOffFailedInTheOtherLanguagesIsTheCatalogsTextWithTheValuesFilledIn() {
        Self.serve()
        let expected: [String: String] = [
            "zh-Hant": "已儲存。請在系統設定裡關掉 Spotlight 的 ⌘␣。",
            "de": "Gespeichert. Schalte Spotlight ⌘␣ in den Systemeinstellungen aus.",
            "es": "Guardado. Desactiva ⌘␣ de Spotlight en Ajustes del Sistema.",
            "fr": "Enregistré. Désactivez ⌘␣ de Spotlight dans Réglages Système.",
            "ja": "保存しました。システム設定で Spotlight の ⌘␣ をオフにしてください。",
            "ko": "저장했습니다. 시스템 설정에서 Spotlight의 ⌘␣ 키를 끄세요.",
            "pt-BR": "Salvo. Desative ⌘␣ de Spotlight nos Ajustes do Sistema.",
        ]
        for (language, text) in expected.sorted(by: { $0.key < $1.key }) {
            let found = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: language)
            #expect(found == text, "\(language): found \"\(found)\", wanted \"\(text)\"")
        }
        let chinese = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "聚焦", language: "zh-Hant")
        #expect(chinese == "已儲存。請在系統設定裡關掉聚焦的 ⌘␣。", "\(chinese)")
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
            (Self.raycast.reason(Self.optionSpace, language: "zh-Hant"), "Raycast 佔用了 ⌥␣。請在 Raycast 裡改掉，或換一個。"),
            (Self.chineseApp.reason(Self.optionSpace, language: "zh-Hant"), "聚焦佔用了 ⌥␣。請在聚焦裡改掉，或換一個。"),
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
        #expect(Self.raycast.reason(Self.optionSpace, language: "zh-Hans") == "Raycast 占用了 ⌥␣。请在 Raycast 里改掉，或换一个。")
        #expect(Self.chineseApp.reason(Self.optionSpace, language: "zh-Hans") == "聚焦占用了 ⌥␣。请在聚焦里改掉，或换一个。")
    }

    @Test func takenReasonNeedsNoModifier() {
        let text = MagicKeyText.takenReason(chord: Self.optionSpace, takers: [Self.raycast], language: "en")
        #expect(text == "Raycast uses ⌥␣. Change it in Raycast, or pick another.", "\(text)")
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
