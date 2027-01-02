import Foundation
@testable import AllInOneIMECore
@testable import AllInOneIMEWire
import AllInOneIMETestSupport

final class WindowsShell: WireHost, @unchecked Sendable {
    let settings: HostSettings
    let clock = AllInOneIMEWire.ManualClock(now: 100)
    let engine = FakeEngine()
    var clicked = false
    var terminal = false
    var movedBack = 0

    init(_ settings: HostSettings) { self.settings = settings }

    var heldKeys: HeldKeyProbe { HeldKeyProbe(clicked: { [weak self] in
        defer { self?.clicked = false }
        return self?.clicked ?? false
    }) }

    func services(for session: ComposerSession) -> SessionServices {
        var services = SessionServices(
            converter: SilentCloud.converter { [settings] in settings.config }, loadSettings: { [settings] in settings.config })
        services.levelOne = { [engine] in .engine(engine) }
        services.uptime = { [clock] in clock.now }
        return services
    }

    func perform(_ output: SessionOutput, in session: ComposerSession) {
        if case let .moveCaret(back, _) = output { movedBack += back }
    }

    func panel(shown: Bool, in session: ComposerSession) {}
    func runsWhatIsTyped(_ session: ComposerSession) -> Bool { terminal }
    func canTurnCapsLockOff(for session: ComposerSession) -> Bool { true }
    func later(_ seconds: TimeInterval, _ work: @escaping @Sendable () -> Void) { clock.after(seconds, work) }
}

final class WindowsHostRun {
    static let keyGap: TimeInterval = 0.08

    let scenario: HostCase, app: WindowsApp, profile: HostProfile
    let shell: WindowsShell
    private let queue = TestQueue()
    private(set) var session: ComposerSession
    private(set) var field = WindowsHostField()
    private var serial: UInt32 = 0
    private var focused = false
    private var held: Set<Key.ModifierKind> = []
    private var language: Language?
    private var switches = 0
    private var composition = ""
    private var panelTold = false
    private var line = 0
    private(set) var failures: [HostFailure] = []

    init(_ scenario: HostCase, app: WindowsApp, profile: HostProfile) {
        (self.scenario, self.app, self.profile) = (scenario, app, profile)
        let start: Language = scenario.language == .chinese ? .chinese : .english
        shell = WindowsShell(HostSettings((try? HostScenarioSettings.config(startingIn: start, set: scenario.settings)) ?? .default))
        shell.terminal = app == .terminal
        session = ComposerSession(
            sid: 1, field: WireField(app: "win:\(app.process)", process: app.process, scopes: [0], layout: "00000409"),
            peer: WirePeer(integrity: .medium), composer: Composer(), keepsComposer: false, host: shell, allowsForeground: false,
            enqueue: { [queue] in queue.add($0) })
        session.pushOutputs = { [weak self] in self?.put($0) }
    }

    func run() -> [HostFailure] {
        for step in scenario.steps where step.applies(to: profile) {
            line = step.line
            if case .text = step.action {} else if serial == 0 { focus() }
            perform(step.action)
            queue.drain()
            if !composition.isEmpty { fail("\(composition) written into the field before it is chosen") }
        }
        return failures
    }

    private func fail(_ message: String) {
        let input = session.input.shownPanel()?.input.map { $0.prompt + $0.text }
        failures.append(HostFailure(line: line, message: message + " [\(app): field \(field.text), caret \(field.selection), input \(input ?? "none")]"))
    }

    private func perform(_ action: HostAction) {
        switch action {
        case let .text(markup): field = WindowsHostField(markup)
        case let .type(text): text.forEach { press(.character($0), typing: String($0)) }
        case let .keys(keys): keys.forEach(press)
        case let .click(offset): click(at: offset)
        case .focus(.back), .switchSource(toABC: false): focus()
        case .focus, .switchSource(toABC: true): leave()
        case .appClears: field = WindowsHostField()
        case let .wait(seconds): shell.clock.advance(by: seconds)
        case let .expect(expectation): check(expectation)
        }
    }

    private var context: WireContext? { app == .notepad ? field.context : nil }

    private func put(_ outputs: [Output]) {
        for output in outputs {
            switch output {
            case let .commit(text, before, after, _): field.commit(text, before: before, after: after)
            case let .composition(text, _, _, _): composition = text
            case let .panel(shown): panelTold = shown
            case .allowForeground, .inputMode, .unknown: break
            }
        }
        if shell.movedBack > 0 {
            field.click(at: field.caret - shell.movedBack)
            shell.movedBack = 0
        }
        guard focused else { return }
        let now = session.composer.inputLanguage
        if let language, language != now { switches += 1 }
        language = now
    }

