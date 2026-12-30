import Foundation

public struct MadeScripts: Sendable {
    public struct Made: Equatable, Sendable {
        public var draft: ScriptDraft
        public var idea: ScriptIdea

        public init(draft: ScriptDraft, idea: ScriptIdea) {
            self.draft = draft
            self.idea = idea
        }
    }

    public enum Failure: Error, Equatable, InterfaceDescribedError {
        case nameTaken(String)
        case changed(String)
        case unusable(String)

        public var interfaceDescription: String? {
            switch self {
            case let .nameTaken(name): return tr("已经有 @\(name) 了", "There is already an @\(name)")
            case let .changed(name): return tr("@\(name) 刚被改过或移除了，没有动它", "@\(name) was just changed or removed, so it was left alone")
            case let .unusable(reason): return tr("这个脚本装不上：\(reason)", "This script can't be installed: \(reason)")
            }
        }
    }

    static let ideaFile = "idea.json"

    public var directory: URL
    public var appVersion: String

    public init(directory: URL = PluginStore.directory, appVersion: String = AppVersion.string) {
        self.directory = directory
        self.appVersion = appVersion
    }

    public func made(_ plugin: InstalledPlugin) -> Made? {
        guard plugin.isLocal, plugin.manifest.type == .script, let script = plugin.scriptURL,
            let idea = try? JSONDecoder().decode(
                ScriptIdea.self, from: Data(contentsOf: plugin.directory.appendingPathComponent(Self.ideaFile))),
            let source = try? String(contentsOf: script, encoding: .utf8), source.utf16.count <= ScriptAnswer.longestSource
        else { return nil }
        return Made(draft: ScriptDraft(manifest: plugin.manifest, source: source), idea: idea)
    }

    @discardableResult
    public func install(_ draft: ScriptDraft, idea: ScriptIdea) throws -> InstalledPlugin {
        guard !FileManager.default.fileExists(atPath: folder(draft.name).path) else { throw Failure.nameTaken(draft.name) }
        return try place(draft, idea: idea)
    }

    @discardableResult
    public func replace(_ old: Made, with draft: ScriptDraft, idea: ScriptIdea? = nil) throws -> InstalledPlugin {
        let current = PluginStore.load(from: directory, appVersion: appVersion).plugins.first { $0.name == old.draft.name }
        guard draft.name == old.draft.name, let current, made(current) == old else { throw Failure.changed(old.draft.name) }
        var draft = draft
        draft.manifest.version = Self.next(old.draft.manifest.version)
        return try place(draft, idea: idea ?? old.idea)
    }

    private func folder(_ name: String) -> URL { directory.appendingPathComponent(name, isDirectory: true) }

    private func place(_ draft: ScriptDraft, idea: ScriptIdea) throws -> InstalledPlugin {
        if let problem = draft.manifest.problem(appVersion: appVersion) { throw Failure.unusable(problem) }
        let temporary = directory.appendingPathComponent(draft.name + ".tmp", isDirectory: true)
        try? FileManager.default.removeItem(at: temporary)
        do {
            try draft.write(to: temporary)
            let kept = try JSONEncoder().encode(idea)
            try Platform.current.files.writePrivate(kept, to: temporary.appendingPathComponent(Self.ideaFile))
            try PluginLibrary.moveIntoPlace(temporary, folder(draft.name))
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
        return InstalledPlugin(manifest: draft.manifest, directory: folder(draft.name), isLocal: true)
    }

    static func next(_ version: String) -> String {
        var parts = version.split(separator: ".").map { Int($0) ?? 0 }
        while parts.count < 3 { parts.append(0) }
        parts[2] += 1
        return parts.prefix(3).map(String.init).joined(separator: ".")
    }
}
