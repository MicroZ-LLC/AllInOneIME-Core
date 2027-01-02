import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

func withInterfaceLanguage<T>(_ choice: String, _ body: () throws -> T) async rethrows -> T {
    try await interfaceLanguageTurn.run { try inInterfaceLanguage(choice, body) }
}

func inInterfaceLanguage<T>(_ choice: String, _ body: () throws -> T) rethrows -> T {
    if !interfaceLanguageTurn.isHeld { Issue.record("the interface language set outside its turn (withInterfaceLanguage)") }
    if let scoped = UIText.scopedInterface {
        let before = scoped.choice
        scoped.choice = choice
        defer { scoped.choice = before }
        return try body()
    }
    return try UIText.$scopedInterface.withValue(UIText.ScopedInterface(choice: choice, commandTrigger: "@"), operation: body)
}

private let interfaceLanguageTurn = TestTurn()

struct TaskLanguage: SuiteTrait, TestTrait, TestScoping {
    let language: String

    init(_ language: String) { self.language = language }

    var isRecursive: Bool { true }

    func scopeProvider(for test: Test, testCase: Test.Case?) -> TaskLanguage? {
        testCase == nil ? nil : self
    }

    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await UIText.$scopedLanguage.withValue(language) { try await function() }
    }
}

@Suite(MacTerms())
struct SessionTextTests {
    let at = KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift)
    let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")

    func composer(key: ActionKey = .space) -> Composer {
        let c = Composer(engine: FakeEngine(), voiceEnabled: false, actionKey: key)
        c.commands = Command.builtins
        return c
    }

    func type(_ s: String, _ c: Composer) {
        for ch in s { _ = c.handleKeyDown(k(String(ch))) }
    }

    func improveDraft(_ c: Composer) {
        _ = c.handleKeyDown(at)
        type("i", c)
        _ = c.handleKeyDown(tab)
    }

    @Test func longTextIsShortenedOnOneLine() {
        #expect(SessionText.preview(String(repeating: "a", count: 300)).count == 281)
        #expect(SessionText.preview("short") == "short")
        #expect(SessionText.selectionPreview("one\ntwo\n\nthree") == "one ↵ two ↵ three")
        #expect(SessionText.selectionPreview(String(repeating: "字", count: 70)) == String(repeating: "字", count: 60) + "…")
    }

    @Test func anOpenRowSaysWhereItIs() {
        let home = CorePaths.home.path
        let calculator = SearchResult(name: "Calculator", path: "/System/Applications/Calculator.app", chineseName: "计算器")
        #expect(SessionText.openRow(calculator, language: "zh-Hans") == ("计算器", "应用"))
        #expect(SessionText.openRow(SearchResult(name: "Notes", path: home + "/Documents/Notes", isFolder: true),
                                    language: "zh-Hans").comment == "~/Documents/")
        #expect(SessionText.openRow(SearchResult(name: "a.txt", path: home + "/a.txt", matchedContent: true),
                                    language: "zh-Hans").comment == "内容 · ~")
        #expect(SessionText.openRow(calculator, language: "en") == ("Calculator", "app"))
        #expect(SessionText.openRow(calculator, language: "zh-Hant").text == "Calculator")
    }

    @Test func whatGoesInAfterASelection() {
        let selection = Composer.Selection(text: "Lunch?", range: 10..<16)
        #expect(SessionText.afterSelection("Lunch? Sure!", selection).map { [$0.text, String($0.at)] } == [" Sure!", "16"])
        #expect(SessionText.afterSelection("Sure!", selection) == nil)
        #expect(SessionText.afterSelection("Lunch?", selection) == nil)
        #expect(SessionText.afterSelection("Lunch? Sure!", Composer.Selection(text: "Lunch?")) == nil)
    }

    @Test func theDraftHintNamesTheActionKey() {
        let c = composer(key: .optionTap)
        c.setInputMode(.english)
        improveDraft(c)
        type("hello", c)
        #expect(SessionText.draftHint(c, config: .default, language: "zh-Hans").hasPrefix("单按 ⌥ → "))
        #expect(SessionText.draftHint(c, config: .default, language: "en").hasPrefix("Tap ⌥ → "))
        #expect(SessionText.draftHint(composer(), config: .default, language: "en") == "")
    }

    @Test func theLanguageGivenWhateverTheProcesssIs() async {
        let c = composer(key: .optionTap)
        c.setInputMode(.english)
        improveDraft(c)
        type("hello", c)
        let (english, chinese) = await withInterfaceLanguage("zh") {
            (SessionText.draftHint(c, config: .default, language: "en"), SessionText.inputName(.chinese, language: "en"))
        }
        let englishInEnglish = await withInterfaceLanguage("en") { SessionText.draftHint(c, config: .default, language: "en") }
        #expect(english == englishInEnglish)
        #expect(english.hasPrefix("Tap ⌥ → ") && chinese == "Chinese")
    }

    @Test func aTestsOwnLanguageIsNotTheProcesss() async {
        let process = { UIText.$scopedInterface.withValue(nil) { (UIText.choice, UIText.language) } }
        let before = process()
        for language in ["zh", "en", "fr"] {
            let (own, meanwhile) = await withInterfaceLanguage(language) { (UIText.choice, process()) }
            #expect(own == language && meanwhile == before, "\(language): \(String(describing: own)), the process's \(meanwhile), before \(before)")
        }
    }

    @Test func theNamesOneTestSetsAreNotAnothers() {
        let first = UIText.ScopedInterface(choice: "en"), second = UIText.ScopedInterface(choice: "en")
        let names = { (UIText.noteDestinationName, UIText.agentName) }
        UIText.$scopedInterface.withValue(first) { (UIText.noteDestinationName, UIText.agentName) = ("First", "One") }
        UIText.$scopedInterface.withValue(second) { (UIText.noteDestinationName, UIText.agentName) = ("Second", "Two") }
        #expect(UIText.$scopedInterface.withValue(first, operation: names) == ("First", "One"))
        #expect(UIText.$scopedInterface.withValue(second, operation: names) == ("Second", "Two"))
    }

    @Test func menuAndSettingsRules() {
        #expect(SessionText.toggled("口语", in: ["正式", "润色"]).last == "口语")
        #expect(!SessionText.toggled("润色", in: ["正式", "润色"]).contains("润色"))
        #expect(SessionText.toggled(Language.english, in: [.chinese]) == [.chinese, .english])
        #expect(SessionText.toggled(Language.chinese, in: [.chinese]) == [.chinese])
        #expect(SessionText.inputName(.chinese, language: "zh-Hans") == "中文")
        #expect(SessionText.inputName(.chinese, language: "en") == "Chinese")
        #expect(SessionText.inputName(.english, language: "en") == "English")
        #expect(SessionText.noticeDuration("x", long: true) == 12 && SessionText.noticeDuration("", long: false) == 1.2)
        #expect(SessionText.noticeDuration(String(repeating: "x", count: 200), long: false) == 5)
        UIText.$scopedCommandTrigger.withValue("@") {
            #expect(SessionText.shortName(.atAgent, picked: .claude, language: "en") == "@agent's agent (Claude Code)")
        }
        #expect(SessionText.name(.copy, language: "zh-Hans") == "复制对话")
        #expect(SessionText.name(.claudeWeb, language: "en") == "Claude (web)")
    }
}