    private func focus() {
        serial += 1
        focused = true
        put(session.focus(serial: serial, field: nil))
    }

    private func leave() {
        put(session.endComposition(reason: "terminated"))
        put(session.blur())
        focused = false
    }

    private func click(at offset: Int?) {
        shell.clicked = true
        put(session.endComposition(reason: "terminated"))
        if let offset { field.click(at: offset) }
    }

    private func press(_ spec: KeySpec) {
        switch spec {
        case let .tap(kind):
            modifier(kind, down: true)
            modifier(kind, down: false)
        case .capsLock:
            let key = WireKey(vk: 0x14, scan: 0x3A, modifiers: .capsLock)
            put(session.keyDown(frame(key)).outputs)
            put(session.keyUp(frame(key)).outputs)
        case let .key(named, modifiers):
            let kinds = modifiers.map { $0 == .command ? .control : $0 }
            kinds.forEach { modifier($0, down: true) }
            press(named, typing: WindowsHostKeys.text(of: named, shift: kinds.contains(.shift)))
            kinds.reversed().forEach { modifier($0, down: false) }
        }
    }

    private func frame(_ key: WireKey) -> KeyFrame {
        queue.drain()
        shell.clock.advance(by: Self.keyGap)
        queue.drain()
        return KeyFrame(sid: 1, t: UInt64(shell.clock.now * 1000), key: key, ctx: context)
    }

    private func modifier(_ kind: Key.ModifierKind, down: Bool) {
        if down { held.insert(kind) } else { held.remove(kind) }
        let key = WindowsHostKeys.modifier(kind, held: held)
        put(down ? session.keyDown(frame(key)).outputs : session.keyUp(frame(key)).outputs)
    }

    private func press(_ named: NamedKey, typing text: String) {
        guard let (key, shifted) = WindowsHostKeys.key(named, typing: text, held: held) else { return fail("no key for \(named)") }
        if shifted { modifier(.shift, down: true) }
        if focused {
            let answer = session.keyDown(frame(key))
            let waits = answer.outputs.filter(\.isAfterKey)
            put(answer.outputs.filter { !$0.isAfterKey })
            if !answer.handled { field.takes(named, text: text, held: held.subtracting([.shift])) }
            put(waits)
            put(session.keyUp(frame(key)).outputs)
        } else {
            field.takes(named, text: text, held: held)
        }
        if shifted { modifier(.shift, down: false) }
    }

    private func check(_ expectation: HostExpectation) {
        let panel = session.input.shownPanel()
        switch expectation {
        case let .doc(markup):
            let wanted = markup.selection ?? markup.caret.map { $0..<$0 } ?? field.selection
            if field.text != markup.text || field.selection != wanted { fail("expected \(markup.text) with \(wanted) selected") }
        case .marked: break
        case let .preedit(wanted, _):
            let shown = panel?.input.flatMap { $0.text.isEmpty ? nil : HostRun.unsplit($0.prompt + $0.text) }
            if shown != wanted.map(HostRun.unsplit) { fail("expected \(wanted ?? "nothing") as what is being typed") }
        case let .panel(shown):
            if (panel != nil) != shown || panelTold != shown { fail("the panel \(panel != nil), the app told \(panelTold), expected \(shown)") }
        case let .language(wanted):
            if HostRun.name(session.composer.inputLanguage) != wanted.rawValue { fail("expected \(wanted.rawValue)") }
        case let .contextBefore(wanted):
            let read = session.told(context).text?.before
            if read != wanted { fail("expected \(wanted ?? "nothing known") before the caret, read \(read ?? "nothing")") }
        case let .contextAfter(wanted):
            let read = session.told(context).text?.after
            if read != wanted { fail("expected \(wanted) after the caret, read \(read ?? "nothing")") }
        case let .switches(wanted):
            if switches != wanted { fail("switched \(switches) times, expected \(wanted)") }
            switches = 0
        case .nolost:
            if !field.ledger.mismatches(in: field.text).isEmpty { fail("characters lost or doubled") }
        case .fallbackNone, .calls: break
        }
    }
}

extension Output {
    fileprivate var isAfterKey: Bool { if case .commit(_, _, _, true) = self { true } else { false } }
}
