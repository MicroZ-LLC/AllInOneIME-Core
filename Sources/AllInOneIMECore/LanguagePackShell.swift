import Foundation

public struct LanguagePackShell: Sendable {
    public var config: @Sendable () async -> Config?
    public var untilQuiet: @Sendable () async throws -> Bool
    public var types: (@Sendable () async -> Bool)?
    public var reload: @Sendable () async -> Void
    public var freeBytes: @Sendable (URL) -> Int64?

    public init(
        config: @escaping @Sendable () async -> Config?, untilQuiet: @escaping @Sendable () async throws -> Bool,
        types: (@Sendable () async -> Bool)? = nil, reload: @escaping @Sendable () async -> Void = {},
        freeBytes: @escaping @Sendable (URL) -> Int64? = { _ in nil }
    ) {
        self.config = config
        self.untilQuiet = untilQuiet
        self.types = types
        self.reload = reload
        self.freeBytes = freeBytes
    }

    public static let immediate = LanguagePackShell(config: { nil }, untilQuiet: { false })

    func hasRoom(toDownload entry: LanguagePackIndex.Entry, in folder: URL) -> Bool {
        let size = Double(entry.size)
        return hasRoom(entry.installedSize.map { size + 2 * Double($0) } ?? 4 * size, in: folder)
    }

    func hasRoom(for file: LanguagePackIndex.AuthorFile, in folder: URL) -> Bool { hasRoom(Double(file.maxSize), in: folder) }

    func hasRoom(toSwitchTo prepared: PreparedLanguagePack, in folder: URL) -> Bool {
        hasRoom(Double(prepared.entry.installedSize ?? prepared.unpackedSize), in: folder)
    }

    private func hasRoom(_ bytes: Double, in folder: URL) -> Bool {
        freeBytes(folder).map { Double($0) >= bytes } ?? true
    }
}

struct PreparedLanguagePack: Sendable {
    let entry: LanguagePackIndex.Entry
    let work: URL
    let folder: URL
    let record: LanguagePackRecord
    let unpackedSize: Int64

    func isStill(_ other: LanguagePackIndex.Entry) -> Bool {
        entry.version == other.version && entry.sha256.lowercased() == other.sha256.lowercased()
            && FileManager.default.fileExists(atPath: folder.path)
    }

    func discard() { try? FileManager.default.removeItem(at: work) }
}
