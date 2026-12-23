import Foundation

public struct CommandShelf: Equatable, Sendable {
    public enum Tab: String, CaseIterable, Sendable { case plugins, builtin, mine }

    public enum Tile: Hashable, Sendable, Identifiable {
        case plugin(String), unloaded(String), builtin(String), add, own(String), refused(Int)

        public var id: String {
            switch self {
            case let .plugin(name): return "plugin:" + name
            case let .unloaded(folder): return "unloaded:" + folder
            case let .builtin(name): return "builtin:" + name
            case .add: return "add"
            case let .own(name): return "own:" + name
            case let .refused(index): return "refused:\(index)"
            }
        }

        public var tab: Tab {
            switch self {
            case .plugin, .unloaded: return .plugins
            case .builtin: return .builtin
            case .add, .own, .refused: return .mine
            }
        }
    }

    public enum Heading: String, Sendable { case installed, available, plugins, builtin, mine }

    public struct Section: Equatable, Sendable {
        public var heading: Heading
        public var tiles: [Tile]
    }

    public struct Named: Equatable, Sendable {
        public var tile: Tile
        public var words: [String]

        public init(_ tile: Tile, words: [String]) { (self.tile, self.words) = (tile, words) }
    }

    public var sections: [Section]

    public var tiles: [Tile] { sections.flatMap(\.tiles) }

    public static func build(tab: Tab, query: String, plugins: PluginShelf, unloaded: [Named], builtins: [Named], own: [Named]) -> CommandShelf {
        let terms = terms(query)
        let installed = plugins.installed.map { Tile.plugin($0.id) }
        let available = plugins.available.map { Tile.plugin($0.id) }
        let all: [Section]
        if terms.isEmpty {
            switch tab {
            case .plugins:
                all = [Section(heading: .installed, tiles: installed + unloaded.map(\.tile)), Section(heading: .available, tiles: available)]
            case .builtin: all = [Section(heading: .builtin, tiles: builtins.map(\.tile))]
            case .mine: all = own.isEmpty ? [] : [Section(heading: .mine, tiles: [.add] + own.map(\.tile))]
            }
        } else {
            all = [Section(heading: .plugins, tiles: installed + found(unloaded, terms) + available),
                   Section(heading: .builtin, tiles: found(builtins, terms)), Section(heading: .mine, tiles: found(own, terms))]
        }
        return CommandShelf(sections: all.filter { !$0.tiles.isEmpty })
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

    public func current(in shelf: CommandShelf, searching: Bool, preferring preferred: CommandShelf.Tile? = nil) -> CommandShelf.Tile? {
        let tiles = shelf.tiles
        return [searching ? found : chosen[tab], preferred].compactMap { $0 }.first(where: tiles.contains)
            ?? tiles.first { $0 != .add }
    }
}
