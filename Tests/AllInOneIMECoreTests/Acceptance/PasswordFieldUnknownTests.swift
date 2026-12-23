import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

fileprivate final class PWUnknownModel: AppleModelBackend, @unchecked Sendable {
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

fileprivate struct PWUnknownField {
    enum Told: CaseIterable {
        case unknown
        case pending
        case no
    }

    enum Text { case selected, caretInside, empty }

    static let editor = "com.apple.TextEdit"
    static let note = "Private note: recovery words maple orbit lantern"
    static let before = "Bank PIN 4921, keep it safe. "
    static let after = " Safe combination 33-12-08."

    let host: FakeHost
    let model = PWUnknownModel()
    let told: Told

    init(_ told: Told, text: Text) {
        self.told = told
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
        host = FakeHost(services: services)
        host.app = Self.editor
        host.appTypesKeys = true
        switch text {
        case .selected:
            host.document = Self.note
            host.selection = 0..<(Self.note as NSString).length
        case .caretInside:
            host.document = Self.before + Self.after
            let caret = (Self.before as NSString).length
            host.selection = caret..<caret
        case .empty:
            break
        }
        host.fieldReadsWait = told == .pending
        host.cannotTellPasswordField = told == .unknown
        host.focus()
        host.composer.setInputMode(.english)
        switch told {
        case .unknown: host.send(.passwordField(nil, focus: host.session.fieldSession))
        case .no: host.send(.passwordField(false, focus: host.session.fieldSession))
        case .pending: break
        }
    }

    var context: FieldContext {
        var context = host.context
        if told == .pending { (context.passwordFieldUnknown, context.passwordFieldFollows) = (true, true) }
        return context
    }

    @discardableResult
    func press(_ key: KeyEvent) -> Bool { host.press(key, with: context) }

    func type(_ text: String) {
        for character in text {
            press(character == "@" ? FakeHost.at : character == " " ? FakeHost.space : KeyEvent(keyCode: 0, characters: String(character)))
        }
    }

    func write(_ command: String, typed: String = "", run: Bool = true) {
        type("@" + command)
        press(FakeHost.tab)
        if !typed.isEmpty { type(typed) }
        if run { press(FakeHost.enter) }
    }

    @discardableResult
    func requests(expected: Bool) -> [String] {
        host.settle(timeout: expected ? FakeHost.patience : 0.4) { expected && !model.requests.isEmpty }
        return model.texts
    }

    func expectTold(_ comment: Comment, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!host.session.secureInputActive(), comment, sourceLocation: sourceLocation)
        switch told {
        case .unknown:
            #expect(host.session.passwordField == .unknown, comment, sourceLocation: sourceLocation)
        case .pending:
            #expect(host.session.passwordField == nil && host.passwordFieldReads == 1, comment, sourceLocation: sourceLocation)
        case .no:
            #expect(host.session.passwordField == .no, comment, sourceLocation: sourceLocation)
        }
    }

    var textWanted: Bool {
        host.session.fieldWants(for: FakeHost.enter, given: FieldContext(read: .secure)).contains(.text)
    }

    var selectionWanted: Bool {
        var told = FieldContext(read: .secure)
        var wants = host.session.fieldWants(for: FakeHost.at, given: told)
        if wants.contains(.beforeCaret) {
            told.read.insert(.beforeCaret)
            told.beforeCaret = host.context.beforeCaret
            wants.formUnion(host.session.fieldWants(for: FakeHost.at, given: told))
        }
        return !wants.isDisjoint(with: [.selection, .selectedRange])
    }

    static func leaks(_ texts: [String]) -> [String] {
        [note, "maple orbit", "4921", "33-12-08"].filter { secret in texts.contains { $0.contains(secret) } }
    }

    struct Seen: Equatable, CustomStringConvertible {
        var draft: String
        var command: String?
        var composing: Bool
        var panel: PanelModel?
        var notice: String?
        var document: String
        var requests: [String]

        var description: String {
            "draft \(draft.debugDescription), command \(command ?? "none"), composing \(composing), notice "
                + "\(notice?.debugDescription ?? "none"), document \(document.debugDescription), requests \(requests), "
                + "panel \(panel.map { String(describing: $0) } ?? "none")"
        }
    }

    func seen(requests expected: Bool) -> Seen {
        var seen = Seen(draft: host.composer.draft, command: host.composer.draftCommand?.name, composing: host.composer.isComposing,
                        panel: host.panel.map { ProcessWideNames.leftOut(of: $0) }, notice: host.noticeAlone, document: host.document, requests: [])
        seen.requests = requests(expected: expected)
        return seen
    }
}

