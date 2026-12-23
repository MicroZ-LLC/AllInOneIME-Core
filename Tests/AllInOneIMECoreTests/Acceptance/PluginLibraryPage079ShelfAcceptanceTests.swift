import Foundation
import Testing
@testable import AllInOneIMECore

private let currency: [String: String] = ["en": "Currency: convert money", "zh": "汇率换算：实时汇率"]
private let stocks: [String: String] = ["en": "Stocks: the latest price", "zh": "股票行情：代码换成现价"]

private func library() throws -> [PluginIndex.Entry] {
    [try LibPage.entry("xe", summary: currency, hosts: ["open.er-api.com", "api.frankfurter.dev"],
                       extra: ["category": "lookup", "author": "example-author", "sample": ["en": [["1 USD", "7 CNY"]],
                                                                                         "zh": [["1 美元", "7 元"]]]]),
     try LibPage.entry("stock", summary: stocks, hosts: ["query1.finance.yahoo.com"], extra: ["category": "lookup"]),
     try LibPage.entry("x", type: "link", summary: ["en": "Post to X: composer", "zh": "发到 X：发帖框"],
                       extra: ["category": "post"])]
}

private func names(_ items: [PluginShelf.Item]) -> Set<String> { Set(items.map(\.id)) }

@Suite("PluginLibraryPage079: shelf")
struct PluginLibraryPage079ShelfAcceptanceTests {
    @Test("with nothing installed every library plugin is available")
    func available() throws {
        let shelf = LibPage.shelf(entries: try library())
        #expect(shelf.installed.isEmpty)
        #expect(names(shelf.available) == ["xe", "stock", "x"])
        #expect(shelf.available.allSatisfy { $0.state == .available })
        #expect(shelf.builtins.isEmpty)
    }

    @Test("an available item describes its plugin, with the hosts its text goes to")
    func item() throws {
        let shelf = LibPage.shelf(entries: try library())
        let xe = try #require(shelf.available.first { $0.id == "xe" })
        #expect(xe.title == "Currency")
        #expect(xe.summary == "Currency: convert money")
        #expect(xe.category == .lookup)
        #expect(xe.type == .script)
        #expect(xe.hosts == ["open.er-api.com", "api.frankfurter.dev"])
        #expect(xe.samples == [PluginSample(typed: "1 USD", result: "7 CNY")])
        #expect(xe.version == "1.0.0")
        #expect(xe.author == "example-author")
        let link = try #require(shelf.available.first { $0.id == "x" })
        #expect(link.type == .link)
        #expect(link.hosts == ["x.com"])
    }

    @Test("in Chinese the title, summary and samples are Chinese")
    func chineseItem() throws {
        let shelf = LibPage.shelf(entries: try library(), chinese: true)
        let xe = try #require(shelf.available.first { $0.id == "xe" })
        #expect(xe.title == "汇率换算")
        #expect(xe.summary == "汇率换算：实时汇率")
        #expect(xe.samples == [PluginSample(typed: "1 美元", result: "7 元")])
    }

    @Test("installed, to update and local plugins are in Installed, the rest in Available")
    func groups() throws {
        let installed = [try LibPage.installed("xe", summary: currency),
                         try LibPage.installed("stock", summary: stocks),
                         try LibPage.installed("lunch", summary: "Lunch: what to eat", local: true)]
        let entries = [try LibPage.entry("xe", summary: currency), try LibPage.entry("stock", version: "1.1.0", summary: stocks),
                       try LibPage.entry("x", type: "link")]
        let shelf = LibPage.shelf(installed: installed, entries: entries,
                                  status: ["xe": .installed, "stock": .update(from: "1.0.0"), "lunch": .local, "x": .notInstalled])
        let states = Dictionary(shelf.installed.map { ($0.id, $0.state) }, uniquingKeysWith: { first, _ in first })
        #expect(shelf.installed.count == 3)
        #expect(states["xe"] == .installed)
        #expect(states["stock"] == .update(to: "1.1.0"))
        #expect(states["lunch"] == .local)
        #expect(names(shelf.available) == ["x"])
        #expect(shelf.available.first?.state == .available)
        #expect(shelf.installed.first { $0.id == "stock" }?.version == "1.0.0")
    }

    @Test("installed plugins are listed when the index could not be loaded")
    func noIndex() throws {
        let installed = [try LibPage.installed("xe", summary: currency, hosts: ["open.er-api.com"],
                                               extra: ["category": "lookup", "author": "me", "sample": ["en": [["1", "2"]]]])]
        let shelf = LibPage.shelf(installed: installed, status: ["xe": .installed])
        let item = try #require(shelf.installed.first)
        #expect(item.title == "Currency")
        #expect(item.category == .lookup)
        #expect(item.hosts == ["open.er-api.com"])
        #expect(item.samples == [PluginSample(typed: "1", result: "2")])
        #expect(item.author == "me")
        #expect(shelf.available.isEmpty)
    }

    @Test("a local plugin with a library plugin's name stays local and is listed once")
    func localShadows() throws {
        let shelf = LibPage.shelf(installed: [try LibPage.installed("xe", local: true)],
                                  entries: [try LibPage.entry("xe", version: "2.0.0")], status: ["xe": .local])
        #expect(shelf.installed.map(\.state) == [.local])
        #expect(shelf.available.isEmpty)
    }

