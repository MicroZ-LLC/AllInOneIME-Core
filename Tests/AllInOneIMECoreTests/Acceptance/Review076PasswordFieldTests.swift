import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

private final class Review076Model: AppleModelBackend, @unchecked Sendable {
    let availability = AppleModelAvailability.available
    let contextSize = 4096
    let supportedLanguages: Set<String> = ["en", "fr", "zh"]
    private let sent = Locked<[AppleModelRequest]>(initialState: [])
    var requests: [AppleModelRequest] { sent.withLock { $0 } }

    func respond(to request: AppleModelRequest) -> AsyncThrowingStream<AppleModelSnapshot, Error> {
        sent.withLock { $0.append(request) }
        return AsyncThrowingStream { continuation in
            continuation.yield(AppleModelSnapshot(text: "OK"))
            continuation.finish()
        }
    }

    var texts: [String] {
        requests.map { ([$0.instructions, $0.prompt] + $0.examples.flatMap { [$0.prompt, $0.response] }).joined(separator: "\n") }
    }
}

private enum Review076Field {
    static let editor = "com.example.editor"
    static let passwordManagers = ["com.1password.1password", "com.bitwarden.desktop"]
    static let before = "hunter2-PIN-4921\n"
    static let after = " safe-combination-33-12-08"
    static let secrets = ["hunter2", "4921", "33-12-08"]

    static func macContext(_ host: FakeHost, for key: KeyEvent) -> FieldContext {
        let full = host.context
        var told = FieldContext(field: FieldInfo(app: host.app, terminal: host.terminal))
        while true {
            let missing = host.session.fieldWants(for: key, given: told).subtracting(told.read)
            if missing.isEmpty { return told }
            told.read.formUnion(missing)
            if missing.contains(.secure) { told.secure = full.secure }
            if missing.contains(.selectedRange) { told.selectedRange = full.selectedRange }
            if missing.contains(.selection) { told.selection = full.selection }
            if missing.contains(.beforeCaret) { told.beforeCaret = full.beforeCaret }
            if missing.contains(.text) { told.text = full.text }
            if missing.contains(.passwordField) { (told.passwordFieldUnknown, told.passwordFieldFollows) = (true, true) }
        }
    }

    static func key(_ character: Character) -> KeyEvent {
        character == "@" ? FakeHost.at : character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character))
    }
}

@Suite(.serialized)
struct Review076PasswordFieldPendingTests {
    private func host(model: Review076Model, passwordField: Bool) -> FakeHost {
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
        services.englishDictionary = { EnglishDictionary(["hello", "world"]) }
        let host = FakeHost(services: services)
        host.app = Review076Field.editor
        host.appTypesKeys = true
        host.passwordField = passwordField
        host.fieldReadsWait = true
        host.document = Review076Field.before + Review076Field.after
        host.caretOffset = (Review076Field.before as NSString).length
        host.focus()
        host.composer.setInputMode(.english)
        return host
    }

    private func press(_ host: FakeHost, _ key: KeyEvent) {
        host.press(key, with: Review076Field.macContext(host, for: key))
    }

    private func writeReply(_ host: FakeHost) {
        for character in "@reply" { press(host, Review076Field.key(character)) }
        press(host, FakeHost.tab)
        for character in "ok" { press(host, Review076Field.key(character)) }
    }

    private func leaks(_ texts: [String]) -> [String] {
        Review076Field.secrets.filter { secret in texts.contains { $0.contains(secret) } }
    }

    enum Pending: CaseIterable {
        case follows
        case notRead
    }

    private func everythingButThePasswordField(_ host: FakeHost, _ pending: Pending) -> FieldContext {
        var context = host.context
        context.field = FieldInfo(app: host.app, terminal: host.terminal)
        switch pending {
        case .follows: (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true)
        case .notRead: context.read.remove(.passwordField)
        }
        return context
    }

