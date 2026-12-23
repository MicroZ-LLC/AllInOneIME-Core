import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct EngineRestartIsNoSwitchAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: Rig.all, [Language.english, .chinese])
    func theNewEngineSendsNothingButTheKeyboardLayout(_ chosen: Language, from start: Language) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: start, languages: Rig.all)
            let field = rig.field()
            rig.choose(chosen, in: field)
            rig.restart(.atOnce, in: field)
            #expect(field.session.ensureEngine() == [.keyboardLayout], "with the new engine there at once")
            rig.pinyin.stop()
            #expect(field.session.ensureEngine().isEmpty, "while the engine starts")
            rig.pinyin.start()
            #expect(field.session.ensureEngine() == [.keyboardLayout], "with the new engine there later")
            #expect(field.session.ensureEngine().isEmpty, "with the engine there already")
        }
    }

    @Test(arguments: Rig.all, EngineRestart.allCases)
    func theFirstKeysAfterwardsShowNoNotice(_ chosen: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field)
                let before = field.outputs.count
                Rig.type(Rig.sample(chosen).keys, in: field)
                let notices = field.outputs.dropFirst(before).filter { if case .notice = $0 { true } else { false } }
                #expect(notices.isEmpty, "\(chosen) chosen in a field that starts in \(start): \(notices)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theAppsStartInputIsNotLearnedFromARestart(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            rig.choose(.chinese, in: field)
            Rig.expect(.chinese, in: field, "the user's first switch in this app")
            for _ in 0..<3 {
                rig.enterAgain(field)
                rig.restart(restart, in: field)
                Rig.type("nihao ", in: field)
                #expect(rig.learned.startingInput(in: Rig.app) == nil, "nobody switched again")
            }
            let other = rig.field()
            Rig.expect(.english, in: other, "the start input")
            rig.enterAgain(other)
            rig.choose(.chinese, in: other)
            Rig.type("nihao ", in: other)
            #expect(rig.learned.startingInput(in: Rig.app) == .language(.chinese), "the user's second switch in this app")
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theNextConversationBeginsWithTheStartInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, messages, read) in [(Language.english, AutoLanguageMessages.chinese, Language.chinese),
                                            (.chinese, AutoLanguageMessages.english, .english)] {
                let rig = Rig(start: start)
                let field = rig.field()
                rig.tellConversation(messages, in: field)
                Rig.expect(read, in: field, "from the conversation")
                rig.restart(restart, in: field)
                Rig.type("wo ", in: field)
                rig.enterAgain(field)
                #expect(field.composer.input == .language(start), "in the next conversation")
                Rig.expect(start, in: field, "in the next conversation")
            }
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func theConversationStillSetsTheInputAfterwards(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            rig.restart(restart, in: field)
            rig.tapCommand(in: field)
            rig.tellConversation(AutoLanguageMessages.chinese, in: field)
            Rig.expect(.chinese, in: field, "from the conversation")
        }
    }
}
