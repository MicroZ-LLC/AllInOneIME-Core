import Foundation

public final class ExtensionSourceFolders: Sendable {
    private struct Key: Equatable {
        var root: URL
        var statuses: Date?
        var findRaycastScripts: Bool
        var added: [String]
        var hidden: [String]
        var found: [String]
        var sources: [String]
    }

    public static let shared = ExtensionSourceFolders()

    private let last = Locked(initialState: (key: Key, folders: [ExtensionStore.Folder])?.none)
    private let foundFolders = Locked(initialState: [String]())

    public var found: [String] {
        get { foundFolders.withLock { $0 } }
        set { foundFolders.withLock { $0 = newValue } }
    }

    public init() {}

    public func folders(_ config: Config, root: URL = ExtensionSources.directory) -> [ExtensionStore.Folder] {
        let found = found
        let file = root.appendingPathComponent(ExtensionSources.statusFileName)
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        let key = Key(
            root: root, statuses: date, findRaycastScripts: config.findRaycastScripts, added: config.extensionFolders,
            hidden: config.hiddenExtensionFolders, found: found,
            sources: config.extensionSources.map { "\($0.url)\n\($0.path ?? "")\n\(ExtensionSources.leavesClone($0, root: root))" })
        if let last = last.withLock({ $0 }), last.key == key { return last.folders }
        guard let statuses = try? ExtensionSourceStatus.read(from: file) else {
            return ExtensionSources.loadFolders(config, found: found, statuses: [:], root: root)
        }
        let folders = ExtensionSources.loadFolders(config, found: found, statuses: statuses, root: root)
        last.withLock { $0 = (key, folders) }
        return folders
    }
}
