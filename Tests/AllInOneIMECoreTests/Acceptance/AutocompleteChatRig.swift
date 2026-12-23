import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

final class ChatReaderStub: @unchecked Sendable {
    typealias Read = @Sendable (_ stopped: @escaping @Sendable () -> Bool) -> [ChatTranscript.Message]

    private struct State {
        var runs = 0
        var ended = 0
        var onMain = 0
        var read: Read = { _ in [] }
        var stopped: (@Sendable () -> Bool)?
    }

    private let state = Locked(initialState: State())
    private let gate = DispatchSemaphore(value: 0)
    let apps = Locked<Set<String>>(initialState: [])

    var runs: Int { state.withLock { $0.runs } }
    var ended: Int { state.withLock { $0.ended } }
    var ranOnMain: Bool { state.withLock { $0.onMain > 0 } }
    var isRunning: Bool { runs > ended }
    var isStopped: Bool { state.withLock { $0.stopped }?() ?? false }

    func gives(_ messages: [ChatTranscript.Message]) { state.withLock { $0.read = { _ in messages } } }

    func holds(_ messages: [ChatTranscript.Message]) {
        let gate = gate
        state.withLock { $0.read = { _ in
            _ = gate.wait(timeout: .now() + FakeHost.patience)
            return messages
        } }
    }

    func release() { gate.signal() }

    func reader(for app: String?) -> Autocomplete.MessagesReader? {
        guard let app, apps.withLock({ $0.contains(app.lowercased()) }) else { return nil }
        return { [self] stopped in
            let read = state.withLock { state in
                state.runs += 1
                state.onMain += Thread.isMainThread ? 1 : 0
                state.stopped = stopped
                return state.read
            }
            defer { state.withLock { $0.ended += 1 } }
            return read(stopped)
        }
    }
}

final class UsedInputs: @unchecked Sendable {
    enum Kind: String, Sendable, CaseIterable { case click, scroll, systemShortcut }

    private let clock: ESClock
    private let last = Locked<[Kind: TimeInterval]>(initialState: [:])
    private let typed = Locked(initialState: -Double.infinity)

    init(clock: ESClock) { self.clock = clock }

    func use(_ kind: Kind) { last.withLock { $0[kind] = clock.now } }
    func keyTyped() { typed.withLock { $0 = clock.now } }

    private func used(_ kinds: [Kind], within seconds: TimeInterval) -> Bool {
        last.withLock { last in kinds.contains { kind in last[kind].map { clock.now - $0 <= seconds } ?? false } }
    }

    func attach(to services: inout SessionServices) {
        services.buttonUsedWithin = { [self] in used([.click], within: $0) }
        services.pointerUsedWithin = { [self] in used([.click, .scroll], within: $0) }
        services.keyPressedWithin = { [self] seconds in
            used([.systemShortcut], within: seconds) || clock.now - typed.withLock { $0 } <= seconds
        }
    }
}

final class PreferencesStub: KeyValueStore, @unchecked Sendable {
    private let values = Locked<[String: String]>(initialState: [:])

    var texts: [String] { values.withLock { $0.map { $0.key + "=" + $0.value } } }

    func data(forKey key: String) -> Data? { nil }
    func string(forKey key: String) -> String? { nil }
    func bool(forKey key: String) -> Bool { false }
    func set(_ data: Data, forKey key: String) { values.withLock { $0[key] = String(decoding: data, as: UTF8.self) } }
    func set(_ string: String, forKey key: String) { values.withLock { $0[key] = string } }
    func set(_ bool: Bool, forKey key: String) { values.withLock { $0[key] = "\(bool)" } }
    func removeValue(forKey key: String) { values.withLock { $0[key] = nil } }
}

final class AutocompleteChatRig {
    static let friday = [
        ChatTranscript.Message(speaker: .unknown, text: "Alex Chen 10:02 AM Are we still on for Friday?"),
        ChatTranscript.Message(speaker: .unknown, text: "Alex Chen 10:03 AM The room is booked at three"),
        ChatTranscript.Message(speaker: .unknown, text: "Mia Park 10:05 AM I can bring the slides"),
    ]
    static let budget = [ChatTranscript.Message(speaker: .unknown, text: "Noor Haddad 11:20 AM The budget needs one more look")]
    static let pause: TimeInterval = 0.6