    @Test("a plugin this app cannot run is marked unsupported, never available")
    func unsupported() throws {
        let entries = [try LibPage.entry("future", extra: ["api": 99]),
                       try LibPage.entry("later", extra: ["minAppVersion": "999.0.0"])]
        let shelf = LibPage.shelf(entries: entries)
        #expect(names(shelf.available) == ["future", "later"])
        #expect(shelf.available.allSatisfy { $0.state == .unsupported })
    }

    @Test("two versions of one plugin are one item")
    func versions() throws {
        let entries = [try LibPage.entry("xe", version: "1.0.0"), try LibPage.entry("xe", version: "1.2.0")]
        let shelf = LibPage.shelf(entries: entries)
        #expect(shelf.available.map(\.id) == ["xe"])
        #expect(shelf.available.first?.version == "1.2.0")
    }

    @Test("search finds by name, @name, summary and category", arguments: ["xe", "@xe", "XE", "money", "Currency"])
    func search(query: String) throws {
        let shelf = LibPage.shelf(entries: try library(), query: query)
        #expect(names(shelf.available) == ["xe"])
    }

    @Test("search finds by category")
    func searchCategory() throws {
        #expect(names(LibPage.shelf(entries: try library(), query: "lookup").available) == ["xe", "stock"])
    }

    @Test("search finds by the Chinese summary", arguments: ["汇率", "实时"])
    func searchChinese(query: String) throws {
        let shelf = LibPage.shelf(entries: try library(), chinese: true, query: query)
        #expect(names(shelf.available) == ["xe"])
    }

    @Test("search covers installed and available alike")
    func searchBoth() throws {
        let shelf = LibPage.shelf(installed: [try LibPage.installed("days", summary: "Days: price of time")],
                                  entries: try library(), status: ["days": .installed], query: "price")
        #expect(names(shelf.installed) == ["days"])
        #expect(names(shelf.available) == ["stock"])
    }

    @Test("a built-in is found in both languages", arguments: [("翻译", "translate"), ("translate", "translate"),
                                                             ("@translate", "translate"), ("打开", "open"), ("open", "open")])
    func builtin(query: String, command: String) throws {
        for chinese in [false, true] {
            let shelf = LibPage.shelf(entries: try library(), chinese: chinese, query: query)
            #expect(shelf.builtins.contains(command), "\(query) chinese \(chinese): \(shelf.builtins)")
        }
    }

    @Test("a built-in match is shown beside plugin results")
    func builtinBesidePlugins() throws {
        let entries = [try LibPage.entry("slang", summary: "Slang: translate slang")]
        let shelf = LibPage.shelf(entries: entries, query: "translate")
        #expect(shelf.builtins.contains("translate"))
        #expect(names(shelf.available) == ["slang"])
    }

    @Test("at most two built-ins, all of them real", arguments: ["", "e", "翻", "re", "in", "打开", "提", "agent", "note", "@"])
    func builtinLimit(query: String) {
        let builtins = LibPage.shelf(chinese: true, query: query).builtins
        #expect(builtins.count <= 2)
        #expect(Set(builtins).count == builtins.count)
        #expect(builtins.allSatisfy { name in Command.builtins.contains { $0.name == name } })
    }

    @Test("no built-in is named without a query or for a single character", arguments: ["", "  ", "t", "翻"])
    func noBuiltin(query: String) {
        #expect(LibPage.shelf(query: query).builtins.isEmpty)
    }

    @Test("nothing is found when neither a plugin nor a built-in matches")
    func nothing() throws {
        let shelf = LibPage.shelf(entries: try library(), query: "zzqqxx")
        #expect(shelf.installed.isEmpty)
        #expect(shelf.available.isEmpty)
        #expect(shelf.builtins.isEmpty)
    }

    @Test("the category filter keeps only that category in both groups")
    func categoryFilter() throws {
        let installed = [try LibPage.installed("days", extra: ["category": "calculate"]),
                         try LibPage.installed("weather", extra: ["category": "lookup"]),
                         try LibPage.installed("plain")]
        let status: [String: PluginLibrary.Status] = ["days": .installed, "weather": .installed, "plain": .installed]
        let shelf = LibPage.shelf(installed: installed, entries: try library(), status: status, category: .lookup)
        #expect(names(shelf.installed) == ["weather"])
        #expect(names(shelf.available) == ["xe", "stock"])
    }

    @Test("a plugin without a category is only under All")
    func noCategory() throws {
        let entries = [try LibPage.entry("plain")]
        #expect(names(LibPage.shelf(entries: entries).available) == ["plain"])
        for category in PluginCategory.allCases {
            #expect(LibPage.shelf(entries: entries, category: category).available.isEmpty)
        }
    }

    @Test("the Installed filter hides what is available")
    func installedOnly() throws {
        let shelf = LibPage.shelf(installed: [try LibPage.installed("days")], entries: try library(),
                                  status: ["days": .installed], installedOnly: true)
        #expect(names(shelf.installed) == ["days"])
        #expect(shelf.available.isEmpty)
    }
}
