import Foundation
import Testing
@testable import AllInOneIMECore

enum Addon079 {
    static let name = "imessage"
    static let configKey = "installedAddons"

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
        config.installedAddons = [name]
    }

    static func upgrade(_ config: inout Config, usage: CommandUsage) {
        config.installUsedAddons(usage)
    }

    static func shelf(installed: Bool, entries: [PluginIndex.Entry] = [], chinese: Bool = false, query: String = "",
                      category: PluginCategory? = nil, installedOnly: Bool = false) -> PluginShelf {
        PluginShelf.build(installed: [], entries: entries, status: [:], chinese: chinese, query: query,
                          category: category, installedOnly: installedOnly, installedAddons: installed ? [name] : [])
    }
}