    let es: ESRig
    let reader = ChatReaderStub()
    let used: UsedInputs
    let preferences = PreferencesStub()

    init(answer: String = " tomorrow at noon.", app: String = ESRig.chatApp, words: [String] = [],
         messages: [ChatTranscript.Message] = AutocompleteChatRig.friday, _ change: (inout Config) -> Void = { _ in }) {
        es = ESRig(words: words, answer: answer, autocomplete: true, app: app)
        used = UsedInputs(clock: es.clock)
        reader.apps.withLock { $0 = [app.lowercased()] }
        reader.gives(messages)
        let reader = reader
        host.session.services.recentMessages = { reader.reader(for: $0) }
        host.session.services.autocomplete = AutocompleteStore(defaults: preferences, writeDelay: 0)
        used.attach(to: &host.session.services)
        es.edit(change)
    }

    var host: FakeHost { es.host }
    var requests: [String] { es.providerRequests.map { AutocompleteChatToday.normal(RedactionTests.body($0)) } }
    var user: String { AutocompleteChatSend.user(in: requests.last ?? "") }
    var store: AutocompleteStore { host.session.services.autocomplete }

    func type(_ text: String) {
        used.keyTyped()
        host.type(text)
    }

    func write(_ draft: String) {
        host.document = String(draft.dropLast())
        type(String(draft.suffix(1)))
    }

    func backspace(_ count: Int) {
        for _ in 0..<count {
            used.keyTyped()
            host.press(AutocompleteAtOnceTests.backspace)
            host.document.removeLast()
        }
    }

    func pauseEnds(after seconds: TimeInterval = AutocompleteChatRig.pause) {
        es.clock.advance(seconds)
        host.fireTimers { if case .autocomplete = $0 { true } else { false } }
    }

    func answered() {
        #expect(host.settle { host.session.autocomplete.reading == nil && host.session.autocomplete.asked == nil })
    }

    func pauseEndsAndAnswerComes() {
        pauseEnds()
        answered()
    }

    func answerIsIn() -> Bool {
        host.waitForAnswer { if case .task(_, .suggested(.answered)) = $0 { true } else { false } }
    }

    func readerRuns() -> Bool {
        host.settle { reader.isRunning || !es.providerRequests.isEmpty }
        return reader.isRunning
    }

    func readerEnds() {
        reader.release()
        #expect(host.settle { !reader.isRunning })
    }

    func nothingGoes(beyond count: Int = 0) -> Bool {
        !host.settle(timeout: 0.15) { es.providerRequests.count > count }
    }

    static let attempts = 20

    var lineWentAloneAsTheWaitRanOut: Bool {
        let ranOut = #"autocomplete \d+: 0 messages \(0 characters\) read in (0\.[3-9]|[1-9])"#
        return !user.contains("<conversation>") && es.sinks().entries.contains {
            $0.sink == "log" && $0.text.range(of: ranOut, options: .regularExpression) != nil
        }
    }

    static func readInTime(_ make: () -> AutocompleteChatRig = { AutocompleteChatRig() },
                           _ steps: (AutocompleteChatRig) -> Void) -> AutocompleteChatRig {
        var rig = make()
        steps(rig)
        for _ in 1..<attempts where rig.lineWentAloneAsTheWaitRanOut {
            rig = make()
            steps(rig)
        }
        return rig
    }

    static func changedDuringTheRead(sessionIsTold: Bool, _ change: (inout Config) -> Void) -> AutocompleteChatRig? {
        for _ in 0..<attempts {
            let rig = AutocompleteChatRig()
            rig.reader.holds(friday)
            rig.type(AutocompleteChatToday.draft)
            rig.pauseEnds()
            guard rig.readerRuns() else { continue }
            rig.es.config.withLock { change(&$0) }
            let stillWaitedFor = !rig.reader.isStopped
            if sessionIsTold { rig.host.send(.configChanged) }
            rig.readerEnds()
            if stillWaitedFor { return rig }
        }
        return nil
    }

    func anotherChat(_ messages: [ChatTranscript.Message]) {
        host.send(.blur)
        reader.gives(messages)
        host.document = ""
        host.focus()
    }
}
