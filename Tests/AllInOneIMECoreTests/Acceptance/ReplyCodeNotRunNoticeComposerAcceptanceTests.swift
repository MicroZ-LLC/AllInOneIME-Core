import Foundation
import Testing
@testable import AllInOneIMECore

struct ReplyCodeNotRunNoticeComposerAcceptanceTests {
    typealias Rig = ReplyCodeNotRunNoticeRig
    typealias Notice = ReplyWithoutContextNoticeAcceptanceTests

    static func noticesSaid(_ composer: Composer) -> [String] { Notice.noticesSaid(composer.handleKeyDown(enterKey).effects) }

    @Test(arguments: Notice.languages, Rig.pastedCode)
    func codeLeftAsTextIsTheOnlyNotice(_ language: String, _ pasted: String) throws {
        let composer = try Rig.composer(language, pasting: pasted)
        let effects = try Notice.start(composer, typing: "")
        #expect(effects.contains(.notice(composer.messages.codeNotRun)), "\(effects)")
        #expect(try !Notice.tells(effects, language), "\(effects)")
    }

    @Test(arguments: Notice.languages)
    func codeLeftBesideACommandThatRunsIsTheOnlyNotice(_ language: String) throws {
        let commands = Command.catalog([CommandExamples.python], plugins: [ComposerTests().calculatorPlugin])
        let composer = try Rig.composer(language, pasting: "it is @calculator 1200*12 and @py 1", commands: commands)
        let effects = composer.handleKeyDown(enterKey).effects
        guard case .startPlan(.reply, _, _)? = effects.first else {
            Issue.record("the premise: no plan: \(effects)")
            return
        }
        #expect(effects.contains(.notice(composer.messages.codeNotRun)), "\(effects)")
        #expect(try !Notice.tells(effects, language), "\(effects)")
    }

    @Test(arguments: Notice.languages)
    func pastedWordsWithoutCodeSayNoConversationWasRead(_ language: String) throws {
        let said = Self.noticesSaid(try Rig.composer(language, pasting: Rig.pastedWords))
        #expect(said == [try ReplyWithoutContextWords.notice(language)])
    }

    @Test(arguments: Notice.languages, Rig.pastedCode)
    func codeLeftWithAMessageSelectedIsTheOnlyNotice(_ language: String, _ pasted: String) throws {
        let composer = try Rig.composer(language, pasting: pasted, selection: "Lunch at noon?")
        #expect(Self.noticesSaid(composer) == [composer.messages.codeNotRun])
    }
}
