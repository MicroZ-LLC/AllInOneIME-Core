import Foundation

public struct ResultCounts: Codable, Equatable, Sendable {
    public struct Count: Codable, Equatable, Sendable {
        public var inserted = 0
        public var takenBack = 0

        public init(inserted: Int = 0, takenBack: Int = 0) {
            self.inserted = inserted
            self.takenBack = takenBack
        }
    }

    public var commands: [String: Count] = [:]

    public init() {}

    static func name(of command: Command) -> String {
        if let preset = command.preset { return preset.rawValue }
        let source = WeekStats.CommandSource(command)
        return source == .builtIn ? command.name : source.rawValue
    }
}

public final class ResultCountStore: Sendable {
    public static let switchKey = "countsResults"
    public static let countsKey = "resultCounts"
    public static let undoWindow: TimeInterval = 30

    private let defaults: any KeyValueStore
    private static let writing = Locked(initialState: ())

    public init(defaults: any KeyValueStore = MemoryKeyValueStore()) {
        self.defaults = defaults
    }

    public var isOn: Bool { defaults.bool(forKey: Self.switchKey) }

    public var counts: ResultCounts {
        defaults.data(forKey: Self.countsKey).flatMap { try? JSONDecoder().decode(ResultCounts.self, from: $0) } ?? ResultCounts()
    }

    func count(_ command: String, _ change: (inout ResultCounts.Count) -> Void) {
        guard isOn else { return }
        Self.writing.withLock { _ in
            var counts = counts
            change(&counts.commands[command, default: ResultCounts.Count()])
            if let data = try? JSONEncoder().encode(counts) { defaults.set(data, forKey: Self.countsKey) }
        }
    }
}

struct InsertedResult: Equatable {
    var command: String
    var app: String?
    var at: TimeInterval
}

extension InputSession {
    func notingForCounts(_ event: SessionEvent) -> SessionEvent {
        switch event {
        case let .key(_, context), let .modifiers(_, context): notePrivatePlace(context)
        case let .field(context, _, focus) where focus == nil || focus == fieldSession: notePrivatePlace(context)
        case .textPutInWithoutKey: composer.replyState.kept.inserted = nil
        default: break
        }
        return event
    }

    private func notePrivatePlace(_ context: FieldContext) {
        guard services.resultCounts.isOn else { return }
        let allowsAI = context.field.map { services.loadSettings().allowsAI(in: $0.app) } ?? true
        guard context.secure || context.field?.secure == true || !allowsAI else { return }
        composer.replyState.kept.isPrivate = true
        forgetCountedResult()
    }

    func followCountedResult(_ outputs: [SessionOutput]) {
        let isPrivate = composer.replyState.kept.isPrivate || !countsResults(in: app)
        composer.replyState.kept.isPrivate = isPrivate && composer.isLevelTwo
        guard !isPrivate else { return forgetCountedResult() }
        guard !composer.isLevelTwo, Self.inserted(outputs) != nil else { return }
        let picked = composer.replyState.kept.picked
        forgetCountedResult()
        guard let picked, !passwordFieldAwaited else { return }
        let command = ResultCounts.name(of: picked)
        services.resultCounts.count(command) { $0.inserted += 1 }
        composer.replyState.kept.inserted = InsertedResult(command: command, app: app, at: services.uptime())
    }

    private func forgetCountedResult() {
        composer.replyState.kept.picked = nil
        composer.replyState.kept.inserted = nil
    }

    private static func isCommandZ(_ event: KeyEvent) -> Bool {
        event.modifiers.subtracting(.capsLock).subtracting(.sides) == .command && isUndo(event)
    }

    private func countsResults(in app: String?) -> Bool {
        services.resultCounts.isOn && !nothingLeavesDevice() && !currentField.keepsNothing && services.loadSettings().allowsAI(in: app)
    }

    func countResultTakenBack(by event: KeyEvent) {
        let inserted = composer.replyState.kept.inserted
        composer.replyState.kept.inserted = nil
        guard let app, let inserted, inserted.app == app, services.uptime() - inserted.at <= ResultCountStore.undoWindow,
            Self.isCommandZ(event), countsResults(in: app), !passwordFieldAwaited
        else { return }
        services.resultCounts.count(inserted.command) { $0.takenBack += 1 }
    }
}
