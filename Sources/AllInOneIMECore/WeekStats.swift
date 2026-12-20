import Crypto
import Foundation

public final class WeekStats: @unchecked Sendable {
    public enum CommandSource: String, Codable, Sendable, CaseIterable {
        case own, builtIn, plugin

        public init(_ command: Command) {
            if command.plugin != nil || command.script != nil || command.bundle != nil {
                self = .plugin
            } else if command.custom != nil {
                self = .own
            } else {
                self = .builtIn
            }
        }
    }

    public enum Week: Sendable {
        case current, previous
    }

    public static let weeksKept = 8

    public static func defaultCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }

    private let now: () -> Date
    private let calendar: Calendar
    private let state: Locked<State>
    private let listener = Locked<Listener?>(initialState: nil)

    public init(now: @escaping () -> Date = { Platform.current.clock.now }, calendar: Calendar = WeekStats.defaultCalendar(),
                salt: Data? = nil) {
        self.now = now
        self.calendar = calendar
        state = Locked(initialState: State(salt: salt ?? Self.randomSalt()))
    }

    public var salt: Data { state.withLock { $0.salt } }

    public var era: Int { state.withLock { $0.era } }

    public var countsApps: Bool {
        get { state.withLock { $0.countsApps } }
        set { state.withLock { $0.countsApps = newValue } }
    }

    public func saltUnread() {
        state.withLock { state in
            state.saltUnread = true
            state.countsApps = false
        }
    }

    public var changed: (@Sendable () -> Void)? {
        get { listener.withLock { $0?.changed } }
        set { listener.withLock { $0 = newValue.map(Listener.init) } }
    }

    public func recordCommand(id: String, source: CommandSource, bundleID: String?, usedAI: Bool, era: Int? = nil) {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        let today = day(of: now())
        let counted = state.withLock { state -> Bool in
            guard era.map({ $0 == state.era }) ?? true else { return false }
            prune(&state.record, today: today)
            var day = state.record.days[today.key] ?? Day()
            day.commands[source.rawValue, default: [:]][id, default: Runs()].add(usedAI: usedAI)
            if state.countsApps, let hash = appHash(bundleID, salt: state.salt), !day.apps.contains(hash) {
                day.apps.append(hash)
                day.apps.sort()
            }
            state.record.days[today.key] = day
            if state.record.since == nil { state.record.since = today.key }
            return true
        }
        if counted { tell() }
    }

    public func recordClipboardPaste() {
        let today = day(of: now())
        state.withLock { state in
            prune(&state.record, today: today)
            state.record.days[today.key, default: Day()].clipboardPastes += 1
            if state.record.since == nil { state.record.since = today.key }
        }
        tell()
    }

    public func recordTypedCharacters(_ count: Int) {
        guard count > 0 else { return }
        let today = day(of: now())
        state.withLock { state in
            if state.record.days[today.key] == nil { prune(&state.record, today: today) }
            state.record.days[today.key, default: Day()].charactersTyped += count
            if state.record.since == nil { state.record.since = today.key }
        }
        tell()
    }

    public func clearHistory() {
        let salt = Self.randomSalt()
        state.withLock { state in
            state.record = Record()
            state.salt = salt
            (state.saltUnread, state.heldCheck, state.saltInFile) = (false, nil, false)
            state.era += 1
        }
        tell()
    }

    public func keepCommands(_ names: Set<String>, from source: CommandSource) {
        let changed = state.withLock { state -> Bool in
            var changed = false
            for (key, day) in state.record.days {
                guard let commands = day.commands[source.rawValue] else { continue }
                let gone = commands.filter { !names.contains($0.key) }
                guard !gone.isEmpty else { continue }
                var day = day
                for runs in gone.values { day.earlier[source.rawValue, default: Runs()].add(runs) }
                let kept = commands.filter { names.contains($0.key) }
                day.commands[source.rawValue] = kept.isEmpty ? nil : kept
                state.record.days[key] = day
                changed = true
            }
            return changed
        }
        if changed { tell() }
    }

    public static func ownCommandNames(_ config: Config) -> Set<String> {
        Set(config.customCommands.map { $0.name.lowercased() })
    }

    public var hasCommands: Bool {
        let today = day(of: now())
        return state.withLock { state in
            prune(&state.record, today: today)
            return state.record.days.values.contains { $0.runCount > 0 }
        }
    }

    public func serializedData() throws -> Data {
        try encode(pruned().record)
    }

    public func kept() throws -> (data: Data?, salt: Data?) {
        let (record, salt) = pruned()
        return (record.days.isEmpty && record.since == nil ? nil : try encode(record), salt)
    }

    @discardableResult
    public func keptApart(_ salt: Data) -> Bool {
        state.withLock { state in
            guard state.saltInFile, state.salt == salt else { return false }
            state.saltInFile = false
            return true
        }
    }

    private func pruned() -> (record: Record, salt: Data?) {
        let today = day(of: now())
        return state.withLock { state in
            prune(&state.record, today: today)
            var record = state.record
            guard !state.saltUnread else {
                record.saltCheck = state.heldCheck
                return (record, nil)
            }
            record.saltCheck = Self.check(state.salt)
            if state.saltInFile { record.salt = state.salt }
            return (record, state.salt)
        }
    }

    private func encode(_ record: Record) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    @discardableResult
    public func restore(from data: Data) throws -> Bool {
        var restored = try JSONDecoder().decode(Record.self, from: data)
        guard restored.version <= Record.version else { throw LaterVersion(version: restored.version) }
        let earlier = restored.version < Record.version
        let (salt, check) = (restored.salt.flatMap { $0.count == 32 ? $0 : nil }, restored.saltCheck)
        (restored.version, restored.salt, restored.saltCheck) = (Record.version, nil, nil)
        restored.days = restored.days.filter { Self.date($0.key, calendar: calendar) != nil }
        let today = day(of: now())
        state.withLock { state in
            if let salt {
                (state.salt, state.saltInFile, state.saltUnread, state.heldCheck) = (salt, true, false, nil)
            } else if state.saltUnread {
                state.heldCheck = check
            } else if check != Self.check(state.salt) {
                for key in restored.days.keys { restored.days[key]?.apps = [] }
            }
            prune(&restored, today: today)
            state.record = restored
        }
        tell()
        return earlier || salt != nil
    }

    public struct LaterVersion: Error, Sendable {
        public var version: Int
    }

    public func snapshot(for week: Week) -> Snapshot {
        let today = day(of: now())
        let kept = state.withLock { state -> Record in
            prune(&state.record, today: today)
            return state.record
        }
        let thisWeek = start(of: today.date)
        let first = week == .current ? thisWeek : add(days: -7, to: thisWeek)
        let before = add(days: -7, to: first)
        let dates = (0..<7).map { add(days: $0, to: first) }
        let todayIndex = week == .current ? dates.firstIndex { calendar.isDate($0, inSameDayAs: today.date) } : nil
        let days = dates.map { kept.days[Self.key($0, calendar: calendar)] ?? Day() }

        var commands: [CommandKey: Int] = [:]
        var renamed: [CommandSource: Int] = [:]
        var sources = Snapshot.SourceCounts()
        var ai = 0, pastes = 0, characters = 0
        var apps = Set<String>()
        for day in days {
            for (raw, runs) in day.commands {
                guard let source = CommandSource(rawValue: raw) else { continue }
                for (id, runs) in runs {
                    commands[CommandKey(id: id, source: source), default: 0] += runs.runs
                    sources.add(runs.runs, from: source)
                    ai += runs.ai
                }
            }
            for (raw, runs) in day.earlier {
                guard let source = CommandSource(rawValue: raw) else { continue }
                renamed[source, default: 0] += runs.runs
                sources.add(runs.runs, from: source)
                ai += runs.ai
            }
            apps.formUnion(day.apps)
            pastes += day.clipboardPastes
            characters += day.charactersTyped
        }
        let ranked = commands.map { Snapshot.CommandCount(id: $0.key.id, source: $0.key.source, count: $0.value) }
            .sorted { ($1.count, $0.id, $0.source.rawValue) < ($0.count, $1.id, $1.source.rawValue) }
        let top = Array(ranked.prefix(Snapshot.topLimit))
        let rest = ranked.dropFirst(Snapshot.topLimit).map(\.count) + renamed.values.filter { $0 > 0 }

        let through = todayIndex ?? 6
        let counted = days.prefix(through + 1).reduce(0) { $0 + $1.runCount }
        let earlier = (0...through).reduce(0) { sum, index in
            sum + (kept.days[Self.key(add(days: index, to: before), calendar: calendar)]?.runCount ?? 0)
        }
        let comparison = earlier > 0 ? Snapshot.Comparison(count: counted, lastWeekCount: earlier) : nil

        let since = kept.since.flatMap { Self.date($0, calendar: calendar) }
        return Snapshot(
            week: week,
            days: zip(dates, days).enumerated().map { index, pair in
                Snapshot.Day(date: pair.0, commandCount: pair.1.runCount, isToday: index == todayIndex,
                             isFuture: todayIndex.map { index > $0 } ?? false)
            },
            commandCount: sources.total, aiCommandCount: ai, sourceCounts: sources, distinctAppCount: apps.count,
            topCommands: top, otherCommands: Snapshot.OtherCommands(count: rest.count, total: rest.reduce(0, +)),
            comparison: comparison, firstRecordedDay: since, clipboardPasteCount: pastes, charactersTyped: characters,
            isFirstWeek: since.map { $0 >= first } ?? true, calendar: calendar)
    }

    private struct Today {
        var date: Date
        var key: String
    }

    private func day(of date: Date) -> Today {
        let start = calendar.startOfDay(for: date)
        return Today(date: start, key: Self.key(start, calendar: calendar))
    }

    private func start(of date: Date) -> Date {
        let weekday = calendar.component(.weekday, from: date)
        return add(days: -((weekday - calendar.firstWeekday + 7) % 7), to: date)
    }

    private func add(days: Int, to date: Date) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: date)) ?? date)
    }

    public static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        func two(_ value: Int?) -> String { value.map { $0 < 10 ? "0\($0)" : "\($0)" } ?? "00" }
        return "\(parts.year ?? 0)-\(two(parts.month))-\(two(parts.day))"
    }

    static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])).map(calendar.startOfDay)
    }

    private func prune(_ record: inout Record, today: Today) {
        let first = Self.key(add(days: -7 * (Self.weeksKept - 1), to: start(of: today.date)), calendar: calendar)
        if record.days.keys.contains(where: { $0 < first }) { record.days = record.days.filter { $0.key >= first } }
        if let since = record.since, since < first { record.since = first }
    }

    private func appHash(_ bundleID: String?, salt: Data) -> String? {
        guard let id = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !id.isEmpty else { return nil }
        let code = HMAC<SHA256>.authenticationCode(for: Data(id.utf8), using: SymmetricKey(data: salt))
        return code.prefix(8).map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }

    private static func randomSalt() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
    }

    private static func check(_ salt: Data) -> String {
        SHA256.hash(data: Data("AllInOneIME week stats salt".utf8) + salt).prefix(8).map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }

    private func tell() { listener.withLock { $0 }?.changed() }

    private struct Listener {
        let changed: @Sendable () -> Void
    }

    private struct State {
        var record = Record()
        var salt: Data
        var era = 0
        var countsApps = true
        var saltInFile = false
        var saltUnread = false
        var heldCheck: String?
    }

    private struct CommandKey: Hashable {
        var id: String
        var source: CommandSource
    }

    private struct Record: Codable {
        static let version = 2

        var version = Self.version
        var saltCheck: String?
        var salt: Data?
        var since: String?
        var days: [String: Day] = [:]
    }

    private struct Day: Codable {
        var commands: [String: [String: Runs]] = [:]
        var earlier: [String: Runs] = [:]
        var apps: [String] = []
        var clipboardPastes = 0
        var charactersTyped = 0

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            do {
                commands = try container.decodeIfPresent([String: [String: Runs]].self, forKey: .commands) ?? [:]
            } catch {
                for (id, runs) in try container.decode([String: EarlierRuns].self, forKey: .commands) {
                    commands[runs.source, default: [:]][id, default: Runs()].add(Runs(runs: runs.runs, ai: runs.ai))
                }
            }
            earlier = try container.decodeIfPresent([String: Runs].self, forKey: .earlier) ?? [:]
            apps = try container.decodeIfPresent([String].self, forKey: .apps) ?? []
            clipboardPastes = max(try container.decodeIfPresent(Int.self, forKey: .clipboardPastes) ?? 0, 0)
            charactersTyped = min(max(try container.decodeIfPresent(Int.self, forKey: .charactersTyped) ?? 0, 0), Int(Int32.max))
        }

        var runCount: Int {
            let named = commands.values.reduce(0) { sum, runs in runs.values.reduce(sum) { $0 + $1.runs } }
            return earlier.values.reduce(named) { $0 + $1.runs }
        }
    }

    private struct EarlierRuns: Decodable {
        var source: String
        var runs: Int
        var ai: Int
    }

    private struct Runs: Codable {
        var runs = 0
        var ai = 0

        mutating func add(usedAI: Bool) {
            runs += 1
            if usedAI { ai += 1 }
        }

        mutating func add(_ other: Runs) {
            runs += other.runs
            ai += other.ai
        }
    }
}

