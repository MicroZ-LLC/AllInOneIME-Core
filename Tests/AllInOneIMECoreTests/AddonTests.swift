import Foundation
import Testing
@testable import AllInOneIMECore

struct AddonTests {
    private func config(_ json: String) throws -> Config { try JSONDecoder().decode(Config.self, from: Data(json.utf8)) }

    private func used(_ name: String) -> CommandUsage {
        var usage = CommandUsage()
        usage.record(name, in: "com.example.app")
        return usage
    }

    @Test func anAddonIsInTheListOnlyWhenInstalled() throws {
        var config = Config.default
        var catalog = CatalogCache()
        func names() -> [String] { catalog.catalog(config, plugins: [], index: .empty).commands.map(\.name) }
        #expect(!names().contains("imessage") && names().contains("note"))
        config.setAddon("imessage", installed: true)
        #expect(names().contains("imessage"))
        config.setAddon("imessage", installed: false)
        #expect(!names().contains("imessage") && config.addonCommands == [])
        #expect(!Command.included.contains(.imessage) && Command.builtins.contains(.imessage))
    }

    @Test func itIsOneEntryInTheConfigAndSyncs() throws {
        #expect(Config.default.addonCommands == nil)
        let empty = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Config.default)) as? [String: Any]
        #expect(empty?["addonCommands"] == nil)
        let read = try config(#"{"addonCommands": ["imessage", "later"]}"#)
        #expect(read.hasAddon("imessage") && read.absentAddons.isEmpty)
        #expect(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(read)).addonCommands == ["imessage", "later"])
        #expect(try config(#"{"addonCommands": "imessage"}"#).addonCommands == nil)
        #expect(ICloudSync.category(of: "addonCommands") == .settings)
    }

    @Test func whoUsedItKeepsItOnce() throws {
        func kept(_ config: Config, _ usage: CommandUsage) -> [String]? {
            var config = config
            let changed = config.keepUsedAddons(usage)
            return changed ? config.addonCommands : nil
        }
        #expect(kept(.default, CommandUsage()) == nil)
        #expect(kept(.default, used("note")) == nil)
        #expect(kept(.default, used("imessage")) == ["imessage"])
        var removed = Config.default
        removed.setAddon("imessage", installed: false)
        #expect(kept(removed, used("imessage")) == nil)
        #expect(kept(try config(#"{"presetCommands": {"imessage": {"name": "sms"}}}"#), CommandUsage()) == ["imessage"])
        #expect(kept(try config(#"{"hiddenFromCommandList": ["imessage"]}"#), CommandUsage()) == ["imessage"])
    }

    @Test func keepingItChangesOnlyItsEntryInTheFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("addon-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("config.json")
        #expect(SettingsStore(configURL: url).keepUsedAddons(CommandUsage()) && !FileManager.default.fileExists(atPath: url.path))
        try Data(#"{"mine": 1, "keyHints": false}"#.utf8).write(to: url)
        #expect(SettingsStore(configURL: url).keepUsedAddons(used("imessage")))
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(file?["mine"] as? Int == 1 && file?["addonCommands"] as? [String] == ["imessage"] && file?.count == 3)
        let fresh = folder.appendingPathComponent("new.json")
        #expect(SettingsStore(configURL: fresh).keepUsedAddons(used("imessage")))
        #expect(try Config.load(from: fresh).hasAddon("imessage"))
        try Data("not json".utf8).write(to: url)
        #expect(!SettingsStore(configURL: url).keepUsedAddons(used("imessage")), "a file that can't be read is left, and tried again")
        #expect(try String(contentsOf: url, encoding: .utf8) == "not json")
    }

    @Test func itsNameIsFreeUntilItIsInstalled() throws {
        let own = CustomCommand(name: "imessage", type: .snippet, text: "hi")
        var config = Config.default
        config.customCommands = [own]
        var catalog = CatalogCache()
        func shown() -> Command? { catalog.catalog(config, plugins: [], index: .empty).commands.first { $0.name == "imessage" } }
        #expect(shown()?.custom == own && !config.isBuiltinName("iMessage"))
        #expect(own.problem(among: [], absent: config.absentAddons) == nil && own.problem(among: []) == .nameTaken)
        let free = config.freeBuiltinNames(taken: [])
        #expect(free.isEmpty)
        config.setAddon("imessage", installed: true)
        #expect(shown() == .imessage && config.isBuiltinName("imessage") && own.problem(among: [], absent: config.absentAddons) == .nameTaken)
        let renamed = config.freeBuiltinNames(taken: [])
        #expect(renamed.map(\.new) == ["myimessage"])
    }

    @Test func aSearchFindsItAmongThePluginsWhetherInstalledOrNot() {
        for (query, installed) in [("imessage", false), ("短信", false), ("信息", true), ("簡訊", true)] {
            let addon = CommandShelf.NamedAddon(name: "imessage", installed: installed, category: .post, words: CommandShelf.searchWords(ofBuiltin: "imessage"))
            let shelf = CommandShelf.build(tab: .mine, query: query, plugins: PluginShelf(installed: [], available: [], builtins: []),
                                           unloaded: [], addons: [addon], builtins: [], own: [])
            #expect(shelf.sections == [.init(heading: .plugins, tiles: [.addon("imessage")])], "\(query)")
        }
    }
}
