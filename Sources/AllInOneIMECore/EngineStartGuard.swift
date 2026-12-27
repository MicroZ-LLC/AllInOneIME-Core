import Foundation

public final class EngineStartGuard: Sendable {
    public enum Start: Equatable, Sendable {
        case normal
        case rebuilding
        case skipped
    }

    public struct Record: Codable, Equatable, Sendable {
        public var identity: String
        public var unfinishedStarts: Int
        public var lastStart: Date

        public init(identity: String, unfinishedStarts: Int, lastStart: Date) {
            self.identity = identity
            self.unfinishedStarts = unfinishedStarts
            self.lastStart = lastStart
        }
    }

    public static let crashesBeforeRebuilding = 2
    public static let crashesBeforeSkipping = 3
    public static let skippedFor: TimeInterval = 86_400

    private enum Attempt {
        case none
        case underWay(before: Record?)

        var isUnderWay: Bool {
            if case .underWay = self { true } else { false }
        }
    }

    private let load: @Sendable () -> Data?
    private let save: @Sendable (Data?) -> Void
    private let now: @Sendable () -> Date
    private let attempt = Locked<Attempt>(initialState: .none)

    public init(
        load: @escaping @Sendable () -> Data?, save: @escaping @Sendable (Data?) -> Void,
        now: @escaping @Sendable () -> Date = { Platform.current.clock.now }
    ) {
        self.load = load
        self.save = save
        self.now = now
    }

    public func begin(identity: String, askedByUser: Bool = false) -> Start {
        attempt.withLock { attempt in
            let now = now()
            let before = recordBefore(attempt).flatMap { $0.identity == identity ? $0 : nil }
            let crashes = min(max(before?.unfinishedStarts ?? 0, 0), Self.crashesBeforeSkipping)
            if !askedByUser, !attempt.isUnderWay, crashes >= Self.crashesBeforeSkipping, let last = before?.lastStart,
                Self.isRecent(last, now: now)
            {
                return .skipped
            }
            let begun = Record(identity: identity, unfinishedStarts: crashes + 1, lastStart: now)
            write(begun)
            attempt = .underWay(before: before)
            return crashes >= Self.crashesBeforeRebuilding ? .rebuilding : .normal
        }
    }

    public func worked() {
        attempt.withLock { attempt in
            guard case .underWay = attempt else { return }
            attempt = .none
            write(nil)
        }
    }

    public func endedOnPurpose() {
        attempt.withLock { attempt in
            guard case let .underWay(before) = attempt else { return }
            attempt = .none
            write(before)
        }
    }

    public var hasGivenUp: Bool {
        attempt.withLock { _ in (kept()?.unfinishedStarts ?? 0) >= Self.crashesBeforeSkipping }
    }

    private func recordBefore(_ attempt: Attempt) -> Record? {
        switch attempt {
        case .none: kept()
        case let .underWay(before): before
        }
    }

    private func kept() -> Record? {
        load().flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }

    private static func isRecent(_ date: Date, now: Date) -> Bool {
        let since = now.timeIntervalSince(date)
        return since >= 0 && since < skippedFor
    }

    private func write(_ record: Record?) {
        save(record.flatMap { try? JSONEncoder().encode($0) })
    }
}
