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

    static let notepad = "win:notepad.exe"
    static let tab = KeyEvent(keyCode: VirtualKey.tab, characters: "\t")
    static let escape = KeyEvent(keyCode: VirtualKey.escape, characters: "\u{1B}")
    static let left = KeyEvent(keyCode: VirtualKey.left, characters: "\u{F702}")
    static let undo = KeyEvent(keyCode: 0x06, characters: "z", charactersIgnoringModifiers: "z", modifiers: .control)

    let http = StubHTTP()
    let config: Locked<Config>
    let line: AutocompleteLine
    var before = ""
    var after: String? = ""
    var selects = false
    private(set) var ghost: String?
    private(set) var actions: [AutocompleteLine.Action] = []
    private(set) var reads = 0
    private var waits: [Int] = []
    private var received = 0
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
        line = AutocompleteLine(store: AutocompleteStore(), converter: converter, loadSettings: { config.withLock { $0 } },
                                uptime: { time.withLock { $0 } }, deliver: { event in events.withLock { $0.append(event) } })
    }

    deinit { line.close() }

    static func completion(_ text: String) -> StubURLProtocol.Response {
        StubURLProtocol.Response(status: 200, headers: ["Content-Type": "text/event-stream"],
                                 chunks: [Data("data: {\"text\":\"\(text)\"}\n\ndata: {\"stop\":\"end_turn\"}\n\n".utf8)])
    }

    var field: AutocompleteLine.Field {
        let caret = before.utf16.count
        return AutocompleteLine.Field(before: before, after: after, selection: selects ? 0..<caret : caret..<caret, selects: selects)
    }

    var asksTheCloud: Bool {
        config.withLock { $0.autocomplete && $0.cloudAutocompleteMac != nil }
    }

    func focus(_ app: String = notepad, terminal: Bool = false, secure: Bool = false, keepsNothing: Bool = false) {
        take(line.focus(FieldInfo(app: app, terminal: terminal, secure: secure), keepsNothing: keepsNothing))
    }

    func focusAndLookUpTheSignIn() async {
        focus()
        #expect(await settle { received > 0 }, "the sign-in is looked up")
    }

    @discardableResult
    func press(_ event: KeyEvent) -> Bool {
        let (handled, actions) = line.key(event, in: field)
        take(actions)
        guard !handled else { return true }
        let typed = event.modifiers.contains(.control) ? "" : event.printableText ?? ""
        before += typed
        take(line.typed(event, handled: false, inserted: typed, composing: false))
        return false
    }

    func type(_ text: String) {
        for character in text {
            pass(0.15)
            press(KeyEvent(keyCode: 0, characters: String(character)))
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
        for token in ended { take(line.received(.timer(.autocomplete(token)))) }
    }

    func changeSettings(_ change: (inout Config) -> Void) {
        config.withLock { change(&$0) }
        take(line.settingsChanged())
    }

    func leave() { take(line.leave()) }

    func settle(_ seconds: TimeInterval = 20, _ holds: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let arrived = events.withLock { events in
                defer { events = [] }
                return events
            }
            for event in arrived { take(line.received(event)) }
            received += arrived.count
            if holds() { return true }
            guard Date() < end else { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func nothingGoes() async -> Bool { await !settle(0.3) { !http.allRequests.isEmpty } }

    private func take(_ actions: [AutocompleteLine.Action]) {
        self.actions += actions
        for action in actions {
            switch action {
            case let .show(text): ghost = text
            case .hide: ghost = nil
            case let .put(text): before += text
            case let .wait(token, _): waits.append(token)
            case .notice: break
            case let .read(id):
                reads += 1
                take(line.read(field, id: id))
            }
        }
    }
}
