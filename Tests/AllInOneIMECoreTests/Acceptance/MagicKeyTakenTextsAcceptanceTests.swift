import Foundation
import Testing
@testable import AllInOneIMECore

struct MagicKeyTakenTextsAcceptanceTests {
    static let optionSpace = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let commandSpace = KeyShortcut(keyCode: 0x31, modifiers: .command, name: "⌘Space")
    static let optionF5 = KeyShortcut(keyCode: 0x60, modifiers: .option, name: "⌥F5")
    static let commandF5 = KeyShortcut(keyCode: 0x60, modifiers: .command, name: "⌘F5")

    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")
    static let spotlightEnglish = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "Spotlight")
    static let spotlightChinese = MagicChordTaker(kind: .systemHotkey(ids: [64]), name: "聚焦")
    static let voiceOver = MagicChordTaker(kind: .systemHotkey(ids: [59]), name: "打开或关闭 VoiceOver")
    static let system = MagicChordTaker(kind: .system, name: "")
    static let unknown = MagicChordTaker(kind: .unknownApp, name: "")

    static let others = Cleanup079FalseTextAcceptanceTests.others

    static func serveCatalog() {
        let keys = Set(MagicKeyRoundSevenCatalogData.rows.map(\.key)).union(["e.g. ", "Space"])
        CatalogLookupForTests.serve(keys, in: Set(others))
    }

    @Test func theSentenceRuleJoinsChineseAndJapaneseWithNothingAndTheRestWithASpace() {
        for language in ["zh", "zh-Hans", "zh-Hant", "ja"] {
            #expect(MagicKeyText.sentences(["甲。", "乙。"], language: language) == "甲。乙。", "\(language)")
            #expect(MagicKeyText.sentences(["甲。", "乙。", "丙。"], language: language) == "甲。乙。丙。", "\(language)")
        }
        for language in ["en", "de", "es", "fr", "ko", "pt-BR"] {
            #expect(MagicKeyText.sentences(["One.", "Two."], language: language) == "One. Two.", "\(language)")
            #expect(MagicKeyText.sentences(["One.", "Two.", "Three."], language: language) == "One. Two. Three.", "\(language)")
        }
        #expect(MagicKeyText.sentences(["Only."], language: "en") == "Only.")
        #expect(MagicKeyText.sentences([], language: "en") == "")
    }

    static let takenBy: [(MagicChordTaker, KeyShortcut, String, String)] = [
        (spotlightEnglish, commandSpace, "Spotlight uses ⌘␣.", "Spotlight 占用了 ⌘␣。"),
        (spotlightChinese, commandSpace, "聚焦 uses ⌘␣.", "聚焦占用了 ⌘␣。"),
        (raycast, optionSpace, "Raycast uses ⌥␣.", "Raycast 占用了 ⌥␣。"),
        (voiceOver, commandF5, "打开或关闭 VoiceOver uses ⌘F5.", "打开或关闭 VoiceOver 占用了 ⌘F5。"),
        (system, commandSpace, "macOS uses ⌘␣.", "macOS 占用了 ⌘␣。"),
        (unknown, optionSpace, "Another app uses ⌥␣.", "别的 App 占用了 ⌥␣。"),
        (MagicChordTaker(kind: .app(bundleID: "x"), name: "测试2"), optionF5, "测试2 uses ⌥F5.", "测试2 占用了 ⌥F5。"),
    ]

    @Test func takenByNamesTheTakerThenTheChord() {
        for (taker, chord, english, chinese) in Self.takenBy {
            #expect(MagicKeyText.takenBy(taker, chord: chord, language: "en") == english, "en \(taker.name)")
            #expect(MagicKeyText.takenBy(taker, chord: chord, language: "zh-Hans") == chinese, "zh \(taker.name)")
        }
    }

    @Test func aChineseSpaceSeparatesANameFromChineseOnlyWhereTheNameEndsInAnAsciiLetterOrDigit() {
        let spacing: [(String, String)] = [("聚焦", "聚焦占用了 ⌘␣。"), ("Raycast", "Raycast 占用了 ⌘␣。"),
                                           ("测试2", "测试2 占用了 ⌘␣。"), ("别的App", "别的App 占用了 ⌘␣。"), ("听写", "听写占用了 ⌘␣。")]
        for (name, expected) in spacing {
            let taker = MagicChordTaker(kind: .app(bundleID: "x"), name: name)
            #expect(MagicKeyText.takenBy(taker, chord: Self.commandSpace, language: "zh-Hans") == expected, "\(name)")
        }
    }

    @Test func theReasonOfASystemHotkeySaysUseAnywayTurnsItOff() {
        let english = Self.spotlightEnglish.reason(Self.commandSpace, modifier: nil, language: "en")
        #expect(english == "Spotlight uses ⌘␣. Use anyway turns that Spotlight shortcut off.", "\(english)")
        let chinese = Self.spotlightChinese.reason(Self.commandSpace, modifier: nil, language: "zh-Hans")
        #expect(chinese == "聚焦占用了 ⌘␣。选「仍然使用」会关掉聚焦的这个快捷键。", "\(chinese)")
        let latin = Self.spotlightEnglish.reason(Self.commandSpace, modifier: nil, language: "zh-Hans")
        #expect(latin == "Spotlight 占用了 ⌘␣。选「仍然使用」会关掉 Spotlight 的这个快捷键。", "\(latin)")
        let mixed = Self.voiceOver.reason(Self.commandF5, modifier: nil, language: "zh-Hans")
        #expect(mixed == "打开或关闭 VoiceOver 占用了 ⌘F5。选「仍然使用」会关掉打开或关闭 VoiceOver 的这个快捷键。", "\(mixed)")
    }

    @Test func theReasonOfAnAppSaysWhereToChangeIt() {
        let english = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "en")
        #expect(english == "Raycast uses ⌥␣. Change it in Raycast, or pick another.", "\(english)")
        let chinese = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "zh-Hans")
        #expect(chinese == "Raycast 占用了 ⌥␣。请在 Raycast 里改掉它，或换一个。", "\(chinese)")
    }

    @Test func theReasonOfTheSystemOrAnUnknownAppSaysPickAnother() {
        #expect(Self.system.reason(Self.commandSpace, modifier: nil, language: "en") == "macOS uses ⌘␣. Pick another.")
        #expect(Self.system.reason(Self.commandSpace, modifier: nil, language: "zh-Hans") == "macOS 占用了 ⌘␣。请换一个。")
        #expect(Self.unknown.reason(Self.optionSpace, modifier: nil, language: "en") == "Another app uses ⌥␣. Pick another.")
        #expect(Self.unknown.reason(Self.optionSpace, modifier: nil, language: "zh-Hans") == "别的 App 占用了 ⌥␣。请换一个。")
    }

    @Test func theReasonWithNoChordIsTheOldNothingReachedText() {
        let english = Self.unknown.reason(nil, modifier: .option, language: "en")
        #expect(english == "Nothing reached AllInOneIME: if you pressed a key with ⌥, another app takes that combination first.", "\(english)")
        let chinese = Self.unknown.reason(nil, modifier: .control, language: "zh-Hans")
        #expect(chinese == "AllInOneIME 什么也没收到：如果你按了 ⌃ 加一个键，就是别的 App 先拿走了这个组合。", "\(chinese)")
    }

    @Test func theComposedReasonsOfOtherLanguagesComeFromTheCatalog() {
        Self.serveCatalog()
        let german = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "de")
        #expect(german == "Raycast verwendet ⌥␣. Ändere sie in Raycast oder wähle eine andere.", "\(german)")
        let japanese = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "ja")
        #expect(japanese == "Raycast が ⌥␣ を使っています。Raycast で変更するか、別のものを選んでください。", "\(japanese)")
        let traditional = Self.raycast.reason(Self.optionSpace, modifier: nil, language: "zh-Hant")
        #expect(traditional == "Raycast 佔用了 ⌥␣。請在 Raycast 裡改掉它，或換一個。", "\(traditional)")
        let french = Self.unknown.reason(Self.optionSpace, modifier: nil, language: "fr")
        #expect(french == "Une autre app utilise ⌥␣. Choisissez-en une autre.", "\(french)")
        let hotkey = Self.spotlightEnglish.reason(Self.commandSpace, modifier: nil, language: "de")
        #expect(hotkey == "Spotlight verwendet ⌘␣. „Trotzdem verwenden“ schaltet diesen Kurzbefehl von Spotlight aus.", "\(hotkey)")
        let korean = Self.system.reason(Self.optionSpace, modifier: nil, language: "ko")
        #expect(korean == "macOS에서 ⌥␣ 키를 사용합니다. 다른 키를 고르세요.", "\(korean)")
    }

    @Test func theCardLinePerKindUsesTheRealCharacterAndChord() {
        #expect(MagicKeyText.cardLine(chord: nil, trigger: "~", language: "en") == "Type ~ at line start to open the command panel.")
        #expect(MagicKeyText.cardLine(chord: nil, trigger: "#", language: "en") == "Type # at line start to open the command panel.")
        #expect(MagicKeyText.cardLine(chord: nil, trigger: "~", language: "zh-Hans") == "在行首输入 ~，打开命令面板。")
        #expect(MagicKeyText.cardLine(chord: nil, trigger: "#", language: "zh-Hans") == "在行首输入 #，打开命令面板。")
        #expect(MagicKeyText.cardLine(chord: Self.optionSpace, trigger: "~", language: "en") == "Press ⌥␣ anywhere to open the command panel.")
        #expect(MagicKeyText.cardLine(chord: Self.optionF5, trigger: "#", language: "en") == "Press ⌥F5 anywhere to open the command panel.")
        #expect(MagicKeyText.cardLine(chord: Self.optionSpace, trigger: "~", language: "zh-Hans") == "在任意位置按 ⌥␣，打开命令面板。")
        #expect(MagicKeyText.cardLine(chord: Self.optionF5, trigger: "#", language: "zh-Hans") == "在任意位置按 ⌥F5，打开命令面板。")
    }

    @Test func theCardExampleIsTheTrimmedExistingText() {
        Self.serveCatalog()
        #expect(MagicKeyText.cardExample(language: "en") == "e.g.")
        #expect(MagicKeyText.cardExample(language: "zh-Hans") == "例如")
        #expect(MagicKeyText.cardExample(language: "de") == "z. B.")
        #expect(MagicKeyText.cardExample(language: "ja") == "例：")
        for language in Self.others {
            let catalog = CatalogLookupForTests.tables[language]?["e.g. "] ?? ""
            #expect(!catalog.isEmpty)
            #expect(MagicKeyText.cardExample(language: language) == catalog.trimmingCharacters(in: .whitespacesAndNewlines), "\(language)")
        }
    }

    @Test func theAlsoCharacterTextNamesTheCharacter() {
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "en") == "~ at line start works too")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "#", language: "en") == "# at line start works too")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "zh-Hans") == "行首打 ~ 也行")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "#", language: "zh-Hans") == "行首打 # 也行")
    }

    @Test func theTakenCardSaysWhoTakesItInOnePrimaryTextAndThenWhatToDo() {
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "en") == "Raycast uses ⌥␣.")
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.raycast], language: "zh-Hans") == "Raycast 占用了 ⌥␣。")
        #expect(MagicKeyText.cardTaken(chord: Self.commandSpace, takers: [Self.spotlightChinese], language: "zh-Hans") == "聚焦占用了 ⌘␣。")
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.unknown], language: "en") == "Another app uses ⌥␣.")
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: [Self.system], language: "zh-Hans") == "macOS 占用了 ⌥␣。")
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "en") == "~ still works at line start.")
        #expect(MagicKeyText.cardTakenNext(trigger: "#", language: "zh-Hans") == "行首打 # 仍可用。")
        #expect(MagicKeyText.cardTakenNext(trigger: nil, language: "en") == "Click Change.")
        #expect(MagicKeyText.cardTakenNext(trigger: nil, language: "zh-Hans") == "请点「更换」。")
    }

    @Test func severalTakersAreJoinedByTheSentenceRule() {
        let takers = [Self.raycast, Self.system]
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: takers, language: "en") == "Raycast uses ⌥␣. macOS uses ⌥␣.")
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: takers, language: "zh-Hans") == "Raycast 占用了 ⌥␣。macOS 占用了 ⌥␣。")
        Self.serveCatalog()
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: takers, language: "ja")
                == "Raycast が ⌥␣ を使っています。macOS が ⌥␣ を使っています。")
        #expect(MagicKeyText.cardTaken(chord: Self.optionSpace, takers: takers, language: "de") == "Raycast verwendet ⌥␣. macOS verwendet ⌥␣.")
    }

    @Test func theTakenCardInOtherLanguagesComesFromTheCatalog() {
        Self.serveCatalog()
        #expect(MagicKeyText.cardTakenNext(trigger: "~", language: "de") == "~ am Zeilenanfang funktioniert weiterhin.")
        #expect(MagicKeyText.cardTakenNext(trigger: nil, language: "fr") == "Cliquez sur «\u{00A0}Changer\u{00A0}».")
        #expect(MagicKeyText.cardTakenNext(trigger: nil, language: "de") == "Klicke auf „Ändern“.")
        #expect(MagicKeyText.cardLine(chord: nil, trigger: "~", language: "ja") == "行頭で ~ を入力すると、コマンドパネルが開きます。")
        #expect(MagicKeyText.cardLine(chord: Self.optionSpace, trigger: "~", language: "fr")
                == "Appuyez sur ⌥␣ n’importe où pour ouvrir le panneau des commandes.")
        #expect(MagicKeyText.cardAlsoCharacter(trigger: "~", language: "ko") == "줄 시작의 ~ 키도 됩니다")
    }

    static let bannedWords = ["⌥Space", "⌘Space", "空格", "Leertaste", "スペース", "空白鍵", "Espace", "聚焦（Spotlight）"]
    static let languages = ["en", "zh-Hans", "zh-Hant", "de", "es", "fr", "ja", "ko", "pt-BR"]

    static func chordTexts(language: String) -> [String] {
        let chords = [optionSpace, commandSpace]
        let takers = [raycast, spotlightEnglish, system, unknown]
        var texts: [String] = []
        for chord in chords {
            texts += [MagicKeyText.cardLine(chord: chord, trigger: "~", language: language)]
            texts += [MagicKeyText.cardTaken(chord: chord, takers: takers, language: language)]
            texts += takers.map { $0.reason(chord, modifier: nil, language: language) }
            texts += takers.map { MagicKeyText.takenBy($0, chord: chord, language: language) }
            texts += [MagicKeyText.weekHint(chord: chord, language: language),
                      MagicKeyText.customCommandsFooter(chord: chord, language: language),
                      MagicKeyText.commandsSummary(languages: "A, B", chord: chord, language: language),
                      MagicKeyText.turnOffFailed(chord: chord, names: "Spotlight", language: language)]
            texts += takers.map { MagicKeyText.savedGuidance(chord: chord, taker: $0, language: language) }
        }
        return texts
    }

    @Test(arguments: MagicKeyTakenTextsAcceptanceTests.languages)
    func noTextThatNamesASpaceChordSaysSpaceInWords(_ language: String) {
        Self.serveCatalog()
        let problems: [(MagicChordProblem, KeyShortcut)] = [
            (.noModifier, KeyShortcut(keyCode: 0x31, modifiers: [], name: "Space")),
            (.twoModifiers, KeyShortcut(keyCode: 0x31, modifiers: [.option, .command], name: "⌥⌘Space")),
            (.shiftTypes, KeyShortcut(keyCode: 0x31, modifiers: .shift, name: "⇧Space")),
            (.actionKey, MagicChord.recommended),
        ]
        var texts = Self.chordTexts(language: language)
        for (problem, chord) in problems {
            texts.append(problem.message(chord, language: language))
            texts.append(problem.message(chord, language: language, suggesting: MagicChord.recommended))
        }
        for text in texts {
            #expect(text.contains("␣") || !text.contains("Space"), "\(language): \(text)")
            for word in Self.bannedWords { #expect(!text.contains(word), "\(language) says \"\(word)\": \(text)") }
            if language == "de" { #expect(!text.contains("„ ") && !text.contains(" “"), "\(language): \(text)") }
        }
    }

    @Test(arguments: MagicKeyTakenTextsAcceptanceTests.languages)
    func thePinyinFooterShowsTheOpenBox(_ language: String) {
        Self.serveCatalog()
        #expect(MagicKeyText.pinyinFooter(chord: Self.optionSpace, language: language).contains("⌥␣"), "\(language)")
        #expect(!MagicKeyText.pinyinFooter(chord: Self.optionSpace, language: language).contains("⌥Space"), "\(language)")
    }
}
