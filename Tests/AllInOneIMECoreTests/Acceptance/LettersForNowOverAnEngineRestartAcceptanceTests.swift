import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct LettersForNowOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: EngineRestart.allCases)
    func theLanguageOfTheFieldIsBackAfterACommandThatTakesLetters(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.chinese, Language.chinese), (.hindi, .hindi), (.english, .chinese), (.english, .hindi),
                                    (.chinese, .hindi), (.hindi, .chinese), (.korean, .hindi)] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                Rig.type("@open wo", in: field)
                rig.restart(restart, in: field)
                Rig.type("rd", in: field)
                #expect(field.composer.draft == "@open word", "\(field.composer.draft)")
                field.press(FakeHost.escape)
                Rig.expect(chosen, in: field, "after the command, in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: NotAKey.allCases)
    func theLanguageOfTheFieldIsBackWhenTheCommandEndedWhileTheEngineWasAway(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.chinese, Language.chinese), (.english, .chinese), (.english, .hindi)] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                Rig.type("@open ", in: field)
                #expect(field.composer.draft == "@open ", "\(field.composer.draft)")
                rig.restart(.awayForAWhile, in: field) {
                    event.happen(in: field, rig)
                    #expect(event == .leaveAndEnter || !field.composer.isComposing, "the command ended")
                }
                if field.composer.isComposing { field.press(FakeHost.escape) }
                Rig.expect(chosen, in: field, "after the command, in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: [NotAKey.click, .commit, .cancel])
    func aStartInputChangedMeanwhileCountsWhenTheCommandEndedToo(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for (start, chosen, newStart) in [(Language.chinese, Language.chinese, Language.english), (.english, .chinese, .korean), (.english, .hindi, .french)] {
                for goes in [false, true] {
                    let rig = Rig(start: start, languages: Rig.all)
                    let field = rig.field()
                    rig.choose(chosen, in: field)
                    Rig.type("@open ", in: field)
                    rig.restart(.awayForAWhile, in: field) {
                        event.happen(in: field, rig)
                        rig.world.config.defaultInput = newStart
                        if goes { rig.world.config.inputLanguages.removeAll { $0 == chosen } }
                    }
                    Rig.expect(newStart, in: field, "the new start input, \(chosen) before\(goes ? " and no longer in the list" : "")")
                }
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aCommandThatTakesLettersStillTakesThemInAListWithoutEnglish(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for languages in [[Language.chinese], [.chinese, .korean], [.hindi, .chinese]] {
                let rig = Rig(start: languages[0], languages: languages)
                let field = rig.field()
                Rig.type("@open wo", in: field)
                #expect(field.composer.draft == "@open wo", "before the restart: \(field.composer.draft)")
                rig.restart(restart, in: field)
                Rig.type("rd", in: field)
                #expect(field.composer.draft == "@open word", "\(languages): \(field.composer.draft)")
                field.press(FakeHost.escape)
                Rig.expect(languages[0], in: field, "after the command, the list \(languages)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theStartInputStaysAfterTheCommandWhenTheLanguageChosenBeforeWentOffTheList(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.english, .hindi), (.french, .chinese), (.korean, .hindi),
                                    (.chinese, .hindi), (.hindi, .chinese)] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                Rig.type("@open wo", in: field)
                rig.restart(restart, in: field) { rig.world.config.inputLanguages.removeAll { $0 == chosen } }
                if start != .korean {
                    Rig.type("rd", in: field)
                    #expect(field.composer.draft == "@open word", "\(field.composer.draft)")
                }
                field.press(FakeHost.escape)
                Rig.expect(start, in: field, "the start input, \(chosen) no longer in the list")
            }
        }
    }
}
