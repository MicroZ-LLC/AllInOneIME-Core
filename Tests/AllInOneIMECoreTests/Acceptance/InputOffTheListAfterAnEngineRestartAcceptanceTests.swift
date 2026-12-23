import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct InputOffTheListAfterAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: EngineRestart.allCases, [false, true])
    func theStartInputCountsWhenTheLanguageInUseWasTakenOutOfTheList(_ restart: EngineRestart, fieldIsTold: Bool) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.french), (.english, .korean), (.english, .chinese), (.korean, .french), (.chinese, .french)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .french, .korean])
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field) {
                    rig.world.config.inputLanguages.removeAll { $0 == chosen }
                    if fieldIsTold { field.send(.configChanged) }
                }
                Rig.expect(start, in: field, "the start input, \(chosen) no longer in the list")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func chineseIsNotTypedWhereItIsNotInTheList(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .korean] {
                let rig = Rig(start: start, languages: [.english, .korean, .french])
                let field = rig.field()
                rig.choose(.french, in: field)
                rig.restart(restart, in: field) { rig.world.config.inputLanguages = [.english, .korean] }
                Rig.expect(start, in: field, "the start input")
                for next in [Language.korean, .english, .korean] where field.composer.input != .language(next) {
                    rig.tapShift(in: field)
                    Rig.expect(next, in: field, "the next one in the list")
                }
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func onlyTheFieldWhoseLanguageWentBeginsWithTheStartInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: Rig.all)
            let french = rig.field(), korean = rig.field(), hindi = rig.field()
            rig.choose(.french, in: french)
            rig.choose(.korean, in: korean)
            rig.choose(.hindi, in: hindi)
            rig.restart(restart, in: french) { rig.world.config.inputLanguages.removeAll { $0 == .french } }
            Rig.expect(.english, in: french, "French is no longer in the list")
            Rig.expect(.korean, in: korean, "still in the list")
            Rig.expect(.hindi, in: hindi, "still in the list")
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aNewStartInputCountsWhenTheLanguageInUseWentAtTheSameTime(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .korean, .french])
            let field = rig.field()
            rig.choose(.french, in: field)
            rig.restart(restart, in: field) {
                rig.world.config.inputLanguages = [.english, .korean]
                rig.world.config.defaultInput = .korean
            }
            Rig.expect(.korean, in: field, "the new start input")
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theStartInputCountsAfterADraftThatWasOpenWhenItsLanguageWent(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.french), (.english, .korean), (.korean, .french), (.french, .korean)] {
                let rig = Rig(start: start, languages: [.english, .korean, .french])
                let field = rig.field()
                rig.choose(chosen, in: field)
                Rig.type("@translate ", in: field)
                rig.restart(restart, in: field) { rig.world.config.inputLanguages.removeAll { $0 == chosen } }
                field.press(FakeHost.escape)
                Rig.expect(start, in: field, "the start input, \(chosen) no longer in the list")
            }
        }
    }

    @Test(arguments: ["", "@translate ", "@open wo"], EngineRestart.allCases)
    func theFirstLanguageOfTheListCountsWhenTheStartInputWentToo(draft: String, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for chosen in [Language.french, .chinese, .hindi] {
                let rig = Rig(start: .french, languages: [.korean, .english, .french, .chinese, .hindi])
                let field = rig.field()
                rig.choose(chosen, in: field)
                Rig.type(draft, in: field)
                rig.restart(restart, in: field) { rig.world.config.inputLanguages = [.korean, .english] }
                if !draft.isEmpty { field.press(FakeHost.escape) }
                Rig.expect(.korean, in: field, "the first of the list, \(chosen) chosen before")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theInputChosenAfterwardsStaysOverTheNextRestart(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .korean, .french])
            let field = rig.field()
            rig.choose(.french, in: field)
            rig.restart(restart, in: field) { rig.world.config.inputLanguages = [.english, .korean] }
            Rig.expect(.english, in: field, "the start input")
            rig.choose(.korean, in: field)
            rig.restart(restart, in: field)
            Rig.expect(.korean, in: field, "chosen after French went")
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func nothingIsSaidOrLearnedWhenTheStartInputTakesOver(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .korean, .french])
            let field = rig.field()
            rig.choose(.french, in: field)
            rig.restart(restart, in: field) { rig.world.config.inputLanguages = [.english, .korean] }
            let before = field.outputs.count
            Rig.expect(.english, in: field, "the start input")
            let notices = field.outputs.dropFirst(before).filter { if case .notice = $0 { true } else { false } }
            #expect(notices.isEmpty && rig.learned.startingInput(in: Rig.app) == nil, "\(notices)")
        }
    }
}
