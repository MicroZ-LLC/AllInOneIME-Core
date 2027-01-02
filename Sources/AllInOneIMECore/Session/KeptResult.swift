import Foundation

public struct FieldTicket: Equatable, Sendable {
    public var element: Int?
    public var caret: Range<Int>?
    public var place: FieldPlace?

    public init(element: Int? = nil, caret: Range<Int>? = nil, place: FieldPlace? = nil) {
        self.element = element
        self.caret = caret
        self.place = place
    }

    public func isSameField(as asked: FieldTicket, sameSession: Bool) -> Bool {
        guard place == asked.place else { return false }
        if element != nil || asked.element != nil { return element == asked.element }
        guard sameSession, let caret, let before = asked.caret else { return false }
        return caret == before
    }
}

public struct KeptResult: Equatable, Sendable {
    public struct Summary: Equatable, Sendable {
        public var command: Command
        public var count: Int
        public var isAnswer: Bool

        public init(command: Command, count: Int, isAnswer: Bool = false) {
            self.command = command
            self.count = count
            self.isAnswer = isAnswer
        }
    }

    public var summary: Summary
    var state: Composer.ResultState
    var said = Said()

    public struct Said: Equatable, Sendable {
        public var hidden: Int
        public var shortened: Bool
        public var note: String?
        public var answer: PanelPresenter.Answer?

        public init(hidden: Int = 0, shortened: Bool = false, note: String? = nil, answer: PanelPresenter.Answer? = nil) {
            (self.hidden, self.shortened, self.note, self.answer) = (hidden, shortened, note, answer)
        }
    }
}

public final class KeptResultStore: @unchecked Sendable {
    public static let life: TimeInterval = 600

    final class Showing: Sendable {}

    private struct Entry {
        var result: KeptResult
        var ticket: FieldTicket
        var app: String?
        var session: ObjectIdentifier
        var leftAt: TimeInterval?
        weak var showing: Showing?
    }

    private let lock = NSRecursiveLock()
    private let schedule: (TimeInterval, @escaping @Sendable () -> Void) -> Void
    private var entry: Entry?
    private var armed: Int?
    private var timers = 0
    private var cleared = 0

    public init(schedule: @escaping (TimeInterval, @escaping @Sendable () -> Void) -> Void = KeptResultStore.onMain) {
        self.schedule = schedule
    }

    public static func onMain(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public var isEmpty: Bool { locked { entry == nil } }

    public var element: Int? { locked { entry?.ticket.element } }

    var clears: Int { locked { cleared } }

    public func clear() {
        locked {
            entry = nil
            armed = nil
            cleared += 1
        }
    }

    func clickedElsewhere() {
        locked {
            if let entry, entry.ticket.element == nil { clear() }
        }
    }

    func keep(
        _ result: KeptResult, ticket: FieldTicket, app: String?, session: ObjectIdentifier,
        showing: Showing
    ) {
        locked {
            entry = Entry(result: result, ticket: ticket, app: app, session: session, leftAt: nil, showing: showing)
            if armed == nil { arm() }
        }
    }

    func left(session: ObjectIdentifier, at time: TimeInterval, inserted: Int?) {
        locked {
            guard var left = entry, left.session == session, left.leftAt == nil else { return }
            left.leftAt = time
            left.showing = nil
            if left.ticket.element == nil, let inserted, let caret = left.ticket.caret {
                left.ticket.caret = caret.lowerBound + inserted..<caret.lowerBound + inserted
            }
            entry = left
            arm()
        }
    }

    func result(in ticket: FieldTicket, app: String?, session: ObjectIdentifier, at time: TimeInterval) -> KeptResult? {
        locked {
            guard let entry, entry.app == app, time - (entry.leftAt ?? time) < Self.life,
                ticket.isSameField(as: entry.ticket, sameSession: entry.session == session)
            else { return nil }
            return entry.result
        }
    }

    private func arm() {
        timers += 1
        let timer = timers
        armed = timer
        schedule(Self.life) { [weak self] in self?.fired(timer) }
    }

    private func fired(_ timer: Int) {
        locked {
            guard armed == timer else { return }
            armed = nil
            if entry?.showing != nil { arm() } else { entry = nil }
        }
    }

    private func locked<Value>(_ body: () -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
