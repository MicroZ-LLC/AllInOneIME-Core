import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

fileprivate final class PMContextModel: AppleModelBackend, @unchecked Sendable {
    let availability = AppleModelAvailability.available
    let contextSize = 4096
    let supportedLanguages: Set<String> = ["en", "fr", "zh"]
    private let sent = Locked<[AppleModelRequest]>(initialState: [])
    var requests: [AppleModelRequest] { sent.withLock { $0 } }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        sent.withLock { $0.append(request) }
        let marked = "<reply>OK</reply>\n<reply>Fine</reply>\n<reply>Sure</reply>"
        let answer = request.instructions.contains("<reply>") ? marked : "OK"
        return AsyncThrowingStream { continuation in
            continuation.yield(AppleModelSnapshot(text: answer))
            continuation.finish()
        }
    }

    var texts: [String] {
        requests.map { ([$0.instructions, $0.prompt] + $0.examples.flatMap { [$0.prompt, $0.response] }).joined(separator: "\n") }
    }
}

fileprivate final class PMContextPage: @unchecked Sendable {
    static let secret = "Page secret: account 99-1234"
    private let state = Locked<(woken: Int, read: Int)>(initialState: (0, 0))
    var woken: Int { state.withLock { $0.woken } }
    var read: Int { state.withLock { $0.read } }

    var source: PageSource {
        PageSource(wake: { [self] in state.withLock { $0.woken += 1 } }, release: {}) { [self] in
            { [self] in
                state.withLock { $0.read += 1 }
                return PageContext(url: "https://bank.example.com", title: "Bank", selection: Self.secret, visible: Self.secret)
            }
        }
    }
}

