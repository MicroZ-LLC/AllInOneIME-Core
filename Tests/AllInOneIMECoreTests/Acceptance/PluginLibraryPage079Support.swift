import Foundation
import Testing
@testable import AllInOneIMECore

enum LibPage {
    static func data(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func manifestObject(_ name: String, type: String = "script", version: String = "1.0.0", summary: Any? = nil,
                               hosts: [String] = [], extra: [String: Any] = [:]) -> [String: Any] {
        var object: [String: Any] = ["name": name, "version": version, "type": type]
        switch type {
        case "script": object["script"] = "main.js"
        case "prompt": object["prompt"] = "Rewrite {input}"
        default: object["url"] = "https://x.com/intent/post?text={input}"
        }
        if let summary { object["summary"] = summary }
        if !hosts.isEmpty { object["hosts"] = hosts }
        object.merge(extra) { _, new in new }
        return object
    }

    static func entryObject(_ name: String, type: String = "script", version: String = "1.0.0", summary: Any? = nil,
                            hosts: [String] = [], extra: [String: Any] = [:]) -> [String: Any] {
        var object: [String: Any] = ["name": name, "version": version, "type": type, "base": "\(name)/\(version)/",
                                     "files": ["plugin.json": String(repeating: "0", count: 64)]]
        if type == "link" { object["url"] = "https://x.com/intent/post?text={input}" }
        if let summary { object["summary"] = summary }
        if !hosts.isEmpty { object["hosts"] = hosts }
        object.merge(extra) { _, new in new }
        return object
    }

    static func manifest(_ object: [String: Any]) throws -> PluginManifest {
        try JSONDecoder().decode(PluginManifest.self, from: data(object))
    }

    static func index(_ entries: [[String: Any]]) throws -> PluginIndex {
        try JSONDecoder().decode(PluginIndex.self, from: data(["schema": 1, "plugins": entries]))
    }

    static func entry(_ name: String, type: String = "script", version: String = "1.0.0", summary: Any? = nil,
                      hosts: [String] = [], extra: [String: Any] = [:]) throws -> PluginIndex.Entry {
        let object = entryObject(name, type: type, version: version, summary: summary, hosts: hosts, extra: extra)
        return try #require(try index([object]).plugins.first)
    }

    static func installed(_ name: String, type: String = "script", version: String = "1.0.0", summary: Any? = nil,
                          hosts: [String] = [], local: Bool = false, extra: [String: Any] = [:]) throws -> InstalledPlugin {
        let object = manifestObject(name, type: type, version: version, summary: summary, hosts: hosts, extra: extra)
        return InstalledPlugin(manifest: try manifest(object),
                               directory: URL(fileURLWithPath: "/tmp/plugins/\(name)", isDirectory: true), isLocal: local)
    }

    static func shelf(installed: [InstalledPlugin] = [], entries: [PluginIndex.Entry] = [],
                      status: [String: PluginLibrary.Status] = [:], chinese: Bool = false, query: String = "",
                      category: PluginCategory? = nil, installedOnly: Bool = false) -> PluginShelf {
        PluginShelf.build(installed: installed, entries: entries, status: status, chinese: chinese, query: query,
                          category: category, installedOnly: installedOnly)
    }

    static func availableItem(_ name: String = "calc", type: String = "script", hosts: [String] = [],
                              extra: [String: Any] = [:]) throws -> PluginShelf.Item {
        let built = shelf(entries: [try entry(name, type: type, hosts: hosts, extra: extra)])
        return try #require(built.available.first)
    }

    static func installedItem(_ name: String = "calc", type: String = "script", version: String = "1.0.0",
                              hosts: [String] = [], local: Bool = false) throws -> PluginShelf.Item {
        let plugin = try installed(name, type: type, version: version, hosts: hosts, local: local)
        return try #require(shelf(installed: [plugin], status: [name: local ? .local : .installed]).installed.first)
    }
}
