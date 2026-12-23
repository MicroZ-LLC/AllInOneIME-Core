import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct TypingOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: Rig.all, Rig.all)
    func everythingTypedWhileTheEngineIsAwayGoesIntoTheField(from start: Language, _ chosen: Language) async {
        await withInterfaceLanguage("en") {
            for restart in EngineRestart.allCases {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field) {
                    field.document = ""
                    let text = "Hello, nihao 1 + 1 = 2. "
                    let taken = Rig.type(text, in: field)
                    #expect(field.document == text && !taken.contains(true), "\(field.document)")
                    let others = [FakeHost.enter, FakeHost.escape, FakeHost.up, FakeHost.right, backspaceKey]
                    #expect(!others.map { field.press($0) }.contains(true), "the app gets these keys too")
                    #expect(field.preedit.isEmpty, "\(field.preedit)")
                }
            }
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func theSpaceBetweenTwoEnglishWordsTypedInChineseStays(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for restarts in [false, true] {
                let rig = Rig(start: .chinese, languages: [.chinese], englishWords: ["hello", "keyboard"])
                let field = rig.field()
                Rig.type("hello ", in: field)
                if restarts { rig.restart(restart, in: field) }
                Rig.type("keyboard ", in: field)
                #expect(field.document == "hello keyboard", "\(restarts ? "with" : "without") a restart in between: \(field.document)")
            }
        }
    }

    @Test(arguments: [true, false])
    func theSpaceBetweenTwoEnglishWordsIsThereWhenTheEnglishDictionaryCameBetweenThem(fromTheStart: Bool) async {
        await withInterfaceLanguage("en") {
            let words = ["hello", "keyboard"]
            let rig = Rig(start: .chinese, languages: [.chinese], englishWords: fromTheStart ? words : nil)
            let field = rig.field()
            Rig.type("hello ", in: field)
            #expect(field.document == "hello", "\(field.document)")
            rig.world.dictionary = EnglishDictionary(words)
            Rig.type("keyboard ", in: field)
            #expect(field.document == "hello keyboard", "\(field.document)")
        }
    }

    @Test(arguments: [true, false])
    func theFirstWordOfANewEngineHasASpaceBetweenChineseAndEnglishIfTheUserTypesOne(_ typesOne: Bool) async {
        await withInterfaceLanguage("en") {
            for restart in [nil] + EngineRestart.withoutKeys.map(Optional.some) {
                let rig = Rig(start: .chinese, languages: [.chinese], englishWords: restart == nil ? nil : ["keyboard"])
                if typesOne { for _ in 0..<MixedSpacingHabit.toStart { rig.learned.mixedSpacing(.spacedByUser) } }
                let field = rig.field(), new = restart.map { "the engine started anew, \($0)" } ?? "the English dictionary came"
                Rig.type("nihao ", in: field)
                if let restart { rig.restart(restart, in: field) } else { rig.world.dictionary = EnglishDictionary(["keyboard"]) }
                Rig.type("keyboard ", in: field)
                #expect(field.document == (typesOne ? "你好 keyboard" : "你好keyboard"), "\(new): \(field.document)")
                rig.restart(restart ?? .atOnce, in: field)
                Rig.type("nihao ", in: field)
                #expect(field.document == (typesOne ? "你好 keyboard 你好" : "你好keyboard你好"), "\(new): \(field.document)")
            }
        }
    }

    @Test func aSyllableBegunBeforeTheEngineWentIsNotLost() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .korean, languages: [.english, .korean])
            let field = rig.field()
            Rig.type("gks", in: field)
            #expect(field.preedit == "한" && field.document.isEmpty, "\(field.preedit)")
            rig.restart(.awayForSomeKeys, in: field)
            #expect(field.document == "한ab " && field.preedit.isEmpty, "\(field.document)")
            Rig.expect(.korean, in: field)
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func pinyinNotYetPickedGoesWithTheOldEngine(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .chinese)
            let field = rig.field()
            Rig.type("niha", in: field)
            #expect(field.preedit == "niha")
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            #expect(field.document == (restart == .awayForSomeKeys ? "ab " : ""), "nothing of it goes in: \(field.document)")
            #expect(!field.composer.isComposing)
            Rig.expect(.chinese, in: field)
        }
    }

    @Test(arguments: [Language.english, .chinese, .korean, .hindi], EngineRestart.allCases)
    func aDraftStaysOpenWithItsText(_ start: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: start, languages: Rig.all)
            let field = rig.field()
            let (keys, text) = Rig.sample(start)
            Rig.type("@translate " + keys, in: field)
            #expect(field.composer.draft == "@translate " + text, "\(field.composer.draft)")
            let shown = field.preedit
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            #expect(field.composer.draft == "@translate " + text && field.preedit == shown, "\(field.preedit)")
            #expect(field.document == (restart == .awayForSomeKeys ? "ab " : ""), "\(field.document)")
            field.press(FakeHost.escape)
            #expect(!field.composer.isComposing && field.preedit.isEmpty, "\(field.preedit)")
        }
    }

    @Test(arguments: [Language.english, .chinese], EngineRestart.allCases)
    func theCommandPanelStaysOpenAndNarrows(_ start: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: start)
            let field = rig.field()
            field.press(FakeHost.at)
            let rows = field.panel?.rows.map(\.text) ?? []
            #expect(!rows.isEmpty)
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            #expect(field.composer.draft == "@" && field.panel?.rows.map(\.text) == rows, "\(field.panel?.rows.map(\.text) ?? [])")
            Rig.type("translate ", in: field)
            #expect(field.composer.draftCommand == .translate, "\(field.composer.draft)")
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func aDraftKeptWhileTheFieldIsLeftComesBackWithItsText(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese, .korean] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                let (keys, text) = Rig.sample(start)
                Rig.type("@translate " + keys, in: field)
                let shown = field.preedit
                field.send(.blur)
                #expect(field.session.keepsDraft && field.panel == nil)
                rig.restart(restart, in: field)
                rig.enter(field)
                #expect(!field.session.keepsDraft && field.composer.draft == "@translate " + text, "\(field.composer.draft)")
                #expect(field.preedit == shown && field.document.isEmpty, "\(field.preedit)")
            }
        }
    }
}