fileprivate enum PMContext {
    static let onePassword = "com.1password.1password"
    static let bitwarden = "com.bitwarden.desktop"
    static let windowsOnePassword = "win:1password.exe"
    static let passwordManagers = [onePassword, bitwarden, windowsOnePassword]
    static let terminalApp = "com.apple.Terminal"
    static let editor = "com.apple.TextEdit"

    static let note = "Vault note: recovery words maple orbit lantern"
    static let before = "Bank PIN 4921, keep it safe. "
    static let after = " Safe combination 33-12-08."

    enum Field: CaseIterable { case selected, caretInside }

    static func host(app: String, terminal: Bool = false, field: Field, model: PMContextModel,
                     page: PMContextPage? = nil) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.provider = .apple
        config.setOrder([Language.english, .chinese])
        config.setOrder([OutputLanguage.english, OutputLanguage("fr")])
        let fixed = config
        var services = SessionServices(
            converter: Converter(loadConfig: { fixed }, loadJargon: { _ in [] }, appleModel: model),
            loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.programInstalled = { _ in true }
        if let page { services.page = { _ in page.source } }
        let host = FakeHost(services: services)
        host.app = app
        host.terminal = terminal
        host.appTypesKeys = true
        switch field {
        case .selected:
            host.document = note
            host.selection = 0..<(note as NSString).length
        case .caretInside:
            host.document = before + after
            let caret = (before as NSString).length
            host.selection = caret..<caret
        }
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    static func write(_ host: FakeHost, _ command: String, typed: String = "", run: Bool = true) {
        host.type("@" + command)
        host.press(FakeHost.tab)
        if !typed.isEmpty { host.type(typed) }
        if run { host.press(FakeHost.enter) }
    }

    @discardableResult
    static func requests(_ host: FakeHost, _ model: PMContextModel, expected: Bool) -> [String] {
        host.settle(timeout: expected ? 5 : 0.4) { expected && !model.requests.isEmpty }
        return model.texts
    }

    static func leaks(_ texts: [String]) -> [String] {
        let secrets = [note, "maple orbit", "4921", "33-12-08", PMContextPage.secret]
        return secrets.filter { secret in texts.contains { $0.contains(secret) } }
    }

    static func toldNoPasswordField(_ host: FakeHost) -> FakeHost {
        host.send(.passwordField(false, focus: host.session.fieldSession))
        return host
    }

    static func selectionWanted(_ host: FakeHost) -> Bool {
        var told = FieldContext(read: .secure)
        var wants = host.session.fieldWants(for: FakeHost.at, given: told)
        if wants.contains(.beforeCaret) {
            told.read.insert(.beforeCaret)
            told.beforeCaret = host.context.beforeCaret
            wants.formUnion(host.session.fieldWants(for: FakeHost.at, given: told))
        }
        return !wants.isDisjoint(with: [.selection, .selectedRange])
    }

    struct Seen: Equatable, CustomStringConvertible {
        var draft: String
        var command: String?
        var marked: String
        var selection: String?
        var panel: PanelModel?
        var notice: String?
        var selectionReads: Int
        var requests: [String]

        var description: String {
            "draft \(draft.debugDescription), command \(command ?? "none"), marked \(marked.debugDescription), selection "
                + "\(selection?.debugDescription ?? "none"), notice \(notice?.debugDescription ?? "none"), selection reads "
                + "\(selectionReads), requests \(requests), panel \(panel.map { String(describing: $0) } ?? "none")"
        }
    }

    struct Keys {
        var name: String
        var requests: Bool
        var press: (FakeHost) -> Void
    }

    static var scenarios: [Keys] {
        [
            Keys(name: "@", requests: false) { $0.type("@") },
            Keys(name: "@improve", requests: false) { $0.type("@improve") },
            Keys(name: "@improve ⇥ ⏎", requests: false) { write($0, "improve") },
            Keys(name: "@translate ⇥ hello ⏎", requests: true) { write($0, "translate", typed: "hello") },
            Keys(name: "@reply ⇥ ⏎", requests: false) { write($0, "reply") },
            Keys(name: "@reply ⇥ ok ⏎", requests: true) { write($0, "reply", typed: "ok") },
            Keys(name: "@question ⇥ what is it ⏎", requests: true) { write($0, "question", typed: "what is it") },
        ]
    }

    static var emptyReply: Keys { Keys(name: "@reply ⇥ ⏎", requests: false) { write($0, "reply") } }

    static func withoutTheNoteDestination(_ panel: PanelModel?) -> PanelModel? {
        let words = "Save a note to "
        var panel = panel
        for index in panel?.rows.indices ?? 0..<0 where panel?.rows[index].text == "note" && panel?.rows[index].comment.hasPrefix(words) == true {
            panel?.rows[index].comment = words
        }
        return panel
    }

    static let selectionStays = "⏎ do it · ↑↓ choose · Esc cancel, the selection stays"
    static let footersOfTheList = [
        "⏎ do it · ↑↓ choose · Esc as typed", "Type a command's name, or what you want · ⏎ / Tab pick · ↑↓ choose · Esc cancel",
    ]

    static func withTheSelectionKept(_ seen: Seen) -> Seen {
        var seen = seen
        guard let footer = seen.panel?.footer, footersOfTheList.contains(footer) else { return seen }
        seen.panel?.footer = selectionStays
        for index in seen.panel?.hints.indices ?? 0..<0 where seen.panel?.hints[index].key == "Esc" {
            seen.panel?.hints[index].text = "cancel, the selection stays"
        }
        return seen
    }

    static func seen(_ keys: Keys, app: String, terminal: Bool = false, field: Field, page: PMContextPage? = nil) -> Seen {
        let model = PMContextModel()
        let host = host(app: app, terminal: terminal, field: field, model: model, page: page)
        keys.press(host)
        let shown = Seen(draft: host.composer.draft, command: host.composer.draftCommand?.name, marked: host.marked,
                         selection: host.composer.selection?.text, panel: withoutTheNoteDestination(host.panel), notice: host.noticeAlone,
                         selectionReads: host.selectionReads.count, requests: [])
        var seen = shown
        seen.requests = requests(host, model, expected: keys.requests)
        return seen
    }
}

@Suite(.serialized)
struct PasswordManagerContextTests {
    @Test func premise_theAppsArePasswordManagers() {
        for app in PMContext.passwordManagers {
            #expect(PasswordManagers.contains(app), "\(app)")
        }
        #expect(!PasswordManagers.contains(PMContext.editor) && !PasswordManagers.contains(PMContext.terminalApp))
    }

    @Test func selectionIsNeverReadInAPasswordManager() async {
        await withInterfaceLanguage("en") {
            for app in PMContext.passwordManagers {
                let asked = PMContext.host(app: app, field: .selected, model: PMContextModel())
                #expect(!PMContext.selectionWanted(asked), "\(app): \"@\" asks for the selection")

                let told = PMContext.host(app: app, field: .selected, model: PMContextModel())
                told.press(FakeHost.at)
                #expect(told.composer.isComposing, "\(app): \"@\" starts a command")
                #expect(told.composer.selection == nil, "\(app): the command works on the selection: \(String(describing: told.composer.selection))")
                #expect(PMContext.leaks([String(describing: told.panel), told.marked]).isEmpty,
                        "\(app): the panel shows the note: \(String(describing: told.panel))")
                #expect(told.document == PMContext.note, "\(app): the field's text changed: \(told.document)")

                let after = PMContext.host(app: app, field: .selected, model: PMContextModel())
                var context = after.context
                context.selection = nil
                context.selectionFollows = true
                after.press(FakeHost.at, with: context)
                #expect(after.selectionReads.isEmpty && !after.composer.selectionPending,
                        "\(app): the selection is read after the key: \(after.selectionReads)")
                #expect(after.composer.selection == nil)
            }
        }
    }

    @Test func aPasswordManagerGivesWhatATerminalGives() async {
        await withInterfaceLanguage("en") {
            for field in PMContext.Field.allCases {
                for keys in PMContext.scenarios {
                    let terminal = PMContext.seen(keys, app: PMContext.terminalApp, terminal: true, field: field)
                    #expect(PMContext.leaks(terminal.requests).isEmpty, "the terminal itself sent the field's text: \(terminal)")
                    #expect(terminal.requests.isEmpty != keys.requests, "\(field), \(keys.name) in the terminal: \(terminal)")
                    let expected = field == .selected ? PMContext.withTheSelectionKept(terminal) : terminal
                    for app in PMContext.passwordManagers {
                        let manager = PMContext.seen(keys, app: app, field: field)
                        let leaks = PMContext.leaks([manager.panel?.footer ?? ""])
                        #expect(leaks == [], "\(app), \(keys.name): \(manager)")
                        #expect(manager == expected, """
                            \(app), \(field), \(keys.name): not what a terminal gives
                              password manager: \(manager)
                              terminal:         \(terminal)
                            """)
                    }
                }
            }
        }
    }

    @Test func replySendsNoTextAroundTheCaret() async {
        await withInterfaceLanguage("en") {
            let terminal = PMContext.seen(PMContext.emptyReply, app: PMContext.terminalApp, terminal: true, field: .caretInside)
            #expect(terminal.requests.isEmpty, "the terminal itself sent something: \(terminal)")
            for app in PMContext.passwordManagers {
                let model = PMContextModel()
                let host = PMContext.host(app: app, field: .caretInside, model: model)
                PMContext.write(host, "reply", typed: "ok")
                let sent = PMContext.requests(host, model, expected: true)
                #expect(!sent.isEmpty, "\(app): @reply ok sent nothing")
                #expect(sent.contains { $0.contains("ok") }, "\(app): what was typed isn't sent: \(sent)")
                #expect(PMContext.leaks(sent).isEmpty, "\(app): the field's text was sent: \(PMContext.leaks(sent))")

                let empty = PMContext.seen(PMContext.emptyReply, app: app, field: .caretInside)
                #expect(empty.requests.isEmpty, "\(app): @reply with nothing typed sent: \(empty.requests)")
                #expect(empty == terminal, """
                    \(app): @reply with nothing typed isn't what a terminal shows
                      password manager: \(empty)
                      terminal:         \(terminal)
                    """)
            }
        }
    }

    @Test func replyDoesNotAskForTheFieldsText() async {
        await withInterfaceLanguage("en") {
            for app in PMContext.passwordManagers {
                let host = PMContext.host(app: app, field: .caretInside, model: PMContextModel())
                PMContext.write(host, "reply", typed: "ok", run: false)
                #expect(host.composer.draftCommand == .reply)
                for key in [FakeHost.enter, FakeHost.space] {
                    let asked = host.session.fieldWants(for: key, given: FieldContext(read: .secure))
                    #expect(!asked.contains(.text), "\(app): \(key.characters.debugDescription) asks for the field's text: \(asked)")
                }
                #expect(host.fieldReads == 0, "\(app): the field was read after a pause \(host.fieldReads) times")
            }
        }
    }

    @Test func noPageIsReadInAPasswordManager() async {
        await withInterfaceLanguage("en") {
            let terminalPage = PMContextPage()
            let terminal = PMContext.seen(PMContext.emptyReply, app: PMContext.terminalApp, terminal: true, field: .caretInside,
                                          page: terminalPage)
            #expect(terminalPage.woken == 0 && terminalPage.read == 0 && PMContext.leaks(terminal.requests).isEmpty,
                    "the terminal itself took the page (woken \(terminalPage.woken), read \(terminalPage.read)): \(terminal)")
            for app in PMContext.passwordManagers {
                let page = PMContextPage()
                let manager = PMContext.seen(PMContext.emptyReply, app: app, field: .caretInside, page: page)
                #expect(page.woken == 0 && page.read == 0, "\(app): the page was woken \(page.woken), read \(page.read) times")
                #expect(PMContext.leaks(manager.requests).isEmpty, "\(app): sent \(manager.requests)")
                #expect(manager == terminal, """
                    \(app): @reply with nothing typed isn't what a terminal shows
                      password manager: \(manager)
                      terminal:         \(terminal)
                    """)
            }

            let page = PMContextPage()
            let model = PMContextModel()
            Features.$frontContextInTests.withValue(false) {
                let host = PMContext.host(app: PMContext.editor, field: .caretInside, model: model, page: page)
                PMContext.write(host, "reply")
                host.settle(timeout: 5) { !model.requests.isEmpty }
            }
            #expect(page.read > 0, "the editor's page wasn't read")
            #expect(model.texts.contains { $0.contains(PMContextPage.secret) }, "the editor's page wasn't sent: \(model.texts)")
        }
    }

    @Test func typedTextIsSentAndNotTheSelection() async {
        await withInterfaceLanguage("en") {
            for app in PMContext.passwordManagers {
                for (command, typed) in [("translate", "hello"), ("question", "what is the capital of France")] {
                    let model = PMContextModel()
                    let host = PMContext.host(app: app, field: .selected, model: model)
                    PMContext.write(host, command, typed: typed)
                    let sent = PMContext.requests(host, model, expected: true)
                    #expect(sent.contains { $0.contains(typed) }, "\(app) @\(command): \"\(typed)\" isn't sent: \(sent)")
                    #expect(PMContext.leaks(sent).isEmpty, "\(app) @\(command): the selected note was sent: \(PMContext.leaks(sent))")
                    #expect(host.noticeAlone != InputSession.aiRefusal, "\(app) @\(command): refused as an app with no AI")
                }
            }
        }
    }

    @Test func commandsStayAvailableInAPasswordManager() async {
        await withInterfaceLanguage("en") {
            for app in PMContext.passwordManagers {
                let rows = PMContext.host(app: app, field: .caretInside, model: PMContextModel())
                rows.type("@hello")
                #expect(rows.composer.oneAtRows.contains { $0.command?.usesAI == true },
                        "\(app): no AI row: \(rows.composer.oneAtRows.map(\.id))")

                for (command, typed) in [("translate", "hello"), ("question", "what time is it in Paris")] {
                    let model = PMContextModel()
                    let host = PMContext.host(app: app, field: .caretInside, model: model)
                    PMContext.write(host, command, typed: typed)
                    let sent = PMContext.requests(host, model, expected: true)
                    #expect(sent.contains { $0.contains(typed) }, "\(app) @\(command): not sent: \(sent)")
                    #expect(host.noticeAlone != InputSession.aiRefusal, "\(app) @\(command): refused as an app with no AI")
                    #expect(host.noticeAlone?.hasPrefix("Secure input is on") != true,
                            "\(app) @\(command): refused as a password field: \(String(describing: host.noticeAlone))")
                    #expect(host.document == PMContext.before + PMContext.after,
                            "\(app) @\(command): went into the field as typed: \(host.document)")
                }
            }
        }
    }

    @Test func outsidePasswordManagersTheSelectionIsStillUsed() async throws {
        try await withInterfaceLanguage("en") {
            let asked = PMContext.toldNoPasswordField(PMContext.host(app: PMContext.editor, field: .selected, model: PMContextModel()))
            try #require(asked.session.passwordField == .no, "told none: \(String(describing: asked.session.passwordField))")
            #expect(PMContext.selectionWanted(asked), "\"@\" asks for the selection")
            let host = PMContext.toldNoPasswordField(PMContext.host(app: PMContext.editor, field: .selected, model: PMContextModel()))
            host.press(FakeHost.at)
            #expect(host.composer.selection?.text == PMContext.note, "\(String(describing: host.composer.selection))")

            let model = PMContextModel()
            let translate = PMContext.toldNoPasswordField(PMContext.host(app: PMContext.editor, field: .selected, model: model))
            PMContext.write(translate, "translate")
            let sent = PMContext.requests(translate, model, expected: true)
            #expect(sent.contains { $0.contains(PMContext.note) }, "the selection isn't translated: \(sent)")

            let replyModel = PMContextModel()
            let reply = PMContext.toldNoPasswordField(PMContext.host(app: PMContext.editor, field: .caretInside, model: replyModel))
            PMContext.write(reply, "reply", typed: "ok", run: false)
            #expect(reply.session.fieldWants(for: FakeHost.enter, given: FieldContext(read: .secure)).contains(.text))
            reply.press(FakeHost.enter)
            let replied = PMContext.requests(reply, replyModel, expected: true)
            #expect(replied.contains { $0.contains("4921") && $0.contains("33-12-08") }, "the text around the caret isn't sent: \(replied)")
        }
    }

    @Test func aRealPasswordFieldOrSecureInputIsUnchanged() async {
        await withInterfaceLanguage("en") {
            for app in PMContext.passwordManagers {
                let model = PMContextModel()
                let known = PMContext.host(app: app, field: .caretInside, model: model)
                known.document = ""
                known.selection = nil
                known.send(.passwordField(true, focus: known.session.fieldSession))
                #expect(known.session.nothingLeavesDevice(), "\(app): not a known password field")
                PMContext.write(known, "question", typed: "what", run: false)
                #expect(!known.press(FakeHost.enter), "\(app): ⏎ doesn't go on to the password field")
                #expect(known.document == "@question what" && !known.composer.isComposing, "\(app): \(known.document)")
                #expect(known.noticeAlone?.hasPrefix("Secure input is on") == true, "\(app): \(String(describing: known.noticeAlone))")
                #expect(PMContext.requests(known, model, expected: false).isEmpty, "\(app): a request was sent")

                let secure = PMContext.host(app: app, field: .selected, model: PMContextModel())
                secure.secure = true
                #expect(!secure.press(FakeHost.at), "\(app): \"@\" was taken during secure input")
                #expect(!secure.composer.isComposing && secure.composer.selection == nil, "\(app): composed during secure input")
                #expect(secure.document == "@", "\(app): \"@\" didn't go in over the selection: \(secure.document)")
            }
        }
    }

    @Test func autocompleteAndLearningStayOff() {
        for app in PMContext.passwordManagers {
            let field = FieldInfo(app: app)
            #expect(Autocomplete.blocker(in: field, secureInput: false, config: .default, composing: false, translating: false)
                == .passwordManager, "\(app)")
            #expect(!EnglishWords.mayLearn(in: field, secureInput: false, config: { .default }), "\(app)")
        }
        #expect(Autocomplete.blocker(in: FieldInfo(app: PMContext.editor), secureInput: false, config: .default, composing: false,
                                     translating: false) == nil)
    }
}
