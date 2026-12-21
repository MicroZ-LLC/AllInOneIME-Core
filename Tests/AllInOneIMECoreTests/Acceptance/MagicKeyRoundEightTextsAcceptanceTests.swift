import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct MagicKeyRoundEightTextsAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let commandTab = KeyShortcut(keyCode: 0x30, modifiers: .command, name: "⌘⇥")
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let alfred = MagicChordTaker(kind: .app(bundleID: "com.runningwithcrayons.Alfred"), name: "Alfred")
    static let spotlightEnglish = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let spotlightChinese = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "聚焦")
    static let system = MagicChordTaker(kind: .system, name: "")
    static let unknown = MagicChordTaker(kind: .unknownApp, name: "")

    static func serve() {
        CatalogLookupForTests.serve(MagicKeyRoundEightCatalogData.servedKeys.union(["Space"]), in: Set(Cleanup079FalseTextAcceptanceTests.others))
    }

    @Test func takerReasonsInEnglishAndChinese() {
        let cases: [(MagicChordTaker, KeyShortcut, String, String)] = [
            (Self.spotlightEnglish, Self.commandSpace, "Spotlight uses ⌘␣. “Use anyway” turns that shortcut off.",
             "Spotlight 占用了 ⌘␣。选「仍然使用」会关闭该快捷键。"),
            (Self.spotlightChinese, Self.commandSpace, "聚焦 uses ⌘␣. “Use anyway” turns that shortcut off.", "聚焦占用了 ⌘␣。选「仍然使用」会关闭该快捷键。"),
            (Self.raycast, Self.optionSpace, "Raycast uses ⌥␣. Change it in Raycast, or pick another.", "Raycast 占用了 ⌥␣。请在 Raycast 里改掉，或换一个。"),
            (Self.alfred, Self.optionSpace, "Alfred uses ⌥␣. Change it in Alfred, or pick another.", "Alfred 占用了 ⌥␣。请在 Alfred 里改掉，或换一个。"),
            (Self.system, Self.commandTab, "macOS uses ⌘⇥. Pick another.", "macOS 占用了 ⌘⇥。请换一个。"),
            (Self.unknown, Self.optionSpace, "Another app uses ⌥␣. Pick another.", "别的 App 占用了 ⌥␣。请换一个。"),
        ]
        for (taker, chord, english, chinese) in cases {
            #expect(taker.reason(chord, modifier: nil, language: "en") == english, "en \(taker.name)")
            #expect(taker.reason(chord, modifier: nil, language: "zh-Hans") == chinese, "zh \(taker.name)")
        }
    }

    @Test func aChineseAppNameGetsNoSpacesInTheChangeItSentence() {
        let app = MagicChordTaker(kind: .app(bundleID: "x"), name: "聚焦")
        #expect(app.reason(Self.optionSpace, modifier: nil, language: "zh-Hans") == "聚焦占用了 ⌥␣。请在聚焦里改掉，或换一个。")
    }

    @Test func nothingArrivedNamesTheModifier() {
        #expect(Self.unknown.reason(nil, modifier: .option, language: "en") == "Nothing arrived: another app took that ⌥ combination first.")
        #expect(Self.unknown.reason(nil, modifier: .option, language: "zh-Hans") == "什么也没收到：别的 App 先拿走了这个 ⌥ 组合。")
        #expect(Self.unknown.reason(nil, modifier: .command, language: "en") == "Nothing arrived: another app took that ⌘ combination first.")
    }

    @Test func turnOffFailedIsShort() {
        let english = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "en")
        #expect(english == "Saved, but Spotlight still uses ⌘␣.", "\(english)")
        let chinese = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "聚焦", language: "zh-Hans")
        #expect(chinese == "已保存，但聚焦仍占用 ⌘␣。", "\(chinese)")
        let latin = MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "zh-Hans")
        #expect(latin == "已保存，但 Spotlight 仍占用 ⌘␣。", "\(latin)")
    }

    @Test func theTakenCardTextsSayWhatStillWorksOrWhatToClick() {
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "en") == "Raycast uses ⌥␣.")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "en") == "At line start, ~ still works.")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "zh-Hans") == "行首打 ~ 仍可用。")
        #expect(MagicKeyText.cardTakenNext(trigger: "#", language: "zh-Hans") == "行首打 # 仍可用。")
        let off = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "en")
        #expect(off == "Raycast uses ⌥␣, so the magic key doesn't work. Click Change.", "\(off)")
        let offZh = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "zh-Hans")
        #expect(offZh == "Raycast 占用了 ⌥␣，魔法键现在不能用。请点「更换」。", "\(offZh)")
        let spotlight = MagicKeyText.cardTakenOff(chord: Self.commandSpace, takers: [Self.spotlightChinese], language: "zh-Hans")
        #expect(spotlight == "聚焦占用了 ⌘␣，魔法键现在不能用。请点「更换」。", "\(spotlight)")
    }

    @Test func theTakenOffTextNamesTheFirstTakerOrAnotherApp() {
        let two = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.alfred, Self.raycast], language: "en")
        #expect(two == "Alfred uses ⌥␣, so the magic key doesn't work. Click Change.", "\(two)")
        let none = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [], language: "en")
        #expect(none == "Another app uses ⌥␣, so the magic key doesn't work. Click Change.", "\(none)")
        let noneZh = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [], language: "zh-Hans")
        #expect(noneZh == "别的 App 占用了 ⌥␣，魔法键现在不能用。请点「更换」。", "\(noneZh)")
        let system = MagicKeyText.cardTakenOff(chord: Self.commandTab, takers: [Self.system], language: "en")
        #expect(system == "macOS uses ⌘⇥, so the magic key doesn't work. Click Change.", "\(system)")
    }

    @Test func theCardTakenTextOnIsTheTakenTextThenTheNextTextBySentenceRule() {
        let taken = MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "en")
        let next = MagicKeyText.cardTakenNext(trigger: "~", language: "en")
        #expect(MagicKeyText.sentences([taken, next], language: "en") == "Raycast uses ⌥␣. At line start, ~ still works.")
        let takenZh = MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "zh-Hans")
        let nextZh = MagicKeyText.cardTakenNext(trigger: "~", language: "zh-Hans")
        #expect(MagicKeyText.sentences([takenZh, nextZh], language: "zh-Hans") == "Raycast 占用了 ⌥␣。行首打 ~ 仍可用。")
    }

    @Test func theRefusedCharactersUseChineseQuotesAndTheOrList() {
        let cases: [(Config.CommandTriggerProblem, String, String, String)] = [
            (.notASymbol, "a", "“a” can't be used. Type a symbol, for example ~, ! or @.", "「a」不能用。请输入符号，如 ~、! 或 @。"),
            (.typingSymbol("-"), "-", "“-” is needed for typing. Type another symbol, for example ~, ! or @.", "「-」打字时要用。请输入别的符号，如 ~、! 或 @。"),
            (.notOffered("|"), "|", "“|” can't be used any more. Type another symbol, for example ~, ! or @.", "「|」不能再用了。请输入别的符号，如 ~、! 或 @。"),
        ]
        for (problem, typed, english, chinese) in cases {
            #expect(problem.message(typed: typed, language: "en") == english, "en \(typed)")
            #expect(problem.message(typed: typed, language: "zh-Hans") == chinese, "zh \(typed)")
        }
    }

    @Test func theControlLetterReasonIsShorter() {
        let controlA = KeyShortcut(keyCode: 0x00, modifiers: .control, name: "⌃A")
        #expect(MagicChordProblem.editingKey.message(controlA, language: "en") == "⌃A edits text and controls terminals.")
        #expect(MagicChordProblem.editingKey.message(controlA, language: "zh-Hans") == "⌃A 用于编辑文本和终端。")
        #expect(MagicChordProblem.editingKey.message(controlA, language: "en", suggesting: MagicChord.recommended)
                == "⌃A edits text and controls terminals. Try ⌥␣.")
    }

    @Test func theDecisionTextsOfGermanAndJapaneseComeFromTheCatalog() {
        Self.serve()
        #expect(Self.spotlightEnglish.reason(Self.commandSpace, modifier: nil, language: "de") == "Spotlight nutzt ⌘␣. „Trotzdem verwenden“ schaltet das ab.")
        #expect(Self.spotlightEnglish.reason(Self.commandSpace, modifier: nil, language: "ja") == "Spotlight が ⌘␣ を使用中。「このまま使う」でオフになります。")
        #expect(Self.raycast.reason(Self.optionSpace, modifier: nil, language: "ja") == "⌥␣ は Raycast が使用中。Raycast で変えるか、別のキーにしてください。")
        #expect(Self.raycast.reason(Self.optionSpace, modifier: nil, language: "de") == "Raycast nutzt ⌥␣. Ändere das in Raycast oder wähle eine andere.")
        #expect(Self.unknown.reason(nil, modifier: .option, language: "de") == "Nichts kam an: Eine andere App fängt diese ⌥-Kombination ab.")
        #expect(Self.unknown.reason(nil, modifier: .option, language: "fr") == "Rien n’est arrivé\u{00A0}: une autre app a pris cette combinaison ⌥.")
    }

    @Test func theOtherLanguagesOfTheCardAndTurnOffTextsAreTheCatalogsWithTheValuesFilledIn() {
        Self.serve()
        let off = MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "fr")
        #expect(off == "Raycast utilise ⌥␣\u{00A0}: touche inactive. Cliquez «\u{00A0}Changer\u{00A0}».", "\(off)")
        #expect(MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "de")
                == "Raycast nutzt ⌥␣, so geht die Taste nicht. Klicke „Ändern“.")
        #expect(MagicKeyText.cardTakenOff(chord: Self.optionSpace, takers: [Self.raycast], language: "ja")
                == "Raycast が ⌥␣ を使用中のため使えません。「変更」で直せます。")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "de") == "Am Zeilenanfang geht ~ weiterhin.")
        #expect(MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "de") == "Gespeichert, aber Spotlight nutzt ⌘␣ weiterhin.")
        #expect(MagicKeyText.turnOffFailed(chord: Self.commandSpace, names: "Spotlight", language: "ja") == "保存しましたが、Spotlight がまだ ⌘␣ を使用中です。")
    }

    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static func everyText(language: String) -> [String] {
        let chords = [optionSpace, commandSpace, commandTab]
        let takers = [raycast, alfred, spotlightEnglish, spotlightChinese, system, unknown]
        let problems: [(MagicChordProblem, KeyShortcut)] = [
            (.notAKey, KeyShortcut(keyCode: 0x3A, modifiers: .option, name: "⌥")), (.noModifier, KeyShortcut(keyCode: 0x26, modifiers: [], name: "J")),
            (.twoModifiers, KeyShortcut(keyCode: 0x26, modifiers: [.control, .option, .command], name: "⌃⌥⌘J")),
            (.editingKey, KeyShortcut(keyCode: 0x00, modifiers: .control, name: "⌃A")), (.optionTypes, KeyShortcut(keyCode: 0x0E, modifiers: .option, name: "⌥E")),
            (.menuShortcut, KeyShortcut(keyCode: 0x26, modifiers: .command, name: "⌘J")), (.actionKey, optionSpace),
        ]
        var texts: [String] = []
        for chord in chords {
            texts += takers.map { $0.reason(chord, modifier: nil, language: language) }
            texts += [MagicKeyText.cardTakenOff(chord: chord, takers: takers, language: language), MagicKeyText.cardTaken(chord: chord, takers: takers, language: language),
                      MagicKeyText.turnOffFailed(chord: chord, names: "Spotlight", language: language)]
        }
        for modifier in [Key.ModifierKind.option, .control, .command] { texts.append(unknown.reason(nil, modifier: modifier, language: language)) }
        for (problem, chord) in problems {
            texts.append(problem.message(chord, language: language))
            texts.append(problem.message(chord, language: language, suggesting: MagicChord.recommended))
        }
        texts.append(MagicKeyText.cardTakenNext(trigger: "~", language: language))
        let triggers: [Config.CommandTriggerProblem] = [.notASymbol, .typingSymbol("-"), .notOffered("|")]
        texts += triggers.map { $0.message(typed: "a", language: language) }
        return texts
    }

    @Test(arguments: MagicKeyRoundEightTextsAcceptanceTests.languages)
    func noMagicKeyTextHasThreeDots(_ language: String) {
        Self.serve()
        for text in Self.everyText(language: language) { #expect(!text.contains("..."), "\(language): \(text)") }
    }

    @Test(arguments: ["zh-Hans", "zh-Hant"])
    func noChineseMagicKeyTextHasCurlyQuotes(_ language: String) {
        Self.serve()
        for text in Self.everyText(language: language) { #expect(!text.contains("“") && !text.contains("”"), "\(language): \(text)") }
    }

    @Test(arguments: ["zh-Hans", "zh-Hant"])
    func theChineseTextsOfTheThreeRefusedCharactersUseCornerQuotes(_ language: String) {
        Self.serve()
        let problems: [Config.CommandTriggerProblem] = [.notASymbol, .typingSymbol("-"), .notOffered("|")]
        for problem in problems {
            let text = problem.message(typed: "x", language: language)
            #expect(text.hasPrefix("「x」"), "\(language): \(text)")
        }
    }
}
