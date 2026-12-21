import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct MagicKeyTextAcceptanceTests {
    static let chord = KeyShortcut(keyCode: 0x31, modifiers: .option, name: "⌥Space")
    static let raycast = MagicChordTaker(kind: .app(bundleID: "com.raycast.macos"), name: "Raycast")

    static func host(chord: KeyShortcut?) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.commandTrigger = "~"
        config.magicChord = chord
        config.setOrder([Language.chinese, .english])
        let settled = config
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settled })
        services.levelOne = { .engine(engine) }
        let host = FakeHost(services: services)
        host.focus()
        return host
    }

    static func hint(_ language: String) -> String? {
        UIText.$scopedCommandTrigger.withValue("@") {
            WeekStatsText(WeekStats(salt: Data(repeating: 0x5A, count: 32)).snapshot(for: .current), language: language).commandHint
        }
    }

    static func withChord<T>(_ chord: KeyShortcut?, _ body: () -> T) -> T {
        let before = UIText.magicChord
        UIText.magicChord = chord
        defer { UIText.magicChord = before }
        return body()
    }

    @Test func cardNotesPerKind() {
        #expect(MagicKeyText.cardNote(chord: nil, language: "en") == "Typed at the start of a line, it opens the commands.")
        #expect(MagicKeyText.cardNote(chord: nil, language: "zh-Hans") == "行首打它，打开命令。")
        #expect(MagicKeyText.cardNote(chord: Self.chord, language: "en") == "Pressed anywhere, it opens the commands.")
        #expect(MagicKeyText.cardNote(chord: Self.chord, language: "zh-Hans") == "在哪里按都能打开命令。")
    }

    @Test func withoutAChordTheTextsAreTodays() async {
        await withInterfaceLanguage("en") {
            Self.withChord(nil) {
                let host = Self.host(chord: nil)
                host.type("nihao")
                #expect(host.panel?.footer == "Space picks · type ~ first for commands", "\(host.panel?.footer ?? "no footer")")
                #expect(Self.hint("en") == "Type @ at the start of a line to see every command", "\(Self.hint("en") ?? "none")")
                #expect(Self.hint("zh-Hans") == "在行首打 @，可以看到全部命令", "\(Self.hint("zh-Hans") ?? "none")")
            }
        }
    }

    @Test func withAChordTheTextsShowIt() {
        #expect(MagicKeyText.weekHint(chord: Self.chord, language: "en") == "Press ⌥Space to see every command")
        #expect(MagicKeyText.weekHint(chord: Self.chord, language: "zh-Hans") == "按 ⌥空格，可以看到全部命令")
        #expect(MagicKeyText.pinyinFooter(chord: Self.chord, language: "en") == "Space picks · ⌥Space for commands")
        #expect(MagicKeyText.pinyinFooter(chord: Self.chord, language: "zh-Hans") == "空格 选词 · ⌥空格 用命令")
        #expect(MagicKeyText.customCommandsFooter(chord: Self.chord, language: "en")
                == "Once saved, press ⌥Space in any text field and type its name, like improve.")
        #expect(MagicKeyText.customCommandsFooter(chord: Self.chord, language: "zh-Hans")
                == "保存后，在任意输入框按 ⌥空格 再打名字就能用，和 improve 一样。")
        #expect(MagicKeyText.commandsSummary(languages: "Chinese, English", chord: Self.chord, language: "en")
                == "A regular input method: Chinese, English. For everything else, press ⌥Space and say what you want.")
        #expect(MagicKeyText.commandsSummary(languages: "中文、英文", chord: Self.chord, language: "zh-Hans")
                == "平时就是普通输入法：中文、英文。别的事，按 ⌥空格，再打你想做的事。")
    }

    @Test func theWarningNamesTheTakerAndTheCharacter() {
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: [Self.raycast], trigger: "~", language: "en")
                == "Right now ⌥Space doesn't reach AllInOneIME (Raycast). ~ still opens the commands at the start of a line.")
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: [Self.raycast], trigger: "~", language: "zh-Hans")
                == "现在 ⌥空格 到不了 AllInOneIME（Raycast）。在行首打 ~ 照样能打开命令。")
        let unknown = [MagicChordTaker(kind: .unknownApp, name: "")]
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: unknown, trigger: "~", language: "en")
                == "Right now ⌥Space doesn't reach AllInOneIME (another app). ~ still opens the commands at the start of a line.")
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: unknown, trigger: "~", language: "zh-Hans")
                == "现在 ⌥空格 到不了 AllInOneIME（别的 App）。在行首打 ~ 照样能打开命令。")
        let system = [MagicChordTaker(kind: .system, name: "")]
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: system, trigger: "~", language: "en")
                == "Right now ⌥Space doesn't reach AllInOneIME (macOS). ~ still opens the commands at the start of a line.")
    }

    @Test func theWarningWhenTheCharacterIsNoneSaysNoCharacterOpensTheCommands() {
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: [Self.raycast], trigger: nil, language: "en")
                == "Right now ⌥Space doesn't reach AllInOneIME (Raycast), and no character opens the commands: click Change to pick a character or another key combination.")
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: [Self.raycast], trigger: nil, language: "zh-Hans")
                == "现在 ⌥空格 到不了 AllInOneIME（Raycast），也没有字符能打开命令：请点「更换」，选一个字符或别的组合键。")
        let unknown = [MagicChordTaker(kind: .unknownApp, name: "")]
        #expect(MagicKeyText.cardWarning(chord: Self.chord, takers: unknown, trigger: nil, language: "en")
                == "Right now ⌥Space doesn't reach AllInOneIME (another app), and no character opens the commands: click Change to pick a character or another key combination.")
    }

    @Test func savedGuidanceNamesWhereToChangeIt() {
        let app = MagicKeyText.savedGuidance(chord: Self.chord, taker: Self.raycast, language: "en")
        #expect(app == "Saved. ⌥Space works once Raycast lets go of it: in Raycast, Settings → General → Raycast Hotkey.", "\(app)")
        let unknown = MagicKeyText.savedGuidance(chord: Self.chord, taker: MagicChordTaker(kind: .unknownApp, name: ""), language: "en")
        #expect(unknown == "Saved. ⌥Space works once the app that takes it lets go of it.", "\(unknown)")
        let system = MagicKeyText.savedGuidance(chord: Self.chord, taker: MagicChordTaker(kind: .system, name: ""), language: "en")
        #expect(system == "Saved. Turn it off in System Settings → Keyboard → Keyboard Shortcuts, and ⌥Space works.", "\(system)")
        let failed = MagicKeyText.turnOffFailed(chord: Self.chord, names: "Spotlight", language: "en")
        #expect(failed == "Saved, but Spotlight's ⌥Space couldn't be turned off: turn it off in System Settings → Keyboard → Keyboard Shortcuts.",
                "\(failed)")
        let failedZh = MagicKeyText.turnOffFailed(chord: Self.chord, names: "聚焦（Spotlight）", language: "zh-Hans")
        #expect(failedZh == "已保存，但没能关闭「聚焦（Spotlight）」的 ⌥空格：请在「系统设置 → 键盘 → 键盘快捷键」里关闭。", "\(failedZh)")
    }

    @Test func thePanelFooterShowsTheChord() async {
        await withInterfaceLanguage("en") {
            Self.withChord(nil) {
                let host = Self.host(chord: Self.chord)
                host.type("nihao")
                #expect(host.panel?.footer == "Space picks · ⌥Space for commands", "\(host.panel?.footer ?? "no footer")")
            }
        }
    }

    @Test func theWeekHintShowsTheChord() async {
        await withInterfaceLanguage("en") {
            Self.withChord(Self.chord) {
                #expect(Self.hint("en") == "Press ⌥Space to see every command", "\(Self.hint("en") ?? "none")")
                #expect(Self.hint("zh-Hans") == "按 ⌥空格，可以看到全部命令", "\(Self.hint("zh-Hans") ?? "none")")
            }
        }
    }

    static let newTexts = [
        "Typed at the start of a line, it opens the commands.",
        "Pressed anywhere, it opens the commands.",
        "Right now %@ doesn't reach AllInOneIME (%@). %@ still opens the commands at the start of a line.",
        "Press %@ to see every command",
        "Space picks · %@ for commands",
        "Once saved, press %@ in any text field and type its name, like improve.",
        "A regular input method: %@. For everything else, press %@ and say what you want.",
        "%@ belongs to %@ in macOS: it never reaches an input method.",
        "%@ is a macOS keyboard shortcut: it never reaches an input method.",
        "%@ belongs to %@: it never reaches an input method.",
        "%@ didn't reach AllInOneIME: another app takes it first.",
        "Nothing reached AllInOneIME: if you pressed a key with %@, another app takes that combination first.",
        "Saved. %@ works once %@ lets go of it: in %@, %@.",
        "Saved. %@ works once the app that takes it lets go of it.",
        "Saved. Turn it off in System Settings → Keyboard → Keyboard Shortcuts, and %@ works.",
        "Saved, but %@'s %@ couldn't be turned off: turn it off in System Settings → Keyboard → Keyboard Shortcuts.",
        "Hold one modifier and press one key, like ⌥Space.",
        "Esc gives the keys back in every panel, so it can't open the commands.",
        "A key alone is needed for typing: use ⌃ with a letter, or ⌥Space.",
        "Use one modifier with one key, like ⌥Space; %@ has more.",
        "%@ moves or edits text: use ⌃ with a letter, or ⌥Space.",
        "%@ types text (capitals, symbols): it would stop you typing it.",
        "%@ opens clipboard history (paste anywhere).",
        "%@ is a key of AllInOneIME's panels.",
        "Right now %@ doesn't reach AllInOneIME (%@), and no character opens the commands: click Change to pick a character or another key combination.",
        "Apps use ⌘ with letters for their menu shortcuts, so %@ can't open the commands.",
        "%@ switches apps in macOS: it never reaches an input method.",
        "%@ is your action key (Settings → More Settings → Input and keys).",
        "⌥ with a letter, digit or symbol types characters (for example accents).",
    ]

    @Test func theCatalogHoldsTheNewTextsInEveryLanguage() throws {
        let strings = try Cleanup079FalseTextAcceptanceTests.strings()
        for english in Self.newTexts {
            let entry = Cleanup079FalseTextAcceptanceTests.entry(english, in: strings)
            #expect(entry != nil, "no live catalog entry \"\(english)\"")
            guard let entry else { continue }
            #expect(!(entry["comment"] as? String ?? "").isEmpty, "\"\(english)\" has no Chinese")
            let translated = Cleanup079FalseTextAcceptanceTests.translations(entry)
            for language in Cleanup079FalseTextAcceptanceTests.others {
                #expect(!(translated[language] ?? "").isEmpty, "\(language): \"\(english)\" has no translation")
            }
        }
    }
}
