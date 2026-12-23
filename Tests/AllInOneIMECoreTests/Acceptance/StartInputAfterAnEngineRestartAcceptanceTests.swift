import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct StartInputAfterAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: Rig.all, EngineRestart.allCases)
    func aFieldNobodySwitchedStaysInTheStartInput(_ start: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: start, languages: Rig.all)
            let field = rig.field()
            rig.restart(restart, in: field)
            Rig.expect(start, in: field)
        }
    }

    @Test(arguments: NotAKey.allCases)
    func aFieldNobodySwitchedStaysInTheStartInputWhenTheUserClicksOrLeavesMeanwhile(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for start in Rig.all {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.restart(.awayForAWhile, in: field) { event.happen(in: field, rig) }
                Rig.expect(start, in: field)
            }
        }
    }

    @Test(arguments: NotAKey.allCases)
    func aFieldNobodySwitchedStaysInTheStartInputWhenTheUserClicksOrLeavesBeforeTheNextKey(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            for start in Rig.all {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.restart(.atOnce, in: field)
                event.happen(in: field, rig)
                #expect(field.composer.input == .language(start), "told right after it")
                Rig.expect(start, in: field)
            }
        }
    }

    @Test(arguments: NotAKey.allCases)
    func aLanguageThatIsNotInTheListIsNotTypedWhenTheUserClicksOrLeavesBeforeTheNextKey(_ event: NotAKey) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .korean])
            let field = rig.field()
            rig.restart(.atOnce, in: field)
            event.happen(in: field, rig)
            Rig.expect(.english, in: field)
        }
    }

    @Test func aDraftLeftForAnotherFieldDoesNotChangeTheInput() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english)
            let field = rig.field()
            Rig.type("@translate hello", in: field)
            field.send(.blur)
            #expect(field.session.keepsDraft)
            rig.restart(.atOnce, in: field)
            field.app = "com.example.mail"
            rig.enter(field)
            Rig.expect(.english, in: field)
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func anotherFieldBeginsWithTheStartInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .korean] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(.chinese, in: field)
                rig.restart(restart, in: field)
                rig.tapCommand(in: field)
                Rig.expect(start, in: rig.field())
                Rig.expect(start, in: rig.field(app: "com.example.mail"), "in another app")
            }
        }
    }

    @Test func aFieldEnteredWhileTheEngineIsAwayBeginsWithTheStartInput() async throws {
        try await withInterfaceLanguage("en") {
            for start in [Language.english, .korean] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(.chinese, in: field)
                var entered: FakeHost?
                rig.restart(.awayForSomeKeys, in: field) {
                    entered = rig.field()
                    if let entered { Rig.type("cd ", in: entered) }
                }
                Rig.expect(start, in: try #require(entered))
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aFieldClosedAfterTheRestartBeginsWithTheStartInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for typed in [false, true] {
                let rig = Rig(start: .english)
                let field = rig.field()
                rig.choose(.chinese, in: field)
                rig.restart(restart, in: field)
                if typed { Rig.type("wo ", in: field) }
                field.send(.close)
                rig.enter(field)
                Rig.expect(.english, in: field)
            }
        }
    }

    @Test func aFieldClosedBeforeOrDuringTheRestartBeginsWithTheStartInput() async {
        await withInterfaceLanguage("en") {
            let closes: [(EngineRestartRig, FakeHost) -> Void] = [
                { _, field in field.send(.close) },
                { rig, field in field.send(.close); rig.restart(.atOnce, in: field) },
                { rig, field in rig.restart(.awayForAWhile, in: field) { field.send(.close) } },
                { rig, field in rig.restart(.awayForSomeKeys, in: field) { field.send(.close); rig.enter(field) } },
            ]
            for (index, close) in closes.enumerated() {
                let rig = Rig(start: .english)
                let field = rig.field()
                rig.choose(.chinese, in: field)
                close(rig, field)
                rig.enter(field)
                Rig.expect(.english, in: field, "way \(index)")
            }
        }
    }

    @Test func aConversationEnteredWhileTheEngineIsAwayBeginsWithTheStartInput() async {
        await withInterfaceLanguage("en") {
            for (start, messages, read) in [(Language.english, AutoLanguageMessages.chinese, Language.chinese),
                                            (.chinese, AutoLanguageMessages.english, .english)] {
                let rig = Rig(start: start)
                let field = rig.field()
                rig.tellConversation(messages, in: field)
                Rig.expect(read, in: field, "from the conversation")
                rig.restart(.awayForAWhile, in: field) { rig.enterAgain(field) }
                Rig.expect(start, in: field, "in the next conversation")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theInputStaysWhenTheChineseSchemeIsSelectedAfterADraft(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (before, now) in [(PinyinScheme.wubi, PinyinScheme.wubi), (.zhuyin, .zhuyin), (.full, .quick)] {
                for (start, chosen) in [(Language.english, Language.english), (.chinese, .english), (.english, .korean), (.english, .chinese)] {
                    let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                    rig.world.config.pinyinScheme = before.setting
                    let field = rig.field()
                    rig.choose(chosen, in: field)
                    Rig.type("@translate ", in: field)
                    rig.restart(restart, in: field) { rig.world.config.pinyinScheme = now.setting }
                    field.press(FakeHost.escape)
                    rig.enterAgain(field)
                    Rig.expect(chosen, in: field, "in a field that starts in \(start), \(before) before, \(now) now")
                }
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aStartInputChangedMeanwhileCounts(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for chosen in [Language.chinese, .french, .english] {
                for newStart in [Language.korean, .chinese] where newStart != chosen {
                    let rig = Rig(start: .english, languages: Rig.all)
                    let field = rig.field()
                    rig.choose(chosen, in: field)
                    rig.restart(restart, in: field) {
                        rig.world.config.defaultInput = newStart
                        if restart != .atOnce { field.send(.configChanged) }
                    }
                    Rig.expect(newStart, in: field, "the new start input, \(chosen) chosen before")
                }
            }
        }
    }

    @Test func aStartInputChangedBeforeTheNextKeyCounts() async {
        await withInterfaceLanguage("en") {
            for (start, newStart) in [(Language.chinese, Language.english), (.english, .korean), (.korean, .chinese)] {
                let rig = Rig(start: start, languages: [.english, .chinese, .korean])
                let field = rig.field()
                rig.restart(.atOnce, in: field) { rig.world.config.defaultInput = newStart }
                field.send(.configChanged)
                Rig.expect(newStart, in: field, "the new start input, \(start) before")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aStartInputChangedForTheAppMeanwhileCounts(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: Rig.all)
            let field = rig.field()
            rig.choose(.chinese, in: field)
            rig.restart(restart, in: field) {
                rig.world.config.changeProfile(for: Rig.app) { $0.startingInput = .language(.korean) }
            }
            Rig.expect(.korean, in: field)
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func theOnlyLanguageLeftInTheListIsTyped(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for (start, chosen) in [(Language.english, Language.chinese), (.chinese, .korean)] {
                let rig = Rig(start: start, languages: [start, chosen])
                let field = rig.field()
                rig.choose(chosen, in: field)
                rig.restart(restart, in: field) { rig.world.config.inputLanguages = [start] }
                Rig.expect(start, in: field, "\(chosen) no longer in the list")
            }
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct StartInputWithoutTheCodePackAfterAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: EngineRestart.allCases)
    func theStartInputCountsWhenTheCodePackIsGoneWithTheOldEngine(_ restart: EngineRestart) async throws {
        try await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese] {
                let world = SuggestionsWorld(input: start)
                let (field, pinyin) = try Rig.codeField(start: .language(start), world)
                pinyin.restart(restart, in: field) { world.packs = [] }
                Rig.expect(start, in: field)
            }
        }
    }
}
