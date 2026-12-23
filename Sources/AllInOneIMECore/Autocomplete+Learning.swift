import Foundation

extension Autocomplete {
    public struct Learning: Codable, Equatable, Sendable {
        public static let window = 30

        public struct App: Codable, Equatable, Sendable {
            public var outcomes: [Bool] = []
            public var stopped = false
            public var dismissedInARow = 0

            public init() {}
        }

        public var apps: [String: App] = [:]
        public var answersNotTaken: [String: [String: Int]]?

        public init() {}

        public mutating func record(_ taken: Bool, in app: String, mayStop: Bool = true) -> Bool {
            let key = app.lowercased()
            var entry = apps[key] ?? App()
            entry.outcomes.append(taken, keepingLast: Self.window)
            entry.dismissedInARow = taken ? 0 : entry.dismissedInARow + 1
            return settle(entry, key, mayStop: mayStop)
        }

        public mutating func takenBack(in app: String, mayStop: Bool = true) -> Bool {
            let key = app.lowercased()
            guard var entry = apps[key], entry.outcomes.last == true else { return false }
            entry.outcomes[entry.outcomes.count - 1] = false
            entry.dismissedInARow += 1
            return settle(entry, key, mayStop: mayStop)
        }

        private mutating func settle(_ entry: App, _ key: String, mayStop: Bool) -> Bool {
            var entry = entry
            let stops = mayStop && !entry.stopped && entry.outcomes.count >= Self.window && !entry.outcomes.contains(true)
            if stops { entry.stopped = true }
            apps[key] = entry
            return stops
        }

        public func stopped(_ app: String?) -> Bool {
            guard let app else { return false }
            return apps[app.lowercased()]?.stopped == true
        }

        public mutating func restart() { (apps, answersNotTaken) = ([:], nil) }

        public mutating func forget(_ app: String) {
            apps[app.lowercased()] = nil
            answersNotTaken?[app.lowercased()] = nil
        }

        public func pause(_ base: TimeInterval, in app: String?) -> TimeInterval {
            let streak = app.flatMap { apps[$0.lowercased()]?.dismissedInARow } ?? 0
            return base * (1 + Double(min(streak, 10)) / 10)
        }
    }
}

extension Autocomplete.Learning {
    static let answersInARow = 10
    static let promisesInARow = 5
    private static let promiseKind = "promise"

    func promisesNotTaken(in app: String) -> Int { answersNotTaken?[app.lowercased()]?[Self.promiseKind] ?? 0 }

    func promisesStopped(in app: String?) -> Bool { app.map { promisesNotTaken(in: $0) >= Self.promisesInARow } ?? false }

    mutating func setPromisesNotTaken(_ count: Int, in app: String) {
        answersNotTaken = answersNotTaken ?? [:]
        answersNotTaken?[app.lowercased(), default: [:]][Self.promiseKind] = min(max(count, 0), Self.promisesInARow)
    }

    func answersNotTaken(_ kind: InlineAnswer.Kind, in app: String) -> Int {
        answersNotTaken?[app.lowercased()]?[kind.rawValue] ?? 0
    }

    func answersStopped(_ kind: InlineAnswer.Kind, in app: String?) -> Bool {
        app.map { answersNotTaken(kind, in: $0) >= Self.answersInARow } ?? false
    }

    mutating func setAnswersNotTaken(_ count: Int, _ kind: InlineAnswer.Kind, in app: String) {
        answersNotTaken = answersNotTaken ?? [:]
        answersNotTaken?[app.lowercased(), default: [:]][kind.rawValue] = min(count, Self.answersInARow)
    }
}