    @Test(arguments: Pending.allCases)
    func replyReadsNoTextWhileThePasswordFieldAnswerIsPending(_ pending: Pending) async throws {
        try await withInterfaceLanguage("en") {
            let model = Review076Model()
            let host = host(model: model, passwordField: true)
            writeReply(host)
            try #require(host.passwordFieldReads == 1, "the shell was asked once whether it's a password field: \(host.passwordFieldReads)")
            try #require(host.session.passwordField == nil, "not told yet: \(String(describing: host.session.passwordField))")
            try #require(host.composer.draftCommand == .reply, "the draft is @reply's: \(host.composer.draft)")

            for key in [FakeHost.enter, FakeHost.space] {
                let asked = host.session.fieldWants(for: key, given: FieldContext(read: .secure, field: FieldInfo(app: host.app)))
                #expect(!asked.contains(.text),
                        "\(key.characters.debugDescription) asks for the field's text while the answer is pending: \(asked)")
            }
            let told = everythingButThePasswordField(host, pending)
            try #require(told.read.contains(.text) && told.text == FieldText(before: Review076Field.before, after: Review076Field.after),
                         "the key tells the text around the caret: \(String(describing: told.text))")
            host.press(FakeHost.enter, with: told)
            try #require(host.session.passwordField == nil, "still not told: \(String(describing: host.session.passwordField))")
            #expect(host.settle(timeout: 5) { !model.requests.isEmpty }, "@reply ok sent nothing while the answer was pending")
            #expect(leaks(model.texts).isEmpty, "the field's text was sent while the answer was pending: \(leaks(model.texts))")
            #expect(host.noticeAlone != InputSession.aiRefusal, "refused as an app with no AI")
            #expect(host.noticeAlone?.hasPrefix("Secure input is on") != true,
                    "refused as a password field: \(String(describing: host.noticeAlone))")
            #expect(host.document == Review076Field.before + Review076Field.after, "went into the field as typed: \(host.document)")
            #expect(!host.document.contains("@reply"), "the draft was typed into the field: \(host.document)")

            host.answerFieldReads()
            #expect(host.session.passwordField == .yes)
            host.settle(timeout: 0.5) { false }
            #expect(leaks(model.texts).isEmpty, "the field's text was sent: \(leaks(model.texts))")
        }
    }

    @Test func replyStillReadsTheTextOnceToldItIsNoPasswordField() async throws {
        try await withInterfaceLanguage("en") {
            let model = Review076Model()
            let host = host(model: model, passwordField: false)
            writeReply(host)
            try #require(host.passwordFieldReads == 1 && host.session.passwordField == nil)
            host.answerFieldReads()
            #expect(host.session.passwordField == .no)
            #expect(host.session.fieldWants(for: FakeHost.enter, given: FieldContext(read: .secure)).contains(.text))
            host.press(FakeHost.enter)
            #expect(host.settle(timeout: 5) { !model.requests.isEmpty }, "@reply ok sent nothing")
            #expect(model.texts.contains { $0.contains("4921") && $0.contains("33-12-08") }, "the text around the caret isn't sent: \(model.texts)")
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct Review076KeyWithoutActivateTests {
    final class Learned: @unchecked Sendable { var words: [String] = [] }

    private func context(_ host: FakeHost, app: String) -> FieldContext {
        var context = host.context
        context.field = FieldInfo(app: app)
        return context
    }

    private func type(_ text: String, _ host: FakeHost, app: String) {
        for character in text {
            let key = character == "\r" ? FakeHost.enter : Review076Field.key(character)
            let handled = host.press(key, with: context(host, app: app))
            if !handled, character != "\r" { host.document += String(character) }
        }
    }

    private func learningHost(_ learned: Learned) -> FakeHost {
        var config = Config.default
        config.uiLanguage = "en"
        config.setOrder([Language.chinese, .english])
        let fixed = config
        var services = SessionServices(loadSettings: { fixed })
        services.levelOne = { .engine(FakeEngine()) }
        services.englishDictionary = { EnglishDictionary(["hello", "world", "it", "we"]) }
        services.learnEnglishWord = { learned.words.append($0) }
        let host = FakeHost(services: services)
        host.app = Review076Field.editor
        host.focus()
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [.shift, .leftShift], timestamp: 100))
        host.modifiers(ModifierChange(key: .modifier(.shift, .left), modifiers: [], timestamp: 100.1))
        return host
    }

    @Test(arguments: Review076Field.passwordManagers)
    func nothingIsLearnedInAPasswordManagerTheSessionWasNotToldOf(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            let premise = Learned()
            let editor = learningHost(premise)
            try #require(editor.composer.inputLanguage == .english)
            type("we zorblax it. we zorblax it. ", editor, app: Review076Field.editor)
            try #require(premise.words == ["zorblax"], "the editor learns the word the second time: \(premise.words)")

            let learned = Learned()
            let host = learningHost(learned)
            type("we zorblax it. we zorblax it. ", host, app: app)
            #expect(learned.words.isEmpty, "\(app): learned from a password manager's field: \(learned.words)")
        }
    }

    private func leaveAndComeBack(_ host: FakeHost) {
        host.send(.blur)
        host.focus()
    }

    private func wordsHeld(_ host: FakeHost) -> [String] {
        var words = host.session.englishModeWords
        return words.leftField()
    }

    @Test(arguments: Review076Field.passwordManagers)
    func nothingIsLearnedOnLeavingAPasswordManagerTheSessionWasNotToldOf(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            let premise = Learned()
            let editor = learningHost(premise)
            try #require(editor.composer.inputLanguage == .english)
            type("we zorblax it. we zorblax\r", editor, app: Review076Field.editor)
            try #require(premise.words.isEmpty && wordsHeld(editor) == ["zorblax"],
                         "the editor holds the word Return ended: \(premise.words) \(wordsHeld(editor))")
            leaveAndComeBack(editor)
            try #require(premise.words == ["zorblax"], "the editor learns the word once the field is left: \(premise.words)")

            let learned = Learned()
            let host = learningHost(learned)
            type("we zorblax it. we zorblax\r", host, app: app)
            #expect(wordsHeld(host).isEmpty, "\(app): a word typed in a password manager's field is held: \(wordsHeld(host))")
            leaveAndComeBack(host)
            #expect(learned.words.isEmpty, "\(app): learned from a password manager's field on leaving it: \(learned.words)")

            let mixedWords = Learned()
            let mixed = learningHost(mixedWords)
            type("we zorblax it. ", mixed, app: Review076Field.editor)
            type("we zorblax\r", mixed, app: app)
            #expect(wordsHeld(mixed).isEmpty, "\(app): a word is held across fields: \(wordsHeld(mixed))")
            leaveAndComeBack(mixed)
            #expect(mixedWords.words.isEmpty, "\(app): learned from a password manager's field: \(mixedWords.words)")
        }
    }

    @Test(arguments: Review076Field.passwordManagers)
    func autocompleteStaysOffInAPasswordManagerTheSessionWasNotToldOf(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            func rig() -> (FakeHost, Review076Model) {
                var config = Config.default
                config.provider = .apple
                config.uiLanguage = "en"
                config.setOrder([Language.english])
                config.setOrder([OutputLanguage.english, .chinese])
                config.autocomplete = true
                let fixed = config
                let model = Review076Model()
                var services = SessionServices(converter: Converter(loadConfig: { fixed }, appleModel: model), loadSettings: { fixed })
                services.levelOne = { .engine(FakeEngine()) }
                let host = FakeHost(services: services)
                host.app = Review076Field.editor
                host.focus()
                return (host, model)
            }
            func pauses(_ host: FakeHost) -> [TimerID] { host.timers.filter { if case .autocomplete = $0 { true } else { false } } }
            func pauseEnds(_ host: FakeHost, _ model: Review076Model, expected: Bool) {
                host.fireTimers { if case .autocomplete = $0 { true } else { false } }
                host.settle(timeout: expected ? 5 : 0.5) { expected && !model.requests.isEmpty }
            }

            let (editor, editorModel) = rig()
            type("Hello wor", editor, app: Review076Field.editor)
            try #require(!pauses(editor).isEmpty, "autocomplete runs in the editor")
            pauseEnds(editor, editorModel, expected: true)
            try #require(editor.fieldReads > 0 && !editorModel.requests.isEmpty, "the editor's pause reads the field and asks")

            let (host, model) = rig()
            type("Hello wor", host, app: app)
            #expect(pauses(host).isEmpty, "\(app): a pause started for a password manager's field")
            #expect(host.session.autocomplete.typed.text.isEmpty, "\(app): what was typed there is kept for autocomplete")
            pauseEnds(host, model, expected: false)
            #expect(host.fieldReads == 0, "\(app): the field was read \(host.fieldReads) times")
            #expect(model.requests.isEmpty, "\(app): the AI was asked: \(model.texts)")
        }
    }

    @Test(arguments: Review076Field.passwordManagers)
    func noSuggestionRowsInAPasswordManagerTheSessionWasNotToldOf(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            let editorWorld = SuggestionsWorld()
            try editorWorld.github()
            let editor = editorWorld.field()
            for character in "#70" { editor.host.press(SuggestionKeys.key(character), with: context(editor.host, app: Review076Field.editor)) }
            try #require(editor.settle { !editor.issuesShown.isEmpty }, "the editor shows the issues")

            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            try #require(field.settle { world.runtime.loads.count == 1 }, "the focus's own load")
            let loadsBefore = world.runtime.loads.count
            for character in "#70" { field.host.press(SuggestionKeys.key(character), with: context(field.host, app: app)) }
            field.idle()
            #expect(field.rows.isEmpty, "\(app): rows show in a password manager's field: \(field.rows.map(\.text))")
            #expect(world.runtime.loads.count == loadsBefore, "\(app): the source list was loaded for it")
            #expect(world.runtime.queries.isEmpty, "\(app): typed text reached the source: \(world.runtime.queries)")
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is followed: \(field.host.session.suggesting.token)")

            field.host.press(SuggestionKeys.enter, with: context(field.host, app: app))
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is followed after Return: \(field.host.session.suggesting.token)")
            #expect(world.runtime.loads.count == loadsBefore, "\(app): the source list was loaded for it after Return")
            field.host.send(.blur)
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is kept once the field is left: \(field.host.session.suggesting.token)")
            field.host.focus()
            field.idle()
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is carried into the next field: \(field.host.session.suggesting.token)")
            #expect(field.rows.isEmpty, "\(app): rows show after the password manager's field: \(field.rows.map(\.text))")
            #expect(world.runtime.queries.isEmpty, "\(app): typed text reached the source: \(world.runtime.queries)")
        }
    }

    @Test(arguments: Review076Field.passwordManagers)
    func nothingTypedInAPasswordManagerIsFollowedPastReturnAndTheFieldLeft(_ app: String) async throws {
        try await withInterfaceLanguage("en") {
            func typed(_ text: String, in field: SuggestionsField, app: String) {
                for character in text { field.host.press(SuggestionKeys.key(character), with: context(field.host, app: app)) }
            }
            let editorWorld = SuggestionsWorld()
            try editorWorld.github()
            let editor = editorWorld.field()
            typed("hello #70", in: editor, app: Review076Field.editor)
            try #require(editor.settle { !editor.issuesShown.isEmpty }, "the editor shows the issues after a word")
            try #require(!editor.host.session.suggesting.token.isEmpty, "the editor follows what is typed")

            let world = SuggestionsWorld()
            try world.github()
            let field = world.field()
            typed("hello #70", in: field, app: app)
            field.host.press(SuggestionKeys.enter, with: context(field.host, app: app))
            field.idle()
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is followed: \(field.host.session.suggesting.token)")
            field.host.send(.blur)
            field.host.focus()
            field.idle()
            #expect(field.host.session.suggesting.token.isEmpty,
                    "\(app): what was typed there is carried into the next field: \(field.host.session.suggesting.token)")
            #expect(field.rows.isEmpty, "\(app): rows show: \(field.rows.map(\.text))")
            #expect(world.runtime.queries.isEmpty, "\(app): typed text reached the source: \(world.runtime.queries)")
        }
    }
}

