import Foundation

public struct StatusSchedule: Sendable {
    public static let maxRunning = 2

    private var values: [String: (text: String?, at: Date)] = [:]
    private var running: Set<String> = []

    public init() {}

    public init(kept: [String: Kept]) {
        values = kept.mapValues { ($0.text, $0.at) }
    }

    public mutating func adopt(_ kept: [String: Kept]) {
        for (id, value) in kept where values[id] == nil { values[id] = (value.text, value.at) }
    }

    public struct Kept: Codable, Equatable, Sendable {
        public var text: String
        public var at: Date

        public init(text: String, at: Date) {
            self.text = text
            self.at = at
        }
    }

    public var kept: [String: Kept] {
        let had = values.compactMap { id, value in value.text.map { (id, Kept(text: $0, at: value.at)) } }
        return Dictionary(uniqueKeysWithValues: had.sorted { $0.1.at > $1.1.at }.prefix(StatusFile.limit).map { $0 })
    }

    public func text(for id: String) -> String? { values[id]?.text ?? nil }

    public mutating func due(_ shown: [ScriptCommand], now: Date = Platform.current.clock.now) -> [ScriptCommand] {
        var start: [ScriptCommand] = []
        for command in shown {
            guard running.count < Self.maxRunning else { break }
            guard let status = command.status, !running.contains(command.id) else { continue }
            if let value = values[command.id], now.timeIntervalSince(value.at) < status.refresh { continue }
            running.insert(command.id)
            start.append(command)
        }
        return start
    }

    @discardableResult
    public mutating func finished(_ id: String, line: String?, now: Date = Platform.current.clock.now) -> Bool {
        running.remove(id)
        let old = values[id]?.text ?? nil
        values[id] = (line ?? old, now)
        return (line ?? old) != old
    }
}

public struct StatusFile: Sendable {
    public static let shared = StatusFile(url: CorePaths.cacheDir.appendingPathComponent("script-statuses.json"))
    public static let limit = 200

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    public func read() -> [String: StatusSchedule.Kept] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: url), let kept = try? decoder.decode([String: StatusSchedule.Kept].self, from: data)
        else { return [:] }
        return kept
    }

    public func write(_ kept: [String: StatusSchedule.Kept]) {
        guard !kept.isEmpty else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(kept) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Platform.current.files.writePrivate(data, to: url)
    }
}

public enum BackgroundRuns {
    public static let limit = 4

    public static func admits(_ id: String, running: [String], limit: Int = limit) -> Bool {
        running.count < limit && !running.contains(id)
    }
}

public struct CatalogCache: Sendable {
    struct Key: Equatable, Sendable {
        var custom: [CustomCommand]
        var plugins: [InstalledPlugin]
        var generation: Int
        var disabled: [String]
        var hidden: [String]
        var presets: [String: PresetOverride]
        var absent: Set<String>
    }

    private var key: Key?
    private var commands: [Command] = []

    public init() {}

    public mutating func catalog(
        _ config: Config, plugins: [InstalledPlugin], index: ExtensionIndex, absent: Set<String> = []
    ) -> (commands: [Command], changed: Bool) {
        catalog(
            config.customCommands, plugins: plugins, index: index, disabled: config.disabledExtensions,
            hidden: config.hiddenFromCommandList, presets: config.presetCommands,
            absent: config.absentAddons.union(absent))
    }

    public mutating func catalog(
        _ custom: [CustomCommand], plugins: [InstalledPlugin], index: ExtensionIndex,
        disabled: [String], hidden: [String] = [],
        presets: [String: PresetOverride] = [:], absent: Set<String> = []
    ) -> (commands: [Command], changed: Bool) {
        let new = Key(
            custom: custom, plugins: plugins, generation: index.generation, disabled: disabled, hidden: hidden, presets: presets,
            absent: absent)
        guard new != key else { return (commands, false) }
        key = new
        commands = Command.catalog(
            custom, plugins: plugins, scripts: index.enabled(disabled), snippets: index.enabledSnippets(disabled),
            hidden: hidden, presets: presets, absent: absent)
        return (commands, true)
    }
}