@Suite(.serialized)
struct PasswordFieldUnknownTests {
    fileprivate typealias Field = PWUnknownField

    @Test func replyReadsNoTextWhereTheShellCouldNotTell() async {
        await withInterfaceLanguage("en") {
            let field = Field(.unknown, text: .caretInside)
            field.write("reply", typed: "ok", run: false)
            field.expectTold("the test field must be one the shell couldn't tell")
            #expect(field.host.composer.draftCommand == .reply)
            #expect(!field.textWanted, "⏎ on @reply asks for the text around the caret")
            field.press(FakeHost.enter)
            let sent = field.requests(expected: true)
            #expect(Field.leaks(sent).isEmpty, "the text around the caret was sent: \(Field.leaks(sent))")
            #expect(sent.contains { $0.contains("ok") }, "what was typed isn't sent: \(sent)")
            #expect(field.host.noticeAlone?.hasPrefix("Secure input is on") != true,
                    "refused as a known password field: \(String(describing: field.host.noticeAlone))")
        }
    }

    @Test func replyWithNothingTypedHasNothingToReplyToWhereTheShellCouldNotTell() async {
        await withInterfaceLanguage("en") {
            let empty = Field(.no, text: .empty)
            empty.write("reply")
            let nothing = empty.seen(requests: false)
            #expect(nothing.requests.isEmpty, "the reference itself sent something: \(nothing)")

            let field = Field(.unknown, text: .caretInside)
            field.write("reply")
            field.expectTold("the test field must be one the shell couldn't tell")
            var seen = field.seen(requests: false)
            #expect(seen.requests.isEmpty, "@reply with nothing typed sent: \(seen.requests)")
            #expect(seen.document == Field.before + Field.after, "the field's text changed: \(seen.document)")
            seen.document = nothing.document
            #expect(seen == nothing, """
                not what a field with nothing to read shows
                  couldn't tell: \(seen)
                  no text:       \(nothing)
                """)
        }
    }

    @Test func theSelectionIsNotReadWhereTheShellCouldNotTell() async {
        await withInterfaceLanguage("en") {
            let asked = Field(.unknown, text: .selected)
            asked.expectTold("the test field must be one the shell couldn't tell")
            #expect(!asked.selectionWanted, "\"@\" asks for the selection")

            let told = Field(.unknown, text: .selected)
            told.press(FakeHost.at)
            told.expectTold("the test field must be one the shell couldn't tell")
            #expect(told.host.composer.isComposing, "\"@\" starts a command")
            #expect(told.host.composer.selection == nil,
                    "the command works on the selection: \(String(describing: told.host.composer.selection))")
            #expect(Field.leaks([String(describing: told.host.panel), told.host.marked]).isEmpty,
                    "the panel shows the note: \(String(describing: told.host.panel))")
            #expect(told.host.document == Field.note, "the field's text changed: \(told.host.document)")

            let after = Field(.unknown, text: .selected)
            var context = after.context
            context.selection = nil
            context.selectionFollows = true
            after.host.press(FakeHost.at, with: context)
            #expect(after.host.selectionReads.isEmpty && !after.host.composer.selectionPending,
                    "the selection is read after the key: \(after.host.selectionReads)")
            #expect(after.host.composer.selection == nil)
        }
    }

    @Test func aCommandSendsNoSelectionWhereTheShellCouldNotTell() async {
        await withInterfaceLanguage("en") {
            let field = Field(.unknown, text: .selected)
            field.write("translate")
            field.expectTold("the test field must be one the shell couldn't tell")
            let sent = field.requests(expected: false)
            #expect(Field.leaks(sent).isEmpty, "the selection was sent: \(sent)")
            #expect(field.host.document == Field.note, "the field's text changed: \(field.host.document)")

            let typed = Field(.unknown, text: .selected)
            typed.write("translate", typed: "hello")
            let texts = typed.requests(expected: true)
            #expect(texts.contains { $0.contains("hello") }, "what was typed isn't sent: \(texts)")
            #expect(Field.leaks(texts).isEmpty, "the selection was sent: \(texts)")
        }
    }

    @Test func nothingIsReadWhileTheAnswerIsPending() async {
        await withInterfaceLanguage("en") {
            let reply = Field(.pending, text: .caretInside)
            reply.write("reply", typed: "ok", run: false)
            reply.expectTold("the test field must be asked about once and not told yet")
            #expect(reply.host.composer.draftCommand == .reply)
            #expect(!reply.textWanted, "⏎ on @reply asks for the text around the caret")
            reply.press(FakeHost.enter)
            reply.expectTold("no key waits for the answer")
            let sent = reply.requests(expected: true)
            #expect(Field.leaks(sent).isEmpty, "the text around the caret was sent: \(Field.leaks(sent))")
            #expect(sent.contains { $0.contains("ok") }, "what was typed isn't sent: \(sent)")

            let told = Field(.pending, text: .selected)
            told.press(FakeHost.at)
            told.expectTold("the test field must be asked about once and not told yet")
            #expect(told.host.composer.isComposing, "\"@\" starts a command")
            #expect(told.host.composer.selection == nil,
                    "the command works on the selection: \(String(describing: told.host.composer.selection))")
            #expect(told.host.document == Field.note, "the field's text changed: \(told.host.document)")

            let after = Field(.pending, text: .selected)
            var context = after.context
            context.selection = nil
            context.selectionFollows = true
            after.host.press(FakeHost.at, with: context)
            after.expectTold("the test field must be asked about once and not told yet")
            #expect(after.host.selectionReads.isEmpty && !after.host.composer.selectionPending,
                    "the selection is read after the key: \(after.host.selectionReads)")
            #expect(after.host.composer.selection == nil)
        }
    }

    @Test func aFieldToldNoPasswordFieldIsReadAsBefore() async {
        await withInterfaceLanguage("en") {
            let asked = Field(.no, text: .selected)
            asked.expectTold("the test field must be told none")
            #expect(asked.selectionWanted, "\"@\" doesn't ask for the selection")

            let told = Field(.no, text: .selected)
            told.press(FakeHost.at)
            told.expectTold("the test field must be told none")
            #expect(told.host.composer.selection?.text == Field.note, "\(String(describing: told.host.composer.selection))")

            let after = Field(.no, text: .selected)
            var context = after.context
            context.selection = nil
            context.selectionFollows = true
            after.host.press(FakeHost.at, with: context)
            #expect(after.host.selectionReads.count == 1, "the selection isn't read after the key: \(after.host.selectionReads)")

            let translate = Field(.no, text: .selected)
            translate.write("translate")
            let translated = translate.requests(expected: true)
            #expect(translated.contains { $0.contains(Field.note) }, "the selection isn't translated: \(translated)")

            let reply = Field(.no, text: .caretInside)
            reply.write("reply", typed: "ok", run: false)
            reply.expectTold("the test field must be told none")
            #expect(reply.textWanted, "⏎ on @reply doesn't ask for the text around the caret")
            reply.press(FakeHost.enter)
            let replied = reply.requests(expected: true)
            #expect(replied.contains { $0.contains("4921") && $0.contains("33-12-08") && $0.contains("ok") },
                    "the text around the caret isn't sent: \(replied)")
        }
    }
}