@Suite(.serialized, SuggestionsOneAtATime())
struct Review076PasswordFieldToldLaterTests {
    private func fieldShowingRows() throws -> (SuggestionsWorld, SuggestionsField) {
        let world = SuggestionsWorld()
        try world.github()
        let field = world.field()
        field.type("#70")
        try #require(field.settle { !field.issuesShown.isEmpty }, "the issues show for #70")
        try #require(field.host.session.passwordField == .no, "told none with the key: \(String(describing: field.host.session.passwordField))")
        return (world, field)
    }

    @Test func rowsGoWhenTheShellLaterSaysItIsAPasswordField() async throws {
        try await withInterfaceLanguage("en") {
            let (world, field) = try fieldShowingRows()
            try #require(field.settle {
                world.store.queryInFlight(CompletionSourceKey(plugin: "github", source: "issues"), timeout: 60, now: world.clock.now) == nil
            }, "the key's own lookup")
            field.host.send(.passwordField(true, focus: field.host.session.fieldSession))
            try #require(field.host.session.passwordField == .yes)
            #expect(field.rows.isEmpty, "the rows stay up in a password field: \(field.rows.map(\.text))")
            #expect(field.host.session.suggesting.token.isEmpty, "what was typed is still followed: \(field.host.session.suggesting.token)")
            let queries = world.runtime.queries.count
            field.idle()
            #expect(field.rows.isEmpty && world.runtime.queries.count == queries, "rows or lookups after it was told")
        }
    }

    @Test func rowsGoWhenAReadOfTheFieldLaterSaysItIsAPasswordField() async throws {
        try await withInterfaceLanguage("en") {
            let (_, field) = try fieldShowingRows()
            var read = field.host.context
            read.field = FieldInfo(app: field.host.app, secure: true)
            field.host.send(.field(read, id: 1))
            try #require(field.host.session.passwordField == .yes)
            #expect(field.rows.isEmpty, "the rows stay up in a password field: \(field.rows.map(\.text))")
            #expect(field.host.session.suggesting.token.isEmpty, "what was typed is still followed: \(field.host.session.suggesting.token)")
        }
    }
}
