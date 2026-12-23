import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct PinyinSchemeOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    private static func field(typing scheme: PinyinScheme, start: Language = .chinese) -> (rig: Rig, field: FakeHost) {
        let rig = Rig(start: start, languages: Rig.all)
        rig.world.config.pinyinScheme = scheme.setting
        return (rig, rig.field())
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func theRestOfAnOpenDraftIsTypedInTheSchemeOfTheUser(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme)
            Rig.type("@translate \(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate 你好", "before the restart: \(field.composer.draft)")
            rig.restart(restart, in: field)
            Rig.type("\(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate 你好你好", "\(field.composer.draft)")
            field.press(FakeHost.escape)
            Rig.expect(.chinese, in: field, "after the draft")
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func whatIsTypedInTheMiddleOfAnOpenDraftGoesInAtTheCaret(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme)
            Rig.type("@translate \(scheme.nihao) ", in: field)
            field.press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
            rig.restart(restart, in: field)
            Rig.type("\(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate 你你好好", "\(field.composer.draft)")
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.withoutKeys)
    func theRestOfADraftKeptWhileTheFieldIsLeftIsTypedInTheSchemeOfTheUser(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme)
            Rig.type("@translate \(scheme.nihao) ", in: field)
            field.press(KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}"))
            field.send(.blur)
            #expect(field.session.keepsDraft)
            rig.restart(restart, in: field)
            rig.enter(field)
            #expect(field.composer.draft == "@translate 你好", "\(field.composer.draft)")
            Rig.type("\(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate 你你好好" && field.document.isEmpty, "\(field.composer.draft)")
        }
    }

    @Test(arguments: [false, true], EngineRestart.withoutKeys)
    func aSchemeChosenInSettingsCountsForTheRestOfTheDraft(theFieldIsLeft: Bool, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (before, now) in [(PinyinScheme.full, PinyinScheme.xiaohe), (.xiaohe, .full), (.wubi, .zhuyin), (.microsoft, .quick)] {
                let (rig, field) = Self.field(typing: before)
                Rig.type("@translate \(before.nihao) ", in: field)
                if theFieldIsLeft { field.send(.blur) }
                rig.restart(restart, in: field) { rig.world.config.pinyinScheme = now.setting }
                if theFieldIsLeft { rig.enter(field) }
                Rig.type("\(now.nihao) ", in: field)
                #expect(field.composer.draft == "@translate 你好你好", "\(before) before, \(now) now: \(field.composer.draft)")
            }
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func theDraftStaysInItsInputInEveryScheme(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.chinese, .korean), (.hindi, .chinese), (.chinese, .hindi)] {
                let (rig, field) = Self.field(typing: scheme, start: start)
                rig.choose(chosen, in: field)
                let (keys, text) = Rig.sample(chosen, in: scheme)
                Rig.type("@translate " + keys, in: field)
                rig.restart(restart, in: field)
                Rig.type(keys, in: field)
                #expect(field.composer.draft == "@translate " + text + text, "\(chosen), start \(start): \(field.composer.draft)")
                field.press(FakeHost.escape)
                Rig.expect(chosen, in: field, "after the draft, in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func aCommandThatTakesLettersTakesThemInEveryScheme(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme)
            Rig.type("@open wo", in: field)
            rig.restart(restart, in: field)
            Rig.type("rd", in: field)
            #expect(field.composer.draft == "@open word", "\(field.composer.draft)")
            field.press(FakeHost.escape)
            Rig.expect(.chinese, in: field, "after the command")
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func theCandidatesBesideTheCommandsAreThoseOfTheScheme(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for restarts in [false, true] {
                let (rig, field) = Self.field(typing: scheme)
                field.press(FakeHost.at)
                if restarts { rig.restart(restart, in: field) }
                Rig.type(scheme.nihao, in: field)
                #expect(field.panel?.candidates?.contains("你好") == true,
                        "\(restarts ? "with" : "without") a restart: \(field.panel?.candidates ?? "none")")
            }
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.allCases)
    func lettersNotYetPickedInADraftGoWithTheOldEngine(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme)
            Rig.type("@translate \(scheme.nihao) wo", in: field)
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            #expect(field.composer.draft == "@translate 你好" && !field.composer.engineState.isComposing, "\(field.preedit)")
            Rig.type("\(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate 你好你好", "\(field.composer.draft)")
        }
    }

    @Test(arguments: PinyinScheme.allCases, EngineRestart.withoutKeys)
    func chineseAfterAHindiWordThatWasUnfinishedIsTypedInTheSchemeOfTheUser(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let (rig, field) = Self.field(typing: scheme, start: .hindi)
            Rig.type("@translate namas", in: field)
            let shown = field.preedit
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            #expect(field.preedit == shown, "the unfinished word stays: \(field.preedit)")
            Rig.type("te ", in: field)
            #expect(field.composer.draft == "@translate नमस्ते ", "\(field.composer.draft)")
            rig.choose(.chinese, in: field)
            Rig.type("\(scheme.nihao) ", in: field)
            #expect(field.composer.draft == "@translate नमस्ते 你好", "\(field.composer.draft)")
        }
    }

    @Test(arguments: Rig.all, [PinyinScheme.xiaohe, .zhuyin, .wubi, .quick])
    func theInputStaysWhenAnotherSchemeIsChosenAndTheEngineRunsOn(_ chosen: Language, _ scheme: PinyinScheme) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese] {
                let (rig, field) = Self.field(typing: .full, start: start)
                rig.choose(chosen, in: field)
                Rig.expect(chosen, in: field, "in full pinyin")
                rig.world.config.pinyinScheme = scheme.setting
                field.send(.configChanged)
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }
}
