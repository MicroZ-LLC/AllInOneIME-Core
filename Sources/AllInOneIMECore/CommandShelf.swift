import Foundation

public struct CommandShelf: Equatable, Sendable {
    public enum Tab: String, CaseIterable, Sendable { case plugins, builtin, mine }

    public enum Tile: Hashable, Sendable, Identifiable {
        case plugin(String), addon(String), unloaded(String), builtin(String), add, own(String), refused(Int)

        public var id: String {
            switch self {
            case let .plugin(name): return "plugin:" + name
            case let .addon(name): return "addon:" + name
            case let .unloaded(folder): return "unloaded:" + folder
            case let .builtin(name): return "builtin:" + name
            case .add: return "add"
            case let .own(name): return "own:" + name
            case let .refused(index): return "refused:\(index)"
            }
        }

        public static func of(_ command: Command) -> Tile {
            command.isAddon ? .addon(command.name) : .builtin(command.preset?.defaultName ?? command.name)
        }

        public var tab: Tab {
            switch self {
            case .plugin, .addon, .unloaded: return .plugins
            case .builtin: return .builtin
            case .add, .own, .refused: return .mine
            }
        }

        public var canBeRemoved: Bool {
            switch self {
            case .plugin, .addon, .unloaded, .own, .refused: return true
            case let .builtin(name): return Command.builtins.contains { $0.name == name && $0.preset != nil }
            case .add: return false
            }
        }
    }

    public enum Heading: String, Sendable { case removable, fixed, installed, available, plugins, builtin, mine }

    public struct Section: Equatable, Sendable {
        public var heading: Heading
        public var tiles: [Tile]
    }

    public struct Named: Equatable, Sendable {
        public var tile: Tile
        public var words: [String]

        public init(_ tile: Tile, words: [String]) { (self.tile, self.words) = (tile, words) }
    }

    public struct NamedAddon: Equatable, Sendable {
        public var name: String
        public var installed: Bool
        public var category: PluginCategory
        public var words: [String]

        public init(name: String, installed: Bool, category: PluginCategory, words: [String]) {
            (self.name, self.installed, self.category, self.words) = (name, installed, category, words)
        }
    }

    public var sections: [Section]

    public var tiles: [Tile] { sections.flatMap(\.tiles) }

    public static func build(
        tab: Tab, query: String, plugins: PluginShelf, unloaded: [Named], addons: [NamedAddon] = [],
        builtins: [Named], own: [Named]
    ) -> CommandShelf {
        let terms = terms(query)
        let shownAddons = addons.filter { matches($0.words, terms) }
        let installed = byName(plugins.installed, shownAddons.filter(\.installed))
        let available = byName(plugins.available, shownAddons.filter { !$0.installed })
        let all: [Section]
        if terms.isEmpty {
            switch tab {
            case .plugins:
                all = [
                    Section(heading: .installed, tiles: installed + unloaded.map(\.tile)), Section(heading: .available, tiles: available),
                ]
            case .builtin: all = [Section(heading: .builtin, tiles: builtins.map(\.tile))]
            case .mine: all = own.isEmpty ? [] : [Section(heading: .mine, tiles: [.add] + own.map(\.tile))]
            }
        } else {
            all = [
                Section(heading: .plugins, tiles: installed + found(unloaded, terms) + available),
                Section(heading: .builtin, tiles: found(builtins, terms)), Section(heading: .mine, tiles: found(own, terms)),
            ]
        }
        return CommandShelf(sections: all.filter { !$0.tiles.isEmpty })
    }

    public static func together(
        query: String, plugins: PluginShelf, unloaded: [Named], addons: [NamedAddon] = [], builtins: [Named], own: [Named], adds: Bool
    ) -> CommandShelf {
        var shelf = build(tab: .plugins, query: query, plugins: plugins, unloaded: unloaded, addons: addons, builtins: builtins, own: own)
        guard terms(query).isEmpty else { return shelf }
        let installed = shelf.sections.filter { $0.heading == .installed }.flatMap(\.tiles)
        let had = (builtins + own).map(\.tile) + installed
        let removable = Section(heading: .removable, tiles: had.filter(\.canBeRemoved) + (adds ? [.add] : []))
        let fixed = Section(heading: .fixed, tiles: had.filter { !$0.canBeRemoved })
        shelf.sections = ([removable, fixed] + shelf.sections.filter { $0.heading == .available }).filter { !$0.tiles.isEmpty }
        return shelf
    }

    private static func byName(_ plugins: [PluginShelf.Item], _ addons: [NamedAddon]) -> [Tile] {
        (plugins.map { ($0.id, Tile.plugin($0.id)) } + addons.map { ($0.name, Tile.addon($0.name)) }).sorted { $0.0 < $1.0 }.map(\.1)
    }

    public static func matches(_ words: [String], query: String) -> Bool { matches(words, terms(query)) }

    public static func searchWords(ofBuiltin name: String) -> [String] {
        ["@" + name] + BuiltinSearchWords.byLanguage.values.flatMap { $0[name] ?? [] }
    }

    private static func terms(_ query: String) -> [String] { query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) }

    private static func found(_ named: [Named], _ terms: [String]) -> [Tile] { named.filter { matches($0.words, terms) }.map(\.tile) }

    private static func matches(_ words: [String], _ terms: [String]) -> Bool {
        let lowered = words.map { $0.lowercased() }
        return terms.allSatisfy { term in lowered.contains { $0.contains(term) } }
    }
}

public struct CommandShelfPlace: Equatable, Sendable {
    public private(set) var tab = CommandShelf.Tab.plugins
    private var chosen: [CommandShelf.Tab: CommandShelf.Tile] = [:]
    private var found: CommandShelf.Tile?

    public init() {}

    public mutating func open(_ tab: CommandShelf.Tab) { (self.tab, found) = (tab, nil) }

    public mutating func land(on tile: CommandShelf.Tile) {
        open(tile.tab)
        chosen[tab] = tile
    }

    public mutating func choose(_ tile: CommandShelf.Tile, searching: Bool) {
        if searching { found = tile } else { chosen[tab] = tile }
    }

    public mutating func searchEnded() { found = nil }

    public func picked(searching: Bool) -> CommandShelf.Tile? { searching ? found : chosen[tab] }

    public func current(in shelf: CommandShelf, searching: Bool, preferring preferred: CommandShelf.Tile? = nil) -> CommandShelf.Tile? {
        let tiles = shelf.tiles
        return [picked(searching: searching), preferred].compactMap { $0 }.first(where: tiles.contains)
            ?? tiles.first { $0 != .add }
    }
}
