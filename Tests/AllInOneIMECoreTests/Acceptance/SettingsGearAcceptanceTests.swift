import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct SettingsGearAcceptanceTests {
    static let editor = "com.example.editor"

    final class Settings: @unchecked Sendable {
        var config: Config
        init() {
            config = .default
            config.uiLanguage = "en"
        }
    }

    func host(_ settings: Settings = Settings(), app: String = editor, chinese: Bool = false,
              _ adjust: (inout SessionServices) -> Void = { _ in }) -> FakeHost {
        let engine = FakeEngine()
        var services = SessionServices(loadSettings: { settings.config })
        services.levelOne = { .engine(engine) }
        services.programInstalled = { _ in true }
        adjust(&services)
        let host = FakeHost(services: services)
        host.app = app
        host.focus()
        host.composer.setInputMode(chinese ? .chinese : .english)
        return host
    }

    func expectOurSettingsOpened(_ host: FakeHost, document: String, _ note: String,
                                 sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.settingsOpened == [nil], "\(note): \(host.settingsOpened)", sourceLocation: sourceLocation)
        #expect(host.opened.isEmpty, "\(note): \(host.opened)", sourceLocation: sourceLocation)
        #expect(host.document == document, "\(note): \(host.document)", sourceLocation: sourceLocation)
        #expect(host.marked == "" && host.composer.draft == "" && !host.composer.isComposing, "\(note): \(host.composer.draft)",
                sourceLocation: sourceLocation)
        #expect(host.panel == nil, "\(note)", sourceLocation: sourceLocation)
    }

    @Test func theGearOpensOurSettingsFromTheCommandPanel() async {
        await withInterfaceLanguage("en") {
            for typed in ["", "tr", "settings", "zzzz"] {
                let host = host()
                host.document = "hello\n"
                host.type("@" + typed)
                host.send(.openSettings)
                expectOurSettingsOpened(host, document: "hello\n", typed)
            }
        }
    }

    @Test func theGearOpensOurSettingsWithPinyinBeingComposed() async {
        await withInterfaceLanguage("en") {
            let host = host(chinese: true)
            host.type("@nihao")
            #expect(host.composer.engineState.isComposing)
            host.send(.openSettings)
            expectOurSettingsOpened(host, document: "", "pinyin")
            #expect(!host.composer.engineState.isComposing)
        }
    }

    @Test func theGearLeavesTheSelectionAsItIs() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.document = "hello there"
            host.selection = 0..<5
            host.press(FakeHost.at)
            #expect(host.composer.selection?.text == "hello")
            host.send(.openSettings)
            expectOurSettingsOpened(host, document: "hello there", "selection")
        }
    }

    @Test func theGearCountsAsUsingTheSettingsCommand() async {
        await withInterfaceLanguage("en") {
            let typed = host()
            typed.type("@sett")
            typed.press(FakeHost.down)
            typed.press(FakeHost.enter)
            let clicked = host()
            clicked.type("@")
            clicked.send(.openSettings)
            #expect(clicked.settingsOpened == typed.settingsOpened)
            for host in [typed, clicked] {
                let usage = host.composer.commandUsage
                #expect(abs(usage.score("settings") - 1) < 0.01, "\(usage.score("settings"))")
                #expect(abs(usage.score("settings", in: Self.editor) - 1) < 0.01)
            }
        }
    }

    @Test func theGearShowsInTheCommandPanel() async throws {
        try await withInterfaceLanguage("en") {
            for typed in ["", "tr", "settings", "3*7+2"] {
                let host = host()
                host.type("@" + typed)
                let panel = try #require(host.panel)
                #expect(panel.showsSettings, "\(typed)")
                #expect(panel.withoutKeyHints.showsSettings, "\(typed)")
            }
        }
    }

    @Test func theGearShowsWithASelection() async throws {
        try await withInterfaceLanguage("en") {
            let host = host()
            host.document = "hello there"
            host.selection = 0..<5
            host.press(FakeHost.at)
            let panel = try #require(host.panel)
            #expect(panel.showsSettings)
        }
    }

    @Test func theGearShowsWithKeyHintsOff() async throws {
        try await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.keyHints = false
            let host = host(settings)
            host.type("@")
            let panel = try #require(host.panel)
            #expect(panel.footer == "" && panel.showsSettings)
        }
    }

    @Test func theGearShowsWithAnEmptyList() async throws {
        try await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.changeProfile(for: Self.editor) { $0.noAI = true }
            let host = host(settings)
            host.type("@zzzz")
            #expect(host.composer.oneAtRows.isEmpty, "\(host.composer.oneAtRows.map(\.id))")
            let panel = try #require(host.panel)
            #expect(panel.showsSettings)
            host.send(.openSettings)
            expectOurSettingsOpened(host, document: "", "empty list")
        }
    }

    private func expectNoGearAndNothingDone(_ host: FakeHost, _ note: String, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(host.panel?.showsSettings != true, "\(note)", sourceLocation: sourceLocation)
        let panel = host.comparablePanel, document = host.document, draft = host.composer.draft, marked = host.marked
        host.send(.openSettings)
        #expect(host.settingsOpened.isEmpty && host.opened.isEmpty, "\(note)", sourceLocation: sourceLocation)
        #expect(host.comparablePanel == panel && host.document == document && host.composer.draft == draft && host.marked == marked,
                "\(note)", sourceLocation: sourceLocation)
    }

    @Test func plainCandidatesHaveNoGear() async {
        await withInterfaceLanguage("en") {
            let host = host(chinese: true)
            host.type("nihao")
            #expect(host.panel?.rows.isEmpty == false)
            expectNoGearAndNothingDone(host, "candidates")
        }
    }

    @Test func aChosenCommandsTextHasNoGear() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@question hello")
            #expect(host.composer.oneAt == nil)
            expectNoGearAndNothingDone(host, "@question")
        }
    }

    @Test func nothingShownMeansNothingHappens() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.document = "hello"
            expectNoGearAndNothingDone(host, "idle")
        }
    }

    @Test func anAnswerHasNoGear() async {
        await withInterfaceLanguage("en") {
            let settings = Settings()
            settings.config.provider = .apple
            let converter = Converter(loadConfig: { settings.config },
                                      loadCredentials: { _ in throw AWSConfigError.profileNotFound("none") },
                                      loadKey: { _, _ in nil }, loadJargon: { _ in [] },
                                      appleModel: StubAppleModel(answer: ["An answer"]))
            let host = host(settings) { $0.converter = converter }
            host.type("@question hi")
            host.press(FakeHost.enter)
            #expect(host.settle { host.composer.isLevelTwo && host.panel?.isWaiting == false })
            expectNoGearAndNothingDone(host, "answer")
        }
    }

    @Test func theClipboardHistoryHasNoGear() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.clipboardHistory = [ClipboardHistoryItem(text: "alpha", copiedAt: host.clipboardNow - 300)]
            host.clipboard = .text("alpha")
            host.keepClipboardHistory()
            host.press(FakeHost.controlV)
            #expect(host.panel?.rows.first?.text == "alpha")
            expectNoGearAndNothingDone(host, "clipboard history")
        }
    }

    enum Barred: CaseIterable {
        case terminal, passwordField, noAI
    }

    private func barred(_ kind: Barred) -> FakeHost {
        let settings = Settings()
        let app = kind == .terminal ? "com.apple.Terminal" : Self.editor
        if kind == .noAI { settings.config.changeProfile(for: app) { $0.noAI = true } }
        let host = host(settings, app: app)
        switch kind {
        case .terminal:
            host.terminal = true
            host.focus()
            host.composer.setInputMode(.english)
        case .passwordField:
            host.passwordField = true
            host.send(.passwordField(true, focus: host.session.fieldSession))
        case .noAI:
            break
        }
        return host
    }

    @Test(MacTerms(), arguments: Barred.allCases)
    func theGearAndReturnBehaveAsTheSettingsCommandThere(_ kind: Barred) async {
        await withInterfaceLanguage("en") {
            let command = barred(kind)
            command.type("@sett")
            command.press(FakeHost.down)
            command.press(FakeHost.enter)
            expectOurSettingsOpened(command, document: "", "\(kind) command")

            let gear = barred(kind)
            gear.type("@")
            #expect(gear.panel?.showsSettings == true, "\(kind)")
            gear.send(.openSettings)
            expectOurSettingsOpened(gear, document: "", "\(kind) gear")

            let second = barred(kind)
            second.type("@settings")
            second.press(FakeHost.down)
            second.press(FakeHost.enter)
            expectOurSettingsOpened(second, document: "", "\(kind) down return")

            let first = barred(kind)
            first.type("@settings")
            first.press(FakeHost.enter)
            #expect(first.opened.count == 1 && first.opened.first?.hasSuffix("/System Settings.app") == true, "\(kind)")
            #expect(first.settingsOpened.isEmpty && first.document == "" && first.panel == nil, "\(kind)")
        }
    }

    @Test func thePointerSendsTheGearsClickOnlyWithRows() {
        var sent: [SessionEvent] = []
        let pointer = PanelPointer<Int>()
        pointer.take(by: nil, .session({ sent.append($0) }, rows: true))
        pointer.settingsClicked()
        #expect(sent.count == 1)
        if case .openSettings = sent.first {} else { Issue.record("\(sent)") }

        sent = []
        pointer.take(by: nil, .session({ sent.append($0) }, rows: false))
        pointer.settingsClicked()
        pointer.take(by: nil, .none)
        pointer.settingsClicked()
        #expect(sent.isEmpty, "\(sent)")
    }

    @Test func aClickThroughThePointerOpensOurSettings() async {
        await withInterfaceLanguage("en") {
            let host = host()
            host.type("@")
            let pointer = PanelPointer<Int>()
            pointer.take(by: nil, .session({ host.send($0) }, rows: true))
            pointer.settingsClicked()
            expectOurSettingsOpened(host, document: "", "pointer")
        }
    }
}
