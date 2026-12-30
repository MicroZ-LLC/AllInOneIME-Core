import Foundation

public struct ScriptDraft: Equatable, Sendable {
    public static let scriptFile = "main.js"

    public var manifest: PluginManifest
    public var source: String
    public var tries: [String]

    public init(manifest: PluginManifest, source: String, tries: [String] = []) {
        self.manifest = manifest
        self.source = source
        self.tries = tries
    }

    public var name: String { manifest.name }
    public var hosts: [String] { manifest.hosts }

    func renamed(avoiding taken: Set<String>) -> ScriptDraft {
        guard taken.contains(name) else { return self }
        var draft = self
        var number = 2
        while taken.contains(Self.numbered(name, number)) { number += 1 }
        draft.manifest.name = Self.numbered(name, number)
        return draft
    }

    private static func numbered(_ name: String, _ number: Int) -> String {
        let suffix = String(number)
        return name.prefix(24 - suffix.count) + suffix
    }

    func write(to folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = Platform.current.files
        try files.writePrivate(encoder.encode(manifest), to: folder.appendingPathComponent("plugin.json"))
        try files.writePrivate(Data(source.utf8), to: folder.appendingPathComponent(Self.scriptFile))
    }
}
