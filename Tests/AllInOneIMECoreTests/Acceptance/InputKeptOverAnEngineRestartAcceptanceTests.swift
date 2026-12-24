import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct InputKeptOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: EngineRestart.allCases)
    func pinyinChosenWithShiftIsStillTypedAfterTheEngineStartedAnew(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            Rig.expect(.english, in: field, "at first")
            rig.tapShift(in: field)
            Rig.expect(.chinese, in: field, "after a tap of Shift")
            rig.restart(restart, in: field)
            Rig.expect(.chinese, in: field, "with the new engine")
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func lettersChosenWithShiftStayLettersAfterTheEngineStartedAnew(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .chinese)
            let field = rig.field()
            Rig.expect(.chinese, in: field, "at first")
            rig.tapShift(in: field)
            Rig.expect(.english, in: field, "after a tap of Shift")
            rig.restart(restart, in: field)
            Rig.expect(.english, in: field, "with the new engine")
        }
    }

    @Test(arguments: Rig.all, EngineRestart.allCases)
    func everyInputOfTheListStays(from start: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for chosen in Rig.all where chosen != start {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field)
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: [PinyinScheme.xiaohe, .zhuyin, .wubi], EngineRestart.allCases)
    func theInputStaysWithEveryChineseScheme(_ scheme: PinyinScheme, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                rig.world.config.pinyinScheme = scheme.setting
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field)
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theInputStaysInAFieldThatOffersEnglishWordsToo(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, englishWords: ["hello", "keyboard"])
            let field = rig.field()
            rig.choose(.chinese, in: field)
            rig.restart(restart, in: field)
            Rig.expect(.chinese, in: field)
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func everyFieldKeepsItsOwnInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: Rig.all)
            let fields = [Language.chinese, .korean, .english, .hindi].map { (chosen: $0, field: rig.field()) }
            for (chosen, field) in fields { rig.choose(chosen, in: field) }
            rig.restart(restart, in: fields[0].field)
            for (chosen, field) in fields { Rig.expect(chosen, in: field, "in its own field") }
        }
    }

    @Test(arguments: EngineRestart.allCases, EngineRestart.allCases)
    func theInputStaysWhenTheEngineStartsAnewTwiceBeforeAKey(_ first: EngineRestart, _ second: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(first, in: field)
                rig.tapCommand(in: field)
                rig.restart(second, in: field)
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }

    @Test func theInputStaysWhenTheServiceStartsAnewWhileItStarts() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            rig.choose(.chinese, in: field)
            rig.restart(.awayForSomeKeys, in: field) {
                rig.pinyin.stop()
                Rig.type("cd ", in: field)
            }
            Rig.expect(.chinese, in: field)
        }
    }

    @Test(arguments: NotAKey.allCases)
    func theInputStaysWhenTheUserClicksOrLeavesWhileTheEngineIsAway(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(.awayForAWhile, in: field) { event.happen(in: field, rig) }
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: NotAKey.allCases)
    func theInputStaysWhenTheUserClicksOrLeavesBeforeTheNextKey(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean), (.chinese, .french)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .french, .korean])
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(.atOnce, in: field)
                event.happen(in: field, rig)
                #expect(field.composer.input == .language(chosen), "told right after it, in a field that starts in \(start)")
                Rig.expect(chosen, in: field, "chosen in a field that starts in \(start)")
            }
        }
    }

    @Test func aLanguageSetBeforeTheNextKeyCounts() async {
        await withInterfaceLanguage("en") {
            for (start, set) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean), (.korean, .chinese)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                let field = rig.field()
                rig.restart(.atOnce, in: field)
                field.composer.setInput(.language(set))
                #expect(field.composer.input == .language(set), "told right after it, in a field that starts in \(start)")
                Rig.expect(set, in: field, "set in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func everyRestartKeepsTheInputOfItsOwnMoment(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .chinese, .korean])
            let field = rig.field()
            for chosen in [Language.chinese, .korean, .english, .korean, .chinese] {
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field)
                Rig.expect(chosen, in: field, "the last one chosen")
            }
        }
    }

    @Test func aStartInputChangedOnceDoesNotUndoALaterChoice() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .chinese, .korean])
            let field = rig.field()
            rig.choose(.chinese, in: field)
            rig.restart(in: field) { rig.world.config.defaultInput = .korean }
            Rig.expect(.korean, in: field, "the new start input")
            rig.choose(.english, in: field)
            rig.restart(in: field)
            Rig.expect(.english, in: field, "chosen after the change")
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func aFieldLeftAndEnteredAgainIsInTheSameInputWithOrWithoutARestart(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .english), (.english, .korean)] {
                var inputs: [Input] = []
                for restarts in [false, true] {
                    let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                    let field = rig.field()
                    rig.choose(chosen, in: field)
                    field.send(.blur)
                    if restarts { rig.restart(restart, in: field) }
                    rig.enter(field)
                    inputs.append(field.composer.input)
                }
                #expect(inputs.first == inputs.last, "\(chosen) chosen in a field that starts in \(start)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func anInputSetByTheConversationStays(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, messages, read) in [(Language.english, AutoLanguageMessages.chinese, Language.chinese),
                                            (.chinese, AutoLanguageMessages.english, .english)] {
                let rig = Rig(start: start)
                let field = rig.field()
                rig.tellConversation(messages, in: field)
                Rig.expect(read, in: field, "from the conversation")
                rig.restart(restart, in: field)
                Rig.expect(read, in: field, "with the new engine")
            }
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func theConversationDoesNotUndoTheUsersSwitchAfterwards(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            rig.choose(.chinese, in: field)
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            rig.tellConversation(AutoLanguageMessages.english, in: field)
            Rig.expect(.chinese, in: field, "chosen with Shift")
        }
    }
}
