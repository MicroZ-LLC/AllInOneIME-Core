import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

@Suite(.serialized)
struct AgentResultSessionTests {
    static let result = AgentResult(title: "Decline and propose Wednesday", text: "Thanks for asking! Could we make it next Wednesday?")
    static let plainKeys = [FakeHost.enter, FakeHost.tab, KeyEvent(keyCode: VirtualKey.keypadEnter, characters: "\u{3}")]

    private final class Mac { var secureInput = false }

    private func host(
        language: String = "en", terminal: Bool = false, on mac: Mac = Mac(), _ adjust: (inout Config) -> Void = { _ in }
    ) -> FakeHost {
        var config = Config.default
        config.uiLanguage = language
        config.setOrder([Language.chinese, .english])
        adjust(&config)
        let (engine, settings) = (FakeEngine(), config)
        var services = SessionServices(loadSettings: { settings })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        services.secureInputActive = { mac.secureInput }
        let host = FakeHost(services: services)
        host.terminal = terminal
        host.keepClipboardHistory()
        host.focus()
        host.send(.passwordField(false, focus: host.session.fieldSession))
        return host
    }

    private func shown(_ result: AgentResult = result, in host: FakeHost) -> PanelModel? {
        host.showAgentResult(result)
        return host.panel
    }

    @Test func itShowsBesideTheCaretAndPutsNothingIn() async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            let panel = try #require(shown(in: host))
            #expect(panel.rows.map(\.text) == [Self.result.text] && panel.highlighted == 0)
            #expect(panel.detail == Self.result.title && panel.footer == "⏎ insert · Esc close", "\(panel.footer)")
            #expect(host.document.isEmpty && host.session.agentResultShown && !host.composer.isComposing)
        }
    }

    @Test(arguments: plainKeys)
    func returnAndTabPutItIn(key: KeyEvent) {
        let host = host()
        host.document = "Hi Ann, "
        host.showAgentResult(Self.result)
        let before = host.outputs.count
        #expect(host.press(key))
        let outputs = Array(host.outputs[before...])
        #expect(host.document == "Hi Ann, " + Self.result.text && host.panel == nil && !host.session.agentResultShown)
        #expect(outputs.contains(.rowByKey) && outputs.filter { $0 == .commit(Self.result.text) }.count == 1)
        #expect(!host.press(key), "the next one is the app's")
    }

    @Test func aClickPutsItIn() {
        let host = host()
        host.showAgentResult(Self.result)
        host.send(.pick(0))
        #expect(host.document == Self.result.text && host.panel == nil)
        host.send(.pick(0))
        #expect(host.document == Self.result.text)
    }

    @Test(arguments: [FakeHost.escape, FakeHost.right])
    func escapeAndTheRightArrowCloseIt(key: KeyEvent) {
        let host = host()
        host.showAgentResult(Self.result)
        let before = host.outputs.count
        #expect(host.press(key) && host.outputs[before...].contains(.rowsTookKey))
        #expect(host.panel == nil && host.document.isEmpty && !host.session.agentResultShown)
        #expect(!host.press(key), "the next one is the app's")
    }

    @Test(arguments: [FakeHost.down, FakeHost.up])
    func theArrowsStayOnItsOneRow(key: KeyEvent) {
        let host = host()
        host.showAgentResult(Self.result)
        #expect(host.press(key) && host.panel?.highlighted == 0 && host.session.agentResultShown)
        #expect(host.press(FakeHost.enter) && host.document == Self.result.text)
    }

    @Test func theAppCanCloseItAndLeavesOtherPanelsAlone() {
        let host = host()
        host.showAgentResult(Self.result)
        #expect(host.session.shownPanel() == host.panel && host.panel != nil)
        host.hideAgentResult()
        #expect(host.panel == nil && host.session.shownPanel() == nil && !host.session.agentResultShown)
        #expect(!host.press(FakeHost.enter) && host.document.isEmpty, "Return puts in what isn't shown any more")
        host.type("ni")
        let typing = host.panel
        host.hideAgentResult()
        #expect(typing != nil && host.panel == typing)
    }

    @Test func typingOnClosesItAndTypes() {
        let host = host { $0.setOrder([Language.english]) }
        host.appTypesKeys = true
        host.showAgentResult(Self.result)
        host.type("ok 1")
        #expect(host.document == "ok 1" && host.panel == nil && !host.session.agentResultShown)
    }

    @Test func pinyinTakesItsPlace() {
        let host = host()
        host.showAgentResult(Self.result)
        host.type("n")
        #expect(host.composer.isComposing && !host.session.agentResultShown)
        #expect(host.panel?.rows.contains { $0.text == Self.result.text } != true && host.document.isEmpty)
    }

    @Test(arguments: [KeyEvent(keyCode: VirtualKey.returnKey, characters: "\r", modifiers: .shift),
                      KeyEvent(keyCode: 0x08, characters: "c", modifiers: .command)])
    func aCombinationIsTheApps(key: KeyEvent) {
        let host = host()
        host.showAgentResult(Self.result)
        #expect(!host.press(key) && host.panel == nil && host.document.isEmpty && !host.session.agentResultShown)
    }

    @Test(arguments: [SessionEvent.pointerDown, .blur, .commit, .cancel, .close])
    func leavingTheFieldClosesIt(event: SessionEvent) {
        let host = host()
        host.showAgentResult(Self.result)
        host.send(event)
        #expect(host.panel == nil && host.document.isEmpty && !host.session.agentResultShown)
    }

    @Test func anotherFieldClosesIt() {
        let host = host()
        host.showAgentResult(Self.result)
        host.focus()
        #expect(host.panel == nil && !host.session.agentResultShown)
    }

    @Test func aPasswordFieldNeverGetsIt() {
        let host = host()
        host.showAgentResult(Self.result)
        host.secure = true
        #expect(!host.press(FakeHost.enter) && host.document.isEmpty && !host.session.agentResultShown)
        host.showAgentResult(Self.result)
        host.secure = false
        host.passwordField = true
        host.send(.passwordField(true, focus: host.session.fieldSession))
        host.press(FakeHost.escape)
        host.showAgentResult(Self.result)
        #expect(!host.session.agentResultShown)
    }

    @Test func aFieldFoundToHoldAPasswordClosesIt() {
        let host = host()
        host.showAgentResult(Self.result)
        #expect(host.session.agentResultShown)
        host.fieldReadsWait = true
        host.focus()
        host.passwordField = true
        host.showAgentResult(Self.result)
        #expect(host.session.passwordFieldAwaited && !host.session.agentResultShown, "it shows before anybody said what the field is")
        host.send(.passwordField(nil, focus: host.session.fieldSession))
        host.showAgentResult(Self.result)
        #expect(!host.session.passwordFieldAwaited && host.session.agentResultShown, "a field nobody can tell about never gets it")
        host.send(.passwordField(true, focus: host.session.fieldSession))
        #expect(host.panel == nil && !host.session.agentResultShown, "it stays over a password field")
        host.send(.pick(0))
        #expect(!host.press(FakeHost.enter) && host.document.isEmpty)
    }

    @Test func aClickPutsNothingInOnceSecureInputIsOn() {
        let mac = Mac()
        let host = host(on: mac)
        host.showAgentResult(Self.result)
        mac.secureInput = true
        host.send(.pick(0))
        #expect(host.document.isEmpty && host.panel == nil && !host.session.agentResultShown)
    }

    @Test func whatIsBeingTypedStays() {
        let host = host { $0.setOrder([Language.english]) }
        host.type("@improve see you")
        let (draft, panel) = (host.composer.draft, host.panel)
        host.showAgentResult(Self.result)
        #expect(draft.hasSuffix("see you") && host.composer.draft == draft && host.panel == panel && !host.session.agentResultShown)
    }

    @Test func theClipboardHistoryStays() {
        let host = host()
        host.clipboardHistory = [ClipboardHistoryItem(text: "copied", copiedAt: Date())]
        host.press(FakeHost.controlV)
        host.showAgentResult(Self.result)
        #expect(host.session.clipboardShown && !host.session.agentResultShown)
        host.press(FakeHost.escape)
        host.showAgentResult(Self.result)
        host.press(FakeHost.controlV)
        #expect(host.session.clipboardShown && !host.session.agentResultShown)
    }

    @Test(arguments: ["", "\n \n"])
    func nothingShowsForNothing(text: String) {
        let host = host()
        #expect(shown(AgentResult(title: "Empty", text: text), in: host) == nil && !host.session.agentResultShown)
    }

    @Test func aNoticeLeavesItThere() {
        let host = host()
        host.showAgentResult(Self.result)
        host.showNotice("English")
        #expect(host.panel?.rows.map(\.text) == [Self.result.text] && host.panel?.detail == "English")
        host.fireTimers()
        #expect(host.panel?.detail == Self.result.title && host.press(FakeHost.enter) && host.document == Self.result.text)
    }

    @Test func aLongResultSaysHowMuchIsNotShownAndGoesInWhole() async throws {
        try await withInterfaceLanguage("en") {
            let lines = (1...14).map { "Point \($0)" }.joined(separator: "\n")
            let words = String(repeating: "word ", count: 200) + "end"
            for (text, told) in [(lines, "4 more lines not shown · 14 in all"), (words, "Not all shown · 1003 chars")] {
                let host = host()
                let panel = try #require(shown(AgentResult(title: "Notes", text: text), in: host))
                #expect(panel.detail == told + " · Notes", "a long title hides how much more there is: \(panel.detail ?? "-")")
                #expect(panel.rows[0].text.hasSuffix("…") && panel.rows[0].text.count <= AgentResultSessionTests.mostShown)
                #expect(host.press(FakeHost.enter) && host.document == text)
            }
        }
    }

    static let mostShown = 402

    @Test func aLongOrBrokenTitleStaysOneShortLine() throws {
        let title = String(repeating: "summarize ", count: 20) + "\nsecond line"
        let panel = try #require(shown(AgentResult(title: title, text: "Done"), in: host()))
        #expect(panel.detail?.count == 41 && panel.detail?.contains("\n") == false)
    }

    @Test func inATerminalNothingRunsByItself() {
        let host = host(terminal: true)
        host.showAgentResult(AgentResult(title: "Commands", text: "ls\nrm notes.txt"))
        #expect(host.press(FakeHost.enter) && !host.document.contains("\n"), "\(host.document)")
    }

    @Test func withKeyHintsOffOnlyTheTitleIsLeft() {
        let host = host { $0.keyHints = false }
        let panel = shown(in: host)
        #expect(panel?.footer.isEmpty == true && panel?.detail == Self.result.title)
    }

    @Test func inChineseItSaysWhatTheKeysDo() async {
        await withInterfaceLanguage("zh-Hans") {
            #expect(shown(in: host(language: "zh-Hans"))?.footer == "⏎ 放进去 · Esc 收起")
        }
    }
}
