import Foundation

public struct PluginShelf: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public enum State: Equatable, Sendable { case available, installed, update(to: String), local, unsupported }

        public var id: String
        public var title: String
        public var summary: String
        public var category: PluginCategory?
        public var state: State
        public var type: PluginManifest.PluginType
        public var hosts: [String]
        public var samples: [PluginSample]
        public var version: String
        public var author: String?

        public init(
            id: String, title: String, summary: String, category: PluginCategory?, state: State,
            type: PluginManifest.PluginType, hosts: [String], samples: [PluginSample], version: String, author: String?
        ) {
            self.id = id
            self.title = title
            self.summary = summary
            self.category = category
            self.state = state
            self.type = type
            self.hosts = hosts
            self.samples = samples
            self.version = version
            self.author = author
        }
    }

    public var installed: [Item]
    public var available: [Item]
    public var builtins: [String]

    public static func build(
        installed: [InstalledPlugin], entries: [PluginIndex.Entry], status: [String: PluginLibrary.Status],
        chinese: Bool, language: String? = nil, query: String, category: PluginCategory?,
        installedOnly: Bool
    ) -> PluginShelf {
        let words = InterfaceWords(language: language ?? InterfaceLanguage.code(chinese: chinese))
        let offered = newest(entries)
        let have = Set(installed.map(\.name))
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        func shown(_ candidates: [(item: Item, summaries: LocalizedText?)]) -> [Item] {
            candidates.filter { candidate in
                (category == nil || candidate.item.category == category) && matches(candidate.item, candidate.summaries, terms)
            }
            .map(\.item).sorted { $0.id < $1.id }
        }
        let mine = installed.map { plugin -> (item: Item, summaries: LocalizedText?) in
            var state = Item.State.installed
            if plugin.isLocal {
                state = .local
            } else if case .update? = status[plugin.name], let entry = offered[plugin.name], supports(entry) {
                state = .update(to: entry.version)
            }
            return (item(plugin, state: state, words), plugin.manifest.summary)
        }
        let others =
            installedOnly
            ? []
            : offered.values.filter { !have.contains($0.name) }.compactMap { entry in
                item(entry, words).map { (item: $0, summaries: entry.summary) }
            }
        return PluginShelf(installed: shown(mine), available: shown(others), builtins: BuiltinSearchWords.matching(query))
    }

    private static func supports(_ entry: PluginIndex.Entry) -> Bool {
        entry.api <= PluginManifest.supportedAPI
            && (entry.minAppVersion.map { SemVer.compare(AppVersion.string, $0) >= 0 } ?? true)
    }

    private static func newest(_ entries: [PluginIndex.Entry]) -> [String: PluginIndex.Entry] {
        var newest: [String: PluginIndex.Entry] = [:]
        for entry in entries where PluginLibrary.isValidName(entry.name) {
            if let other = newest[entry.name] {
                if supports(other) && !supports(entry) { continue }
                if supports(other) == supports(entry) && SemVer.compare(other.version, entry.version) >= 0 { continue }
            }
            newest[entry.name] = entry
        }
        return newest
    }

    private static func item(_ plugin: InstalledPlugin, state: Item.State, _ words: InterfaceWords) -> Item {
        let manifest = plugin.manifest
        let summary = manifest.summary?.text(in: words)
        return Item(
            id: manifest.name, title: PluginTitle.of(name: manifest.name, summary: summary), summary: summary ?? "",
            category: manifest.category, state: state, type: manifest.type, hosts: manifest.destinationHosts,
            samples: manifest.samples(chinese: words.chinese), version: manifest.version, author: manifest.author)
    }

    private static func item(_ entry: PluginIndex.Entry, _ words: InterfaceWords) -> Item? {
        guard let type = PluginManifest.PluginType(rawValue: entry.type) else { return nil }
        let summary = entry.summary?.text(in: words)
        return Item(
            id: entry.name, title: PluginTitle.of(name: entry.name, summary: summary), summary: summary ?? "",
            category: entry.category, state: supports(entry) ? .available : .unsupported, type: type,
            hosts: entry.destinationHosts, samples: entry.samples(chinese: words.chinese), version: entry.version, author: entry.author)
    }

    private static let categoryWords: [PluginCategory: [String]] = [
        .calculate: ["计算", "計算"],
        .lookup: ["查询", "查詢"],
        .text: ["文字", "文本"],
        .developer: ["开发", "開發"],
        .post: ["发布", "發布"],
    ]

    private static func matches(_ item: Item, _ summaries: LocalizedText?, _ terms: [String]) -> Bool {
        var texts = ["@" + item.id, item.title, summaries?.en, summaries?.zh].compactMap { $0 }
        if let category = item.category { texts += [category.rawValue] + (categoryWords[category] ?? []) }
        let lowered = texts.map { $0.lowercased() }
        return terms.allSatisfy { term in lowered.contains { $0.contains(term) } }
    }
}
