import Testing
@testable import AllInOneIMECore

struct CommandShelfTests {
    private let builtins = [CommandShelf.Named(.builtin("translate"), words: ["@translate", "Translate", "翻译"]),
                            CommandShelf.Named(.builtin("note"), words: ["@note", "Take a note"])]
    private let own = [CommandShelf.Named(.own("weekly"), words: ["@weekly", "Notes to a report"]), CommandShelf.Named(.refused(0), words: ["@bad"])]
    private let unloaded = [CommandShelf.Named(.unloaded("broken"), words: ["broken"])]
    private let plugins = PluginShelf(installed: [PluginShelfTests.item(.installed, id: "days")], available: [PluginShelfTests.item(.available)],
                                      builtins: [])

    private func shelf(_ tab: CommandShelf.Tab, _ query: String = "", own: [CommandShelf.Named]? = nil) -> CommandShelf {
        CommandShelf.build(tab: tab, query: query, plugins: query.isEmpty ? plugins : PluginShelf(installed: [], available: [], builtins: []),
                           unloaded: unloaded, builtins: builtins, own: own ?? self.own)
    }

    @Test func eachTabShowsItsOwnTiles() {
        #expect(shelf(.plugins).sections == [.init(heading: .installed, tiles: [.plugin("days"), .unloaded("broken")]),
                                             .init(heading: .available, tiles: [.plugin("xe")])])
        #expect(shelf(.builtin).sections == [.init(heading: .builtin, tiles: [.builtin("translate"), .builtin("note")])])
        #expect(shelf(.mine).sections == [.init(heading: .mine, tiles: [.add, .own("weekly"), .refused(0)])])
        #expect(shelf(.mine, own: []).sections.isEmpty)
    }

    private func together(_ query: String = "", own: [CommandShelf.Named]? = nil, builtins: [CommandShelf.Named]? = nil, adds: Bool = true) -> CommandShelf {
        CommandShelf.together(query: query, plugins: query.isEmpty ? plugins : PluginShelf(installed: [], available: [], builtins: []),
                              unloaded: unloaded, builtins: builtins ?? self.builtins, own: own ?? self.own, adds: adds)
    }

    @Test func togetherWhatCanBeRemovedIsApartFromWhatCannot() {
        #expect(together().sections == [
            .init(heading: .removable, tiles: [.builtin("translate"), .own("weekly"), .refused(0), .plugin("days"), .unloaded("broken"), .add]),
            .init(heading: .fixed, tiles: [.builtin("note")]),
            .init(heading: .available, tiles: [.plugin("xe")]),
        ])
        #expect(together(own: []).tiles.contains(.add))
        #expect(together(own: [], builtins: [], adds: false).sections.map(\.heading) == [.removable, .available])
    }

    @Test func ofTheBuiltInCommandsOnlyTheAIPresetsCanBeRemoved() {
        let removable = Command.included.filter { CommandShelf.Tile.of($0).canBeRemoved }.map(\.name)
        #expect(Set(removable) == Set(PresetCommand.allCases.map(\.defaultName)))
        #expect(!CommandShelf.Tile.add.canBeRemoved)
    }

    @Test func aRenamedAIPresetKeepsItsTileAndCanBeRemoved() throws {
        let commands = Command.catalog([], presets: ["translate": PresetOverride(name: "trans")])
        let renamed = try #require(Command.preset(.translate, in: commands))
        #expect(renamed.name == "trans")
        #expect(CommandShelf.Tile.of(renamed) == .builtin("translate") && CommandShelf.Tile.of(renamed).canBeRemoved)
    }

    @Test func aSearchTogetherFindsWhatTheTabsFind() {
        for query in ["NOTE", "brok", "note qwertz"] {
            let tabs = CommandShelf.build(tab: .mine, query: query, plugins: PluginShelf(installed: [], available: [], builtins: []),
                                          unloaded: unloaded, builtins: builtins, own: own)
            #expect(together(query) == tabs)
        }
    }

    @Test func aSearchCoversEveryTabWhicheverIsOpen() {
        for tab in CommandShelf.Tab.allCases {
            #expect(shelf(tab, "NOTE").sections == [.init(heading: .builtin, tiles: [.builtin("note")]), .init(heading: .mine, tiles: [.own("weekly")])])
        }
        #expect(shelf(.mine, "翻译").tiles == [.builtin("translate")])
        #expect(shelf(.mine, "brok").sections == [.init(heading: .plugins, tiles: [.unloaded("broken")])])
        #expect(shelf(.mine, "note qwertz").tiles.isEmpty)
    }

    @Test func eachTabKeepsItsChosenTileAndClearingASearchReturnsToTheTab() {
        var place = CommandShelfPlace()
        #expect(place.tab == .plugins && place.current(in: shelf(.plugins), searching: false, preferring: .plugin("xe")) == .plugin("xe"))
        place.choose(.plugin("days"), searching: false)
        place.open(.builtin)
        #expect(place.current(in: shelf(.builtin), searching: false) == .builtin("translate"))
        place.choose(.own("weekly"), searching: true)
        #expect(place.tab == .builtin && place.current(in: shelf(.builtin, "note"), searching: true) == .own("weekly"))
        place.searchEnded()
        #expect(place.current(in: shelf(.builtin), searching: false) == .builtin("translate"))
        place.open(.plugins)
        #expect(place.current(in: shelf(.plugins), searching: false, preferring: .plugin("xe")) == .plugin("days"))
    }

    @Test func aLinkLandsOnTheTabOfItsTile() {
        var place = CommandShelfPlace()
        for (tile, tab) in [(CommandShelf.Tile.builtin("note"), CommandShelf.Tab.builtin), (.own("weekly"), .mine), (.plugin("days"), .plugins),
                            (.addon("imessage"), .plugins)] {
            place.land(on: tile)
            #expect(place.tab == tab)
        }
        #expect(place.current(in: shelf(.mine), searching: false) == .own("weekly") || place.tab == .plugins)
    }

    @Test func myCommandsChoosesACommandBeforeTheAddTile() {
        #expect(CommandShelfPlace().current(in: shelf(.mine), searching: false) == .own("weekly"))
        #expect(CommandShelfPlace().current(in: shelf(.mine, own: []), searching: false) == nil)
    }

    @Test func everyBuiltInHasAnExample() {
        for command in Command.builtins { #expect(CommandExample.of(command).result?.isEmpty == false, "\(command.name)") }
        let snippet = CommandExample.of(CustomCommand(name: "addr", type: .snippet, text: "1 Main St"))
        #expect(snippet == PluginSample(typed: "", result: "1 Main St"))
        let link = CommandExample.of(CustomCommand(name: "map", type: .link, url: "https://maps.example.com/?q={input}"))
        #expect(link.result?.contains("https://maps.example.com/?q=") == true)
    }
}
