import Foundation

extension ExtensionSourceManager {
    struct Apart: Sendable {
        let root: URL
        let folder: URL
        fileprivate let original: Original?
    }

    fileprivate struct Original: Equatable, Sendable {
        let commits: [String]
        let files: [String: File]
    }

    fileprivate struct File: Equatable, Sendable {
        let size: Int?
        let changed: Date?
        let mode: Int?
    }

    enum ApartError: LocalizedError {
        case changedMeanwhile, notItsOwnClone

        var errorDescription: String? {
            switch self {
            case .changedMeanwhile: return SourceText.changedMeanwhile
            case .notItsOwnClone: return SourceText.notItsOwnClone
            }
        }
    }

    func apart(_ source: ExtensionSource, onlyToLook: Bool = false) async throws -> Apart {
        let folder = ExtensionSources.cloneFolder(for: source.url, root: root)
        let isItsOwn = Self.isFolder(folder) && Self.isFolder(folder.appendingPathComponent(".git"))
        guard isItsOwn else { throw ApartError.notItsOwnClone }
        let scratch = stagingFolder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let apart = Apart(
            root: scratch, folder: ExtensionSources.cloneFolder(for: source.url, root: scratch),
            original: onlyToLook ? nil : try await original(folder))
        do {
            try FileManager.default.createDirectory(
                at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try Self.copy(folder, to: apart.folder)
        } catch {
            discard(apart)
            throw error
        }
        return apart
    }

    func install(
        _ apart: Apart, _ status: ExtensionSourceStatus, saving save: (ExtensionSourceStatus) throws -> Void, stuck: () -> Bool
    ) async throws {
        let folder = ExtensionSources.cloneFolder(for: status.url, root: root)
        guard let before = apart.original, try await original(folder) == before else { throw ApartError.changedMeanwhile }
        let saving = { (status: ExtensionSourceStatus) in
            guard !Self.isFolder(apart.folder) || Self.files(in: apart.folder) == before.files else { throw ApartError.changedMeanwhile }
            try save(status)
        }
        try install(Clone(folder: apart.folder, status: status, bundles: []), saving: saving) {
            Self.putAside(apart.folder, next: folder)
            if !stuck() { Self.putAside(folder, next: folder) }
        }
    }

    func discard(_ apart: Apart) { discard(Clone(folder: apart.root, status: ExtensionSourceStatus(url: ""), bundles: [])) }

    private static func copy(_ folder: URL, to new: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: new, withIntermediateDirectories: false)
        for name in try manager.contentsOfDirectory(atPath: folder.path) {
            let (item, copied) = (folder.appendingPathComponent(name), new.appendingPathComponent(name))
            switch try manager.attributesOfItem(atPath: item.path)[.type] as? FileAttributeType {
            case .typeDirectory?: try copy(item, to: copied)
            case .typeRegular?, .typeSymbolicLink?: try manager.copyItem(at: item, to: copied)
            default: continue
            }
        }
        if let mode = try manager.attributesOfItem(atPath: folder.path)[.posixPermissions] {
            try manager.setAttributes([.posixPermissions: mode], ofItemAtPath: new.path)
        }
    }

    static func putAside(_ folder: URL, next place: URL) {
        let name = place.lastPathComponent + ".kept-" + UUID().uuidString.prefix(8)
        try? FileManager.default.moveItem(at: folder, to: place.deletingLastPathComponent().appendingPathComponent(name))
    }

    private static func isFolder(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeDirectory
    }

    static func removeAll(at folder: URL) {
        let manager = FileManager.default
        do { try manager.removeItem(at: folder) } catch {
            for name in manager.enumerator(atPath: folder.path)?.compactMap({ $0 as? String }) ?? [] {
                let item = folder.appendingPathComponent(name)
                if isFolder(item) { try? manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: item.path) }
            }
            try? manager.removeItem(at: folder)
        }
    }

    private func original(_ folder: URL) async throws -> Original {
        var commits: [String] = []
        for question in [["rev-parse", "--verify", "-q", "HEAD"], ["for-each-ref"], ["ls-files", "--stage"]] {
            commits.append(try await call(ExtensionSources.noHooks + question, in: folder).output)
        }
        return Original(commits: commits, files: Self.files(in: folder))
    }

    private static func files(in folder: URL) -> [String: File] {
        let manager = FileManager.default, names = manager.enumerator(atPath: folder.path)
        var files: [String: File] = [:]
        while let name = names?.nextObject() as? String {
            guard ![".git/index", ".git/index.lock"].contains(name.replacingOccurrences(of: "\\", with: "/")) else { continue }
            let attributes = try? manager.attributesOfItem(atPath: folder.appendingPathComponent(name).path)
            let isFolder = attributes?[.type] as? FileAttributeType == .typeDirectory
            files[name] = File(
                size: isFolder ? nil : (attributes?[.size] as? NSNumber)?.intValue,
                changed: isFolder ? nil : attributes?[.modificationDate] as? Date,
                mode: (attributes?[.posixPermissions] as? NSNumber)?.intValue)
        }
        return files
    }
}