extension WeekStats {
    public struct Snapshot: Equatable, Sendable {
        public static let topLimit = 5

        public struct Day: Equatable, Sendable {
            public var date: Date
            public var commandCount: Int
            public var isToday: Bool
            public var isFuture: Bool
        }

        public struct SourceCounts: Equatable, Sendable {
            public var own = 0
            public var builtIn = 0
            public var plugin = 0

            public var total: Int { own + builtIn + plugin }

            public subscript(source: CommandSource) -> Int {
                switch source {
                case .own: return own
                case .builtIn: return builtIn
                case .plugin: return plugin
                }
            }

            mutating func add(_ runs: Int, from source: CommandSource) {
                switch source {
                case .own: own += runs
                case .builtIn: builtIn += runs
                case .plugin: plugin += runs
                }
            }
        }

        public struct CommandCount: Equatable, Sendable {
            public var id: String
            public var source: CommandSource
            public var count: Int
        }

        public struct OtherCommands: Equatable, Sendable {
            public var count: Int
            public var total: Int
        }

        public struct Comparison: Equatable, Sendable {
            public var count: Int
            public var lastWeekCount: Int

            public var percent: Int {
                Int((Double(count - lastWeekCount) / Double(lastWeekCount) * 100).rounded())
            }
        }

        public struct ShareCommand: Equatable, Sendable {
            public var id: String
            public var source: CommandSource
            public var count: Int
            public var displayName: String
            public var isHidden: Bool
        }

        public var week: Week
        public var days: [Day]
        public var commandCount: Int
        public var aiCommandCount: Int
        public var sourceCounts: SourceCounts
        public var distinctAppCount: Int
        public var topCommands: [CommandCount]
        public var otherCommands: OtherCommands
        public var comparison: Comparison?
        public var firstRecordedDay: Date?
        public var clipboardPasteCount: Int
        public var charactersTyped: Int
        public var isFirstWeek: Bool
        public var calendar: Calendar

        public var daysUsed: Int { days.filter { $0.commandCount > 0 }.count }

        public var todayIndex: Int? { days.firstIndex { $0.isToday } }

        public func shareCommands(hideOwnCommandNames: Bool, language: String = "zh-Hans") -> [ShareCommand] {
            var own = 0
            let words = WeekStatsWords(language: language)
            return topCommands.map { command in
                guard hideOwnCommandNames, command.source == .own else {
                    return ShareCommand(id: command.id, source: command.source, count: command.count,
                                        displayName: UIText.commandTrigger + command.id, isHidden: false)
                }
                own += 1
                return ShareCommand(id: command.id, source: command.source, count: command.count,
                                    displayName: words.ownCommand(own), isHidden: true)
            }
        }
    }
}
