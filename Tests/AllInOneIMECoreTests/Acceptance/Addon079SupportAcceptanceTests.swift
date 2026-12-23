import Foundation
import Testing
@testable import AllInOneIMECore

enum Addon079 {
    static let name = "imessage"
    static let configKey = "addonCommands"

    static func config(_ fields: [String: Any]) throws -> Config {
        var object: [String: Any] = ["uiLanguage": "en", "inputLanguages": ["english"], "defaultInput": "english"]
        object.merge(fields) { _, new in new }
        return try JSONDecoder().decode(Config.self, from: JSONSerialization.data(withJSONObject: object))
    }

    static func installed(_ fields: [String: Any] = [:]) throws -> Config {
        try config(fields.merging([configKey: [name]]) { _, new in new })
    }

    static func removed() throws -> Config { try config([configKey: [String]()]) }

    static func written(_ config: Config) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(config)) as? [String: Any])
    }

    static func reread(_ config: Config) throws -> Config {
        try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(config))
    }

    static func install(_ config: inout Config) {
        config.setAddon(name, installed: true)
    }

    static func upgrade(_ config: inout Config, usage: CommandUsage) {
        _ = config.keepUsedAddons(usage)
    }

    static func shelf(installed: Bool, query: String = "", tab: CommandShelf.Tab = .plugins) -> CommandShelf {
        let nothing = PluginShelf(installed: [], available: [], builtins: [])
        let addons = Addon.all.map { addon in
            CommandShelf.NamedAddon(name: addon.id, installed: installed, category: addon.category,
                                    words: CommandShelf.searchWords(ofBuiltin: addon.id))
        }
        let builtins = Command.included.map { CommandShelf.Named(.builtin($0.name), words: CommandShelf.searchWords(ofBuiltin: $0.name)) }
        return CommandShelf.build(tab: tab, query: query, plugins: nothing, unloaded: [], addons: addons, builtins: builtins, own: [])
    }
}
