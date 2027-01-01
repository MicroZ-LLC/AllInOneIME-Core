import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

enum WindowsPC {
    static let id = "test-pc-one"

    static func whileOnIt<T>(_ body: () async throws -> T) async rethrows -> T {
        var platform = Platform.current
        platform.machineID = id
        return try await Platform.$override.withValue(platform, operation: body)
    }
}

final class WindowsAutocompleteLineRig {
    enum Cloud { case signedOut, signedIn, signedInWithoutAgreement }
    enum Standing { case here, notYet, elsewhere }

    enum Action: Equatable {
        case show(String)
        case hide
        case put(String)
        case read(id: Int)
        case wait(token: Int, seconds: TimeInterval)
        case notice(String)
    }

    struct Field: Equatable {
        var before: String
        var after: String?
        var selection: Range<Int>?
        var selects = false
    }

    static let notepad = "win:notepad.exe"
    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let undo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .control)

    let http = StubHTTP()
    let config: Locked<Config>
    let session: InputSession
    var before = ""
    var after: String? = ""
    var selects = false
    private(set) var ghost: String?
    private(set) var actions: [Action] = []
    private(set) var reads = 0
    private var waits: [Int] = []
    private var questions: [SessionOutput] = []
    private var afterKey = ""
    private var info = FieldInfo()
    private var place: Field?
    private let moved = Locked(initialState: false)
    private let interface = UIText.ScopedInterface(choice: "en")
    private let time = Locked<TimeInterval>(initialState: 1000)
    private let events = Locked<[SessionEvent]>(initialState: [])

    init(_ cloud: Cloud = .signedOut, on: Bool = true, answer: String = " tomorrow at noon.") {
        var first = Config.default
        first.uiLanguage = "en"
        first.setOrder([Language.english])
        first.autocomplete = on
        first.cloudAutocompleteMac = cloud == .signedInWithoutAgreement ? nil : WindowsPC.id
        config = Locked(initialState: first)
        http.register(host: HostedService.host ?? "", Self.completion(answer))
        let (config, time, events, signedIn) = (config, time, events, cloud != .signedOut)
        let converter = Converter(
            client: BedrockClient(session: http.session()), loadConfig: { config.withLock { $0 } },
            loadCredentials: { _ in throw ProviderError.missingKey(.bedrock) },
            loadKey: { provider, _ in provider == .hosted && signedIn ? "test-session-not-a-real-one" : nil },
            loadJargon: { _ in [] }, hasAWSProfile: { _ in false })
        var services = SessionServices(converter: converter, loadSettings: { config.withLock { $0 } })
        services.uptime = { time.withLock { $0 } }
        services.buttonUsedWithin = { [moved] _ in moved.withLock { $0 } }
        let composer = Composer(engine: LatinEngine())
        composer.modifierRoles = .windows
        session = Self.onWindows(interface) {
            InputSession(composer: composer, services: services, deliver: { event in events.withLock { $0.append(event) } })
        }
    }

    deinit { _ = handle(.close) }

    private static func onWindows<T>(_ interface: UIText.ScopedInterface, _ body: () -> T) -> T {
        var platform = Platform.current
        platform.terms = .windows
        return UIText.$scopedInterface.withValue(interface) { Platform.$override.withValue(platform, operation: body) }
    }

    static func completion(_ text: String) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                 chunks: [Data("data: {\"text\":\"\(text)\"}\n\ndata: {\"stop\":\"end_turn\"}\n\n".utf8)])
    }

    var field: Field {
        let caret = before.utf16.count
        return Field(before: before, after: after, selection: selects ? 0..<caret : caret..<caret, selects: selects)
    }

    var shown: String? {
        guard let suggestion = session.autocomplete.suggestion, !suggestion.hidden else { return nil }
        return suggestion.text
    }

    func standing(in field: Field) -> Standing {
        guard let shownFor = session.autocomplete.suggestion?.kept, !field.selects,
              field.after.map(Autocomplete.following) ?? shownFor.after == shownFor.after else { return .elsewhere }
        if field.before == shownFor.before { return .here }
        return field.before == String(shownFor.before.dropLast()) ? .notYet : .elsewhere
    }

    private var context: FieldContext {
        let now = field, beforeCaret = now.selects ? "" : now.before
        var told = FieldContext(read: [.secure, .passwordField, .selection, .beforeCaret, .selectedRange], secure: info.secure)
        told.selectedRange = now.selection
        told.selection = now.selects ? Composer.Selection(text: now.before, range: now.selection) : nil
        told.beforeCaret = beforeCaret.isEmpty ? .nothing : .text(beforeCaret)
        if let after = now.after {
            told.read.insert(.text)
            told.text = FieldText(before: beforeCaret, after: after)
        }
        return told
    }

    var asksTheCloud: Bool {
        config.withLock { $0.autocomplete && $0.cloudAutocompleteMac != nil }
    }

    func focus(_ app: String = notepad, terminal: Bool = false, secure: Bool = false, keepsNothing: Bool = false) {
        info = FieldInfo(app: app, terminal: terminal, secure: secure)
        info.keepsNothing = keepsNothing
        place = nil
        send(.focus(info))
    }

    func focusAndLookUpTheSignIn() async {
        focus()
        #expect(await settle { session.autocomplete.fastRoute != nil }, "the sign-in is looked up")
    }

    @discardableResult
    func press(_ event: KeyEvent) -> Bool {
        let now = field, caretMoved = now.selects || (place.map { $0 != now } ?? false)
        moved.withLock { $0 = caretMoved }
        let response = handle(.key(event, context))
        moved.withLock { $0 = false }
        take(response.outputs)
        if !response.handled { before += event.printableText ?? "" }
        before += afterKey
        (afterKey, place) = ("", field)
        answerQuestions()
        return response.handled
    }

    func type(_ text: String) {
        for character in text {
            pass(0.15)
            press(KeyEvent(keyCode: character == " " ? VirtualKey.space : 0, characters: String(character)))
        }
    }

    func pass(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }

    func pressTab() -> Bool {
        pass(0.5)
        return press(Self.tab)
    }

    func pauseEnds() {
        pass(1)
        let ended = waits
        waits = []
        for token in ended { send(.timer(.autocomplete(token))) }
    }

    func changeSettings(_ change: (inout Config) -> Void) {
        config.withLock { change(&$0) }
        send(.configChanged)
    }

    func leave() {
        place = nil
        send(.blur)
    }

    func settle(_ seconds: TimeInterval = 20, _ holds: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let arrived = events.withLock { events in
                defer { events = [] }
                return events
            }
            for event in arrived { send(event) }
            if holds() { return true }
            guard Date() < end else { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func nothingGoes() async -> Bool { await !settle(0.3) { !http.allRequests.isEmpty } }

    private func handle(_ event: SessionEvent) -> SessionResponse { Self.onWindows(interface) { session.handle(event) } }

    private func send(_ event: SessionEvent) {
        take(handle(event).outputs)
        answerQuestions()
    }

    private func take(_ outputs: [SessionOutput]) {
        for output in outputs {
            switch output {
            case let .ghost(text): show(text)
            case let .offer(offer): show(offer?.text)
            case let .commit(text):
                actions.append(.put(text))
                before += text
            case let .commitAfterKey(text):
                actions.append(.put(text))
                afterKey += text
            case let .startTimer(.autocomplete(token), seconds):
                actions.append(.wait(token: token, seconds: seconds))
                waits.append(token)
            case let .notice(text): actions.append(.notice(text))
            case let .readField(id, _):
                actions.append(.read(id: id))
                reads += 1
                questions.append(output)
            case .readPasswordField, .readCaretOffset, .readBeforeRun, .readSelection: questions.append(output)
            default: break
            }
        }
    }

    private func show(_ text: String?) {
        if let text { actions.append(.show(text)) } else { actions.append(.hide) }
        ghost = text
    }

    private func answerQuestions() {
        while !questions.isEmpty {
            let asked = questions
            questions = []
            for question in asked {
                if let event = answer(to: question) { take(handle(event).outputs) }
            }
        }
    }

    private func answer(to question: SessionOutput) -> SessionEvent? {
        switch question {
        case let .readField(id, focus):
            if !selects { place = field }
            return .field(context, id: id, focus: focus)
        case let .readPasswordField(focus): return .passwordField(info.secure, focus: focus)
        case let .readCaretOffset(id, focus): return .caretOffset(field.selection?.lowerBound, id: id, focus: focus)
        case let .readBeforeRun(id, focus): return .beforeRun(selects ? "" : before, id: id, focus: focus)
        case let .readSelection(id): return .selection(context.selection, id: id)
        default: return nil
        }
    }
}
