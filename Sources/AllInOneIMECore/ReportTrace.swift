import Foundation

public struct ReportTrace: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case triggerTyped
        case draftOpened, draftClosed
        case panelShown, panelHidden
        case key(KeyClass)
        case candidatesShown(Int)
        case candidatePicked(Int)
        case commandPicked(String)
        case commit(Int)
        case aiStarted, aiFinished
        case aiFailed(String)
        case frontAppChanged
        case paused

        public var name: String {
            switch self {
            case .triggerTyped: return "trigger typed"
            case .draftOpened: return "draft opened"
            case .draftClosed: return "draft closed"
            case .panelShown: return "panel shown"
            case .panelHidden: return "panel hidden"
            case let .key(key): return key.name
            case let .candidatesShown(count): return "candidates shown (\(count))"
            case let .candidatePicked(index): return "candidate picked (\(index + 1))"
            case let .commandPicked(kind): return "command picked (\(kind))"
            case let .commit(length): return "commit (\(length) chars)"
            case .aiStarted: return "AI request started"
            case .aiFinished: return "AI request finished"
            case let .aiFailed(kind): return "AI request failed (\(kind))"
            case .frontAppChanged: return "front app changed"
            case .paused: return "paused"
            }
        }
    }

    public enum KeyClass: Equatable, Sendable {
        case letter, digit, punctuation, space, enter, escape, arrow, delete, tab, other
        case combo(String)

        public var name: String {
            switch self {
            case .letter: return "letter"
            case .digit: return "digit"
            case .punctuation: return "punctuation"
            case .space: return "space"
            case .enter: return "⏎"
            case .escape: return "Esc"
            case .arrow: return "arrow"
            case .delete: return "⌫"
            case .tab: return "⇥"
            case .other: return "other key"
            case let .combo(name): return name
            }
        }

        public init(_ event: KeyEvent) {
            let base = Self.base(event)
            var held = event.modifiers.intersection([.control, .option, .command])
            if !base.typesText, event.modifiers.contains(.shift) { held.insert(.shift) }
            guard !held.isEmpty else {
                self = base
                return
            }
            let symbols = Self.symbols(held)
            self = .combo(base.isSymbol ? symbols + base.name : symbols + " " + base.name)
        }

        private static func base(_ event: KeyEvent) -> KeyClass {
            switch event.key {
            case .enter, .keypadEnter: return .enter
            case .escape: return .escape
            case .arrow: return .arrow
            case .backspace, .forwardDelete: return .delete
            case .tab: return .tab
            case .space: return .space
            case .character:
                let typed = event.charactersIgnoringModifiers.isEmpty ? event.characters : event.charactersIgnoringModifiers
                guard let scalar = typed.unicodeScalars.first else { return .other }
                if scalar == " " { return .space }
                if CharacterSet.letters.contains(scalar) { return .letter }
                if CharacterSet.decimalDigits.contains(scalar) { return .digit }
                return .punctuation
            default:
                return .other
            }
        }

        private var typesText: Bool {
            switch self {
            case .letter, .digit, .punctuation, .space: return true
            default: return false
            }
        }

        private var isSymbol: Bool {
            switch self {
            case .enter, .escape, .delete, .tab: return true
            default: return false
            }
        }

        static func symbols(_ modifiers: Modifiers) -> String {
            [(Modifiers.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
                .filter { modifiers.contains($0.0) }.map(\.1).joined()
        }

        public static func tap(_ kind: Key.ModifierKind) -> KeyClass {
            switch kind {
            case .control: return .combo("⌃")
            case .option: return .combo("⌥")
            case .shift: return .combo("⇧")
            case .command: return .combo("⌘")
            }
        }
    }

    public struct Entry: Equatable, Sendable {
        public var event: Event
        public var time: TimeInterval

        public init(_ event: Event, at time: TimeInterval) {
            self.event = event
            self.time = time
        }
    }

    public static let capacity = 50

    public private(set) var entries: [Entry] = []
    private var beforeTrigger: [Entry]?

    public init() {}

    public mutating func record(_ event: Event, at time: TimeInterval) {
        if event == .paused, entries.last?.event == .paused { return }
        if event == .triggerTyped { markTrigger() }
        entries.append(Entry(event, at: time))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
    }

    mutating func markTrigger() { beforeTrigger = entries }

    public mutating func clear() { (entries, beforeTrigger) = ([], nil) }

    public func lines(at now: TimeInterval, beforeTrigger: Bool = false) -> [String] {
        let kept = beforeTrigger ? self.beforeTrigger ?? entries : entries
        var lines: [String] = []
        var run: (entry: Entry, count: Int)?
        func flush() {
            guard let (entry, count) = run else { return }
            let ago = String(format: "-%.1fs", max(0, now - entry.time))
            lines.append("\(ago) \(entry.event.name)" + (count > 1 ? " ×\(count)" : ""))
        }
        for entry in kept {
            if let current = run, current.entry.event == entry.event {
                run?.count += 1
            } else {
                flush()
                run = (entry, 1)
            }
        }
        flush()
        return lines
    }
}

public final class ReportTraceRecorder: Sendable {
    private struct State {
        var trace = ReportTrace()
        var panelShown = false
        var app: String?
        var modifierDown: Key.ModifierKind?
        var pictureKept = false
    }

    private let state = Locked(initialState: State())

    public let unsent = UnsentReport()

    public static let shared = ReportTraceRecorder()

    public init() {}

    public var trace: ReportTrace { state.withLock(\.trace) }

    public func record(_ event: ReportTrace.Event, at time: TimeInterval) {
        state.withLock { $0.trace.record(event, at: time) }
    }

    public func clear() {
        state.withLock { $0 = State() }
        unsent.drop()
    }

    public func panel(shown: Bool, at time: TimeInterval, paused: Bool) {
        state.withLock { state in
            guard state.panelShown != shown else { return }
            state.panelShown = shown
            if !paused { state.trace.record(shown ? .panelShown : .panelHidden, at: time) }
        }
    }

    public func focused(_ app: String?, at time: TimeInterval, paused: Bool) {
        state.withLock { state in
            defer { state.app = app }
            guard let last = state.app, last != app, !paused else { return }
            state.trace.record(.frontAppChanged, at: time)
        }
    }

    public func modifiers(_ key: Key, down: Modifiers, at time: TimeInterval, paused: Bool) {
        state.withLock { state in
            let held = down.intersection([.shift, .control, .option, .command])
            let tapped = state.modifierDown
            state.modifierDown = nil
            guard let kind = key.modifierKind else { return }
            if held == Self.modifier(kind) {
                state.modifierDown = kind
            } else if held.isEmpty, tapped == kind, !paused {
                state.trace.record(.key(.tap(kind)), at: time)
            }
        }
    }

    func triggered(at time: TimeInterval, paused: Bool) -> Bool {
        state.withLock { state in
            if paused { state.trace.markTrigger() } else { state.trace.record(.triggerTyped, at: time) }
            state.pictureKept = state.panelShown && !paused
            return state.pictureKept
        }
    }

    var pictureKept: Bool { state.withLock(\.pictureKept) }

    public func keyDown() { state.withLock { $0.modifierDown = nil } }

    private static func modifier(_ kind: Key.ModifierKind) -> Modifiers {
        switch kind {
        case .shift: return .shift
        case .control: return .control
        case .option: return .option
        case .command: return .command
        }
    }
}
