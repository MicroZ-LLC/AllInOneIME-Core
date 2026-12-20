import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct CommandDraftAsTypedTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    let commandReturn = KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .command)
    let commandLeft = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}", modifiers: .command)

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func questionDraft(english: Bool, _ question: String) -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.remembersQuestions = false
        if english { c.setInputMode(.english) }
        _ = c.handleKeyDown(at)
        type("question", c)
        _ = c.handleKeyDown(tab)
        type(question, c)
        return c
    }

    func insertsTheCommand(_ effects: [Composer.Effect]) -> Bool {
        commits(effects).contains { $0.contains("@question") }
    }

    @Test func commandReturnOnAQuestionNotAskedYetPutsNothingInTheField() {
        let c = questionDraft(english: true, "what is rust")
        #expect(c.draft == "@question what is rust" && c.phase == .drafting && !c.isLevelTwo)
        let response = c.handleKeyDown(commandReturn)
        #expect(!insertsTheCommand(response.effects),
                "⌘⏎ typed the draft into the field: \(commits(response)), the key the app's too: \(!response.handled)")
    }

    @Test func commandLeftInAnEnglishQuestionMovesTheCursorOnly() {
        let c = questionDraft(english: true, "what is rust")
        let response = c.handleKeyDown(commandLeft)
        #expect(!insertsTheCommand(response.effects), "⌘← typed the draft into the field: \(commits(response))")
        #expect(c.draft == "@question what is rust" && c.markedCursor == "question › ".count)
    }

    @Test func commandLeftWhilePinyinIsTypedInAQuestionPutsNothingInTheField() {
        let c = questionDraft(english: false, "")
        type("nihao", c)
        #expect(c.draft == "@question " && c.engineState.isComposing)
        let response = c.handleKeyDown(commandLeft)
        #expect(!insertsTheCommand(response.effects),
                "⌘← typed the draft into the field: \(commits(response)), the key the app's too: \(!response.handled)")
    }

    @Test func leavingTheFieldWithAQuestionNotAskedYetPutsNothingInIt() {
        let host = Self.host()
        Self.typeQuestion("what is rust", in: host)
        #expect(host.composer.draft == "@question what is rust" && host.document.isEmpty)
        host.send(.blur)
        #expect(!host.document.contains("@question"), "the field left: \"\(host.document)\" typed into it")
    }

    @Test func theAppEndingTheCompositionOverAQuestionNotAskedYetPutsNothingInTheField() {
        let host = Self.host()
        Self.typeQuestion("what is rust", in: host)
        host.send(.commit)
        #expect(!host.document.contains("@question"), "the composition ended: \"\(host.document)\" typed into the field")
    }

    static func host() -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.rememberQuestions = false
        config.claudeInBackground = false
        let fixed = config
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(engine) }
        let host = FakeHost(services: services)
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    static func typeQuestion(_ question: String, in host: FakeHost) {
        host.press(FakeHost.at)
        host.type("question")
        host.press(FakeHost.tab)
        host.type(question)
    }
}
