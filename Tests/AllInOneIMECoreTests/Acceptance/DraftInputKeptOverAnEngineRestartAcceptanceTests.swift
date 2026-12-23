import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct DraftInputKeptOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: [Language.english, .korean, .french], EngineRestart.allCases)
    func aDraftStaysInItsInput(_ chosen: Language, _ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese] {
                let rig = Rig(start: start, languages: Rig.all)
                let field = rig.field()
                rig.choose(chosen, in: field)
                let (keys, text) = Rig.sample(chosen)
                Rig.type("@translate " + keys, in: field)
                rig.restart(restart, in: field)
                Rig.type(keys, in: field)
                #expect(field.composer.draft == "@translate " + text + text, "\(field.composer.draft)")
                field.press(FakeHost.escape)
                Rig.expect(chosen, in: field, "after the draft")
            }
        }
    }

    @Test(arguments: EngineRestart.withoutKeys)
    func aDraftKeptWhileTheFieldIsLeftComesBackInItsInput(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            for start in [Language.english, .chinese] {
                let rig = Rig(start: start)
                let field = rig.field()
                rig.choose(.english, in: field)
                Rig.type("@translate hello", in: field)
                field.send(.blur)
                rig.restart(restart, in: field)
                rig.enter(field)
                Rig.type(" again", in: field)
                #expect(field.composer.draft == "@translate hello again", "\(field.composer.draft)")
            }
        }
    }

    @Test(arguments: EngineRestart.allCases)
    func aCommandThatTakesLettersStillTakesThemAndPinyinIsBackAfterIt(_ restart: EngineRestart) async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .chinese)
            let field = rig.field()
            Rig.type("@open wo", in: field)
            #expect(field.composer.draft == "@open wo", "\(field.composer.draft)")
            rig.restart(restart, in: field)
            Rig.type("rd", in: field)
            #expect(field.composer.draft == "@open word", "\(field.composer.draft)")
            field.press(FakeHost.escape)
            Rig.expect(.chinese, in: field, "after the command")
        }
    }

    @Test func aSyllableGoesOnWithTheNewEngine() async {
        await withInterfaceLanguage("en") {
            let rig = Rig(start: .english, languages: [.english, .korean])
            let field = rig.field()
            rig.choose(.korean, in: field)
            Rig.type("gksr", in: field)
            rig.restart(.atOnce, in: field)
            Rig.type("mf ", in: field)
            #expect(field.document == "한글 ", "\(field.document)")
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct CodeKeptOverAnEngineRestartAcceptanceTests {
    typealias Rig = EngineRestartRig

    @Test(arguments: [Language.english, .chinese], EngineRestart.allCases)
    func codeChosenWithShiftStaysCode(from start: Language, _ restart: EngineRestart) async throws {
        try await withInterfaceLanguage("en") {
            let (field, pinyin) = try Rig.codeField(start: .language(start))
            pinyin.restart(restart, in: field)
            field.document = ""
            Rig.type("print", in: field)
            #expect(field.composer.input == .code && field.preedit == "print", "a word of Code is held: \(field.preedit)")
            Rig.type(" ", in: field)
            #expect(field.document == "print " && field.preedit.isEmpty, "\(field.document)")
        }
    }

    @Test(arguments: [Input.code, .language(.english), .language(.chinese)], EngineRestart.allCases)
    func codeStaysCodeWhileTranslateAsYouTypeIsOn(from start: Input, _ restart: EngineRestart) async throws {
        try await withInterfaceLanguage("en") {
            let (field, pinyin) = try Rig.codeField(start: start)
            _ = field.session.apply(field.composer.setTranslateMode(TranslateMode.Session(target: .chinese)))
            Rig.type("(a, b) ", in: field)
            #expect(field.document == "(a, b) ", "before the restart: \(field.document)")
            pinyin.restart(restart, in: field)
            field.document = ""
            Rig.type("(a, b) ", in: field)
            #expect(field.document == "(a, b) " && field.composer.input == .code, "\(field.document)")
        }
    }
}
