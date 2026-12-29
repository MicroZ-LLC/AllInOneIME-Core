import Foundation

public struct CommandUsage: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var score: Double
        var last: Date
    }

    var entries: [String: Entry] = [:]
    var apps: [String: [String: Entry]] = [:]
    public static let halfLife: TimeInterval = 7 * 86400

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case entries, apps
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entries = try container.decodeIfPresent([String: Entry].self, forKey: .entries) ?? [:]
        apps = try container.decodeIfPresent([String: [String: Entry]].self, forKey: .apps) ?? [:]
    }

    public func score(_ name: String, now: Date = Platform.current.clock.now) -> Double {
        Self.score(entries[name], now: now)
    }

    public func score(_ name: String, in app: String?, now: Date = Platform.current.clock.now) -> Double {
        guard let app = app?.lowercased() else { return 0 }
        return Self.score(apps[app]?[name], now: now)
    }

    private static func score(_ entry: Entry?, now: Date) -> Double {
        guard let entry else { return 0 }
        return entry.score * pow(0.5, max(now.timeIntervalSince(entry.last), 0) / halfLife)
    }

    func hasUsed(_ name: String) -> Bool { entries[name] != nil || apps.values.contains { $0[name] != nil } }

    public mutating func migrateRenamed(from old: String, to new: String) {
        if let entry = entries.removeValue(forKey: old), entries[new] == nil { entries[new] = entry }
        for app in Array(apps.keys) {
            guard let entry = apps[app]?.removeValue(forKey: old), apps[app]?[new] == nil else { continue }
            apps[app]?[new] = entry
        }
    }

    public mutating func record(_ name: String, in app: String? = nil, now: Date = Platform.current.clock.now) {
        entries[name] = Entry(score: score(name, now: now) + 1, last: now)
        entries = entries.filter { Self.score($0.value, now: now) >= 0.01 || $0.key == name }
        if let app = app?.lowercased(), !app.isEmpty {
            var used = apps[app] ?? [:]
            used[name] = Entry(score: Self.score(used[name], now: now) + 1, last: now)
            apps[app] = used.filter { Self.score($0.value, now: now) >= 0.01 || $0.key == name }
        }
        apps = apps.filter { !$0.value.isEmpty }
    }
}

extension Command {
    public static let paletteLimit = 5

    public static func palette(
        _ query: String, in commands: [Command], usage: CommandUsage, app: String? = nil,
        limit: Int = paletteLimit, now: Date = Platform.current.clock.now
    ) -> [Command] {
        paletteIndices(query, in: commands, usage: usage, app: app, now: now).prefix(limit).map { commands[$0] }
    }

    static func paletteIndices(
        _ query: String, in commands: [Command], candidates: [Int]? = nil, usage: CommandUsage,
        app: String? = nil, now: Date = Platform.current.clock.now
    ) -> [Int] {
        let query = Array(query.lowercased().utf8)
        func starts(_ text: String.UTF8View, _ prefix: [UInt8]) -> Bool { text.starts(with: prefix) }
        func contains(_ text: String.UTF8View, _ part: [UInt8]) -> Bool {
            let bytes = Array(text)
            guard bytes.count >= part.count else { return false }
            return (0...(bytes.count - part.count)).contains { start in bytes[start..<start + part.count].elementsEqual(part) }
        }
        let ranked = (candidates ?? Array(commands.indices)).compactMap {
            index -> (group: Int, inApp: Double, score: Double, index: Int)? in
            let command = commands[index]
            let group: Int
            if query.isEmpty || starts(command.name.utf8, query) {
                group = !query.isEmpty && command.name.utf8.count == query.count ? -1 : 0
            } else if contains(command.name.utf8, query) {
                group = 1
            } else if let script = command.script, script.searchTerms.contains(where: { starts($0.utf8, query) }) {
                group = 2
            } else {
                return nil
            }
            let used = command == .lockKeyboard ? CommandUsage() : usage
            return (group, used.score(command.name, in: app, now: now), used.score(command.name, now: now), index)
        }
        return ranked.sorted { ($0.group, -$0.inApp, -$0.score, $0.index) < ($1.group, -$1.inApp, -$1.score, $1.index) }.map(\.index)
    }
}
